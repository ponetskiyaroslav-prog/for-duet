//
//  CoatExtractor.swift
//  FurSim
//
//  "Your cat's fur from a photo":
//  1. Vision finds the cat (VNRecognizeAnimalsRequest) and cuts it out
//     (VNGenerateForegroundInstanceMaskRequest, iOS 17).
//  2. We pick the largest clean patch of fur inside the cut-out, away from the head when we can.
//  3. That patch becomes the coat texture (256x512, same proportions as the fur patch):
//     gaps are filled (push-pull), large-scale lighting is flattened so the fur shader can do
//     its own shading, and the cat's markings stay where they are.
//

import CoreGraphics
import CoreVideo
import Foundation
import UIKit
import Vision
import simd

struct CoatScanResult {
    let coatTexture: CGImage
    /// The cat cut out of the photo, for the preview screen.
    let cutout: CGImage?
    let foundCat: Bool
    let usedSegmentation: Bool
    /// Average coat colour (0...1 RGB), for swatches.
    let averageColor: SIMD3<Float>
}

enum CoatScanError: LocalizedError {
    case unreadableImage
    case noFur

    var errorDescription: String? {
        switch self {
        case .unreadableImage: return "We couldn't read this photo. Try another one."
        case .noFur: return "We couldn't find enough fur in this photo. Try a closer, well-lit shot of your cat."
        }
    }
}

enum CoatExtractor {
    static let textureWidth = 256
    static let textureHeight = 512
    private static let workingMaxSide = 768

    /// Runs off the main thread.
    static func scan(_ image: UIImage) async throws -> CoatScanResult {
        guard let upright = normalized(image) else { throw CoatScanError.unreadableImage }
        return try await Task.detached(priority: .userInitiated) {
            try process(upright)
        }.value
    }

    // MARK: Pipeline

    private static func process(_ image: CGImage) throws -> CoatScanResult {
        let w = image.width, h = image.height
        guard w > 16, h > 16, let pixels = rgbaPixels(of: image) else { throw CoatScanError.unreadableImage }

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let catBox = detectCat(handler: handler, width: w, height: h)

        var mask: [Float]
        var usedSegmentation = false
        if let segmented = segment(handler: handler, width: w, height: h, catBox: catBox) {
            mask = segmented
            usedSegmentation = true
        } else {
            mask = fallbackMask(width: w, height: h, box: catBox)
        }

        let maskArea = mask.reduce(0, +) / Float(w * h)
        guard maskArea > 0.01 else { throw CoatScanError.noFur }

        let region = bestFurRegion(mask: mask, width: w, height: h, catBox: catBox)
        var (rgb, weight) = sampleRegion(pixels: pixels, mask: mask, width: w, height: h, region: region)

        guard weight.reduce(0, +) > Float(weight.count) * 0.05 else { throw CoatScanError.noFur }

        pushPullFill(rgb: &rgb, weight: weight, width: textureWidth, height: textureHeight)
        flattenLighting(rgb: &rgb, width: textureWidth, height: textureHeight)
        rgb = boxBlur(rgb, width: textureWidth, height: textureHeight, radius: 1)

        let average = rgb.reduce(SIMD3<Float>(repeating: 0), +) / Float(rgb.count)
        guard let texture = makeImage(rgb: rgb, width: textureWidth, height: textureHeight) else {
            throw CoatScanError.unreadableImage
        }
        let cutout = makeCutout(pixels: pixels, mask: mask, width: w, height: h)

        return CoatScanResult(coatTexture: texture,
                              cutout: cutout,
                              foundCat: catBox != nil,
                              usedSegmentation: usedSegmentation,
                              averageColor: average)
    }

    // MARK: Vision

    /// Cat bounding box in pixel coordinates (top-left origin), if Vision finds one.
    private static func detectCat(handler: VNImageRequestHandler, width: Int, height: Int) -> CGRect? {
        let request = VNRecognizeAnimalsRequest()
        try? handler.perform([request])
        guard let results = request.results, !results.isEmpty else { return nil }

        func confidence(_ obs: VNRecognizedObjectObservation, label: String) -> Float {
            obs.labels.first { $0.identifier == label }?.confidence ?? 0
        }
        let best = results.max { confidence($0, label: "Cat") < confidence($1, label: "Cat") }
        guard let obs = best, confidence(obs, label: "Cat") > 0.3 || results.count == 1 else { return nil }

        let b = obs.boundingBox
        return CGRect(x: b.minX * CGFloat(width),
                      y: (1 - b.maxY) * CGFloat(height),
                      width: b.width * CGFloat(width),
                      height: b.height * CGFloat(height))
    }

    /// Foreground mask (0...1 per pixel) of the instance that best matches the cat.
    private static func segment(handler: VNImageRequestHandler, width: Int, height: Int, catBox: CGRect?) -> [Float]? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let observation = request.results?.first else { return nil }

        var best: [Float]?
        var bestScore: Float = 0
        for instance in observation.allInstances {
            guard let buffer = try? observation.generateScaledMaskForImage(forInstances: IndexSet(integer: instance),
                                                                          from: handler),
                  let mask = floatMask(from: buffer, width: width, height: height) else { continue }
            var total: Float = 0
            var inside: Float = 0
            for y in stride(from: 0, to: height, by: 2) {
                for x in stride(from: 0, to: width, by: 2) {
                    let m = mask[y * width + x]
                    total += m
                    if let box = catBox, box.contains(CGPoint(x: x, y: y)) { inside += m }
                }
            }
            let score = catBox == nil ? total : inside * (inside / max(total, 1))
            if score > bestScore {
                bestScore = score
                best = mask
            }
        }
        return best
    }

    private static func floatMask(from buffer: CVPixelBuffer, width: Int, height: Int) -> [Float]? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float,
              let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bw = CVPixelBufferGetWidth(buffer)
        let bh = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        var out = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            let sy = min(bh - 1, y * bh / height)
            let row = base.advanced(by: sy * rowBytes).assumingMemoryBound(to: Float.self)
            for x in 0..<width {
                let sx = min(bw - 1, x * bw / width)
                out[y * width + x] = row[sx]
            }
        }
        return out
    }

    /// Without segmentation: a soft ellipse inside the cat box, or the centre of the photo.
    private static func fallbackMask(width: Int, height: Int, box: CGRect?) -> [Float] {
        let rect = box ?? CGRect(x: CGFloat(width) * 0.1, y: CGFloat(height) * 0.1,
                                 width: CGFloat(width) * 0.8, height: CGFloat(height) * 0.8)
        var mask = [Float](repeating: 0, count: width * height)
        let cx = Float(rect.midX), cy = Float(rect.midY)
        let rx = Float(rect.width) * 0.5, ry = Float(rect.height) * 0.5
        for y in 0..<height {
            for x in 0..<width {
                let dx = (Float(x) - cx) / rx
                let dy = (Float(y) - cy) / ry
                let d = dx * dx + dy * dy
                mask[y * width + x] = box == nil ? (d < 1.4 ? 1 : 0) : max(0, min(1, (1.0 - d) * 4))
            }
        }
        return mask
    }

    // MARK: Region choice

    private struct Region {
        var rect: CGRect
        /// true: the rectangle is landscape, texture rows run along its width.
        var rotated: Bool
    }

    /// Largest 1:2 rectangle (either orientation) that is mostly fur, keeping away from the head.
    private static func bestFurRegion(mask: [Float], width: Int, height: Int, catBox: CGRect?) -> Region {
        // Low-resolution binary mask + integral image.
        let scale = max(1, max(width, height) / 160)
        let sw = width / scale, sh = height / scale
        var integral = [Float](repeating: 0, count: (sw + 1) * (sh + 1))
        for y in 0..<sh {
            var rowSum: Float = 0
            for x in 0..<sw {
                rowSum += mask[(y * scale) * width + x * scale] > 0.5 ? 1 : 0
                integral[(y + 1) * (sw + 1) + x + 1] = integral[y * (sw + 1) + x + 1] + rowSum
            }
        }
        func coverage(_ x: Int, _ y: Int, _ rw: Int, _ rh: Int) -> Float {
            let a = integral[y * (sw + 1) + x]
            let b = integral[y * (sw + 1) + x + rw]
            let c = integral[(y + rh) * (sw + 1) + x]
            let d = integral[(y + rh) * (sw + 1) + x + rw]
            return (d - b - c + a) / Float(rw * rh)
        }

        // Head heuristic: the top quarter of the cat box.
        let headBottom = catBox.map { Float($0.minY + $0.height * 0.25) / Float(scale) }

        var best = Region(rect: CGRect(x: 0, y: 0, width: width, height: height), rotated: height < width)
        var bestScore: Float = -1
        let maxSide = max(sw, sh)
        for rotated in [false, true] {
            var size = maxSide
            while size >= max(8, maxSide / 6) {
                let rw = rotated ? size : size / 2
                let rh = rotated ? size / 2 : size
                if rw <= sw && rh <= sh && rw > 3 && rh > 3 {
                    let step = max(1, min(rw, rh) / 6)
                    var y = 0
                    while y + rh <= sh {
                        var x = 0
                        while x + rw <= sw {
                            let cov = coverage(x, y, rw, rh)
                            if cov > 0.6 {
                                var score = powf(cov, 6) * Float(rw * rh).squareRoot()
                                if let headBottom {
                                    let overlap = max(0, min(Float(y + rh), headBottom) - Float(y)) / Float(rh)
                                    score *= 1 - 0.6 * overlap
                                }
                                if score > bestScore {
                                    bestScore = score
                                    best = Region(rect: CGRect(x: x * scale, y: y * scale,
                                                               width: rw * scale, height: rh * scale),
                                                  rotated: rotated)
                                }
                            }
                            x += step
                        }
                        y += step
                    }
                }
                size = size * 9 / 10
            }
        }
        if bestScore < 0, let box = catBox {
            best = Region(rect: box, rotated: box.width > box.height)
        }
        return best
    }

    // MARK: Sampling

    private static func sampleRegion(pixels: [UInt8], mask: [Float], width: Int, height: Int,
                                     region: Region) -> ([SIMD3<Float>], [Float]) {
        let tw = textureWidth, th = textureHeight
        var rgb = [SIMD3<Float>](repeating: .zero, count: tw * th)
        var weight = [Float](repeating: 0, count: tw * th)
        let r = region.rect
        for ty in 0..<th {
            for tx in 0..<tw {
                let u = (Float(tx) + 0.5) / Float(tw)
                let v = (Float(ty) + 0.5) / Float(th)
                // Portrait: u across, v down. Landscape: v runs along the width.
                let fx: Float, fy: Float
                if region.rotated {
                    fx = Float(r.minX) + v * Float(r.width)
                    fy = Float(r.minY) + (1 - u) * Float(r.height)
                } else {
                    fx = Float(r.minX) + u * Float(r.width)
                    fy = Float(r.minY) + v * Float(r.height)
                }
                let x = min(max(Int(fx), 0), width - 1)
                let y = min(max(Int(fy), 0), height - 1)
                let i = (y * width + x) * 4
                rgb[ty * tw + tx] = SIMD3<Float>(Float(pixels[i]), Float(pixels[i + 1]), Float(pixels[i + 2])) / 255
                weight[ty * tw + tx] = mask[y * width + x] > 0.5 ? 1 : 0
            }
        }
        return (rgb, weight)
    }

    // MARK: Image processing

    /// Fills pixels with weight 0 from their surroundings (push-pull / pyramid inpainting).
    private static func pushPullFill(rgb: inout [SIMD3<Float>], weight: [Float], width: Int, height: Int) {
        guard width > 1 || height > 1 else { return }
        let cw = max(1, (width + 1) / 2), ch = max(1, (height + 1) / 2)
        var coarse = [SIMD3<Float>](repeating: .zero, count: cw * ch)
        var coarseW = [Float](repeating: 0, count: cw * ch)
        for y in 0..<height {
            for x in 0..<width {
                let i = (y / 2) * cw + x / 2
                let w = weight[y * width + x]
                coarse[i] += rgb[y * width + x] * w
                coarseW[i] += w
            }
        }
        for i in 0..<coarse.count where coarseW[i] > 0 {
            coarse[i] /= coarseW[i]
            coarseW[i] = min(1, coarseW[i])
        }
        if coarseW.contains(where: { $0 < 1 }) && (cw > 1 || ch > 1) {
            pushPullFill(rgb: &coarse, weight: coarseW, width: cw, height: ch)
        }
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                let w = weight[i]
                if w < 1 {
                    let c = coarse[(y / 2) * cw + x / 2]
                    rgb[i] = rgb[i] * w + c * (1 - w)
                }
            }
        }
    }

    /// Removes big soft shadows and highlights of the photo, keeps the markings.
    private static func flattenLighting(rgb: inout [SIMD3<Float>], width: Int, height: Int) {
        let lum = rgb.map { simd_dot($0, SIMD3<Float>(0.299, 0.587, 0.114)) }
        let mean = max(lum.reduce(0, +) / Float(lum.count), 0.02)
        var blurred = lum.map { SIMD3<Float>(repeating: $0) }
        for _ in 0..<3 {
            blurred = boxBlur(blurred, width: width, height: height, radius: width / 6)
        }
        for i in 0..<rgb.count {
            let ratio = mean / max(blurred[i].x, 0.02)
            let k = 1 + (min(max(ratio, 0.5), 2.0) - 1) * 0.6
            rgb[i] = simd_clamp(rgb[i] * k, SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1))
        }
    }

    private static func boxBlur(_ src: [SIMD3<Float>], width: Int, height: Int, radius: Int) -> [SIMD3<Float>] {
        guard radius > 0 else { return src }
        var tmp = src
        var out = src
        for y in 0..<height {
            var acc = SIMD3<Float>.zero
            var n: Float = 0
            for x in -radius...radius where x >= 0 && x < width {
                acc += src[y * width + x]; n += 1
            }
            for x in 0..<width {
                tmp[y * width + x] = acc / n
                let add = x + radius + 1, sub = x - radius
                if add < width { acc += src[y * width + add]; n += 1 }
                if sub >= 0 { acc -= src[y * width + sub]; n -= 1 }
            }
        }
        for x in 0..<width {
            var acc = SIMD3<Float>.zero
            var n: Float = 0
            for y in -radius...radius where y >= 0 && y < height {
                acc += tmp[y * width + x]; n += 1
            }
            for y in 0..<height {
                out[y * width + x] = acc / n
                let add = y + radius + 1, sub = y - radius
                if add < height { acc += tmp[add * width + x]; n += 1 }
                if sub >= 0 { acc -= tmp[sub * width + x]; n -= 1 }
            }
        }
        return out
    }

    // MARK: Bitmaps

    private static func normalized(_ image: UIImage) -> CGImage? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, CGFloat(workingMaxSide) / max(size.width, size.height))
        let target = CGSize(width: max(1, floor(size.width * scale)), height: max(1, floor(size.height * scale)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return rendered.cgImage
    }

    private static func rgbaPixels(of image: CGImage) -> [UInt8]? {
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = data.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? data : nil
    }

    private static func makeImage(rgb: [SIMD3<Float>], width: Int, height: Int) -> CGImage? {
        var data = [UInt8](repeating: 255, count: width * height * 4)
        for i in 0..<rgb.count {
            let c = simd_clamp(rgb[i], SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1)) * 255
            data[i * 4] = UInt8(c.x)
            data[i * 4 + 1] = UInt8(c.y)
            data[i * 4 + 2] = UInt8(c.z)
        }
        return data.withUnsafeMutableBytes { raw -> CGImage? in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            return ctx.makeImage()
        }
    }

    /// The cat on a transparent background, cropped to the mask.
    private static func makeCutout(pixels: [UInt8], mask: [Float], width: Int, height: Int) -> CGImage? {
        var minX = width, minY = height, maxX = 0, maxY = 0
        for y in 0..<height {
            for x in 0..<width where mask[y * width + x] > 0.5 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX > minX, maxY > minY else { return nil }
        let cw = maxX - minX + 1, ch = maxY - minY + 1
        var data = [UInt8](repeating: 0, count: cw * ch * 4)
        for y in 0..<ch {
            for x in 0..<cw {
                let sx = x + minX, sy = y + minY
                let a = min(max(mask[sy * width + sx], 0), 1)
                let si = (sy * width + sx) * 4
                let di = (y * cw + x) * 4
                // Premultiplied alpha.
                data[di] = UInt8(Float(pixels[si]) * a)
                data[di + 1] = UInt8(Float(pixels[si + 1]) * a)
                data[di + 2] = UInt8(Float(pixels[si + 2]) * a)
                data[di + 3] = UInt8(a * 255)
            }
        }
        return data.withUnsafeMutableBytes { raw -> CGImage? in
            guard let ctx = CGContext(data: raw.baseAddress, width: cw, height: ch, bitsPerComponent: 8,
                                      bytesPerRow: cw * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            return ctx.makeImage()
        }
    }
}
