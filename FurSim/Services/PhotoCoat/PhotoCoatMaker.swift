import CoreGraphics
import CoreML
import CoreVideo
import Foundation
import ImageIO
import Vision
import simd

/// The part of a photo that becomes the coat: a 1:2 rectangle lying along the cat's back.
struct FurArea: Equatable, Sendable {
    /// Centre, in pixels of the working photo.
    var center: SIMD2<Float>
    /// Length from the head end to the tail end, in pixels. The width is half of it.
    var length: Float
    /// Direction from the head to the tail. 0 points down the photo, positive turns towards the left.
    var angle: Float

    var along: SIMD2<Float> { SIMD2(-sinf(angle), cosf(angle)) }
    var across: SIMD2<Float> { SIMD2(cosf(angle), sinf(angle)) }

    /// Point of the photo for a point of the coat (0...1 across, 0...1 from head to tail).
    func point(u: Float, v: Float) -> SIMD2<Float> {
        center + across * ((u - 0.5) * length / 2) + along * ((v - 0.5) * length)
    }
}

/// A photo that has been looked at once. Making a coat from another part of it is then quick.
struct PhotoScan: @unchecked Sendable {
    let photo: CGImage
    let foundCat: Bool
    let suggestedArea: FurArea
    fileprivate let pixels: [UInt8]
    /// 0...1 for every pixel: how surely it is cat.
    fileprivate let mask: [Float]

    var size: SIMD2<Float> { SIMD2(Float(photo.width), Float(photo.height)) }
}

enum PhotoCoatError: LocalizedError {
    case unreadable, noFur

    var errorDescription: String? {
        switch self {
        case .unreadable: return "This photo can't be opened. Try another one."
        case .noFur: return "There isn't enough fur in this photo. Try a closer one, taken in good light."
        }
    }
}

/// Grows a coat from a photo, entirely on the device:
/// 1. Vision finds the cat, cuts it out and tells where its head is.
/// 2. The largest clean piece of fur along the body, away from the head, is suggested (the user can move it).
/// 3. That piece is straightened into the coat texture, gaps are filled from the fur around them, and the
///    light of the photo is evened out, because the hair gets its own light later. Markings stay.
enum PhotoCoatMaker {
    static let coatWidth = 256
    static let coatHeight = 512
    static let photoSide = 1024

    // MARK: Looking at the photo

    static func scan(_ data: Data) async throws -> PhotoScan {
        try await Task.detached(priority: .userInitiated) {
            guard let photo = readPhoto(data) else { throw PhotoCoatError.unreadable }
            return try scan(photo)
        }.value
    }

    /// Opens a photo of any size at a size that is enough for us, the right way up.
    static func readPhoto(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: photoSide
        ] as CFDictionary)
    }

    static func scan(_ photo: CGImage) throws -> PhotoScan {
        let width = photo.width, height = photo.height
        guard width >= 32, height >= 32, let pixels = readPixels(photo) else { throw PhotoCoatError.unreadable }

        let handler = VNImageRequestHandler(cgImage: photo)
        let cat = findCat(handler, width: width, height: height)
        let head = findHead(handler, width: width, height: height)
        let mask = cutOut(handler, width: width, height: height, cat: cat)
            ?? softEllipse(width: width, height: height, in: cat)
        guard mask.reduce(0, +) > Float(width * height) * 0.01 else { throw PhotoCoatError.noFur }

        let area = suggestArea(mask: mask, width: width, height: height, cat: cat, head: head)
        return PhotoScan(photo: photo, foundCat: cat != nil || head != nil, suggestedArea: area, pixels: pixels, mask: mask)
    }

    // MARK: Growing the coat

    static func makeCoat(from scan: PhotoScan, area: FurArea) async throws -> CGImage {
        try await Task.detached(priority: .userInitiated) { try coat(from: scan, area: area) }.value
    }

    static func coat(from scan: PhotoScan, area: FurArea) throws -> CGImage {
        let w = coatWidth, h = coatHeight
        var (colors, weights) = straighten(scan, area: area)
        guard weights.reduce(0, +) > Float(w * h) * 0.08 else { throw PhotoCoatError.noFur }
        fillGaps(&colors, weights: weights, width: w, height: h)
        evenLight(&colors, width: w, height: h)
        // Single hairs of the photo would only add noise to the hairs we grow.
        colors = blur(colors, width: w, height: h, radius: 1)
        guard let image = makeImage(colors, width: w, height: h) else { throw PhotoCoatError.unreadable }
        return image
    }

    // MARK: Vision

    private static func perform(_ request: VNRequest, _ handler: VNImageRequestHandler) -> Bool {
        #if targetEnvironment(simulator)
        // The simulator has no Neural Engine.
        if let stages = try? request.supportedComputeStageDevices {
            for (stage, devices) in stages {
                if let cpu = devices.first(where: { if case .cpu = $0 { return true } else { return false } }) {
                    request.setComputeDevice(cpu, for: stage)
                }
            }
        }
        #endif
        do {
            try handler.perform([request])
            return true
        } catch {
            return false
        }
    }

    /// The cat's box in pixels, origin at the top left.
    private static func findCat(_ handler: VNImageRequestHandler, width: Int, height: Int) -> CGRect? {
        let request = VNRecognizeAnimalsRequest()
        guard perform(request, handler) else { return nil }
        let cats = (request.results ?? []).filter { animal in
            animal.labels.contains { $0.identifier == VNAnimalIdentifier.cat.rawValue && $0.confidence > 0.3 }
        }
        guard let box = cats.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height })?.boundingBox
        else { return nil }
        return CGRect(x: box.minX * CGFloat(width), y: (1 - box.maxY) * CGFloat(height),
                      width: box.width * CGFloat(width), height: box.height * CGFloat(height))
    }

    private struct Head {
        var center: SIMD2<Float>
        var radius: Float
    }

    private static func findHead(_ handler: VNImageRequestHandler, width: Int, height: Int) -> Head? {
        let request = VNDetectAnimalBodyPoseRequest()
        guard perform(request, handler), let animal = request.results?.first,
              let joints = try? animal.recognizedPoints(.head) else { return nil }
        let points = joints.values.filter { $0.confidence > 0.3 }
            .map { SIMD2(Float($0.location.x) * Float(width), (1 - Float($0.location.y)) * Float(height)) }
        guard points.count >= 3 else { return nil }
        let center = points.reduce(.zero, +) / Float(points.count)
        let reach = points.map { simd_distance($0, center) }.max() ?? 0
        return Head(center: center, radius: reach * 1.5)
    }

    private static func cutOut(_ handler: VNImageRequestHandler, width: Int, height: Int, cat: CGRect?) -> [Float]? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        guard perform(request, handler), let found = request.results?.first else { return nil }
        var best: (mask: [Float], score: Float)?
        for instance in found.allInstances {
            guard let buffer = try? found.generateScaledMaskForImage(forInstances: IndexSet(integer: instance), from: handler),
                  let mask = readMask(buffer, width: width, height: height) else { continue }
            var total: Float = 0, inside: Float = 0
            for y in stride(from: 0, to: height, by: 4) {
                for x in stride(from: 0, to: width, by: 4) {
                    let m = mask[y * width + x]
                    total += m
                    if cat?.contains(CGPoint(x: x, y: y)) ?? true { inside += m }
                }
            }
            // The object that fills the cat's box and doesn't reach far outside it.
            let score = inside * inside / max(total, 1)
            if score > best?.score ?? 0 { best = (mask, score) }
        }
        return best?.mask
    }

    private static func readMask(_ buffer: CVPixelBuffer, width: Int, height: Int) -> [Float]? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float,
              let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bw = CVPixelBufferGetWidth(buffer), bh = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        var mask = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            let row = base.advanced(by: min(bh - 1, y * bh / height) * rowBytes).assumingMemoryBound(to: Float.self)
            for x in 0..<width { mask[y * width + x] = row[min(bw - 1, x * bw / width)] }
        }
        return mask
    }

    /// When nothing could be cut out: an ellipse in the cat's box, or in the middle of the photo.
    static func softEllipse(width: Int, height: Int, in box: CGRect?) -> [Float] {
        let r = box ?? CGRect(x: 0, y: 0, width: width, height: height).insetBy(dx: CGFloat(width) * 0.08, dy: CGFloat(height) * 0.08)
        let center = SIMD2(Float(r.midX), Float(r.midY)), half = SIMD2(Float(r.width), Float(r.height)) / 2
        var mask = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let d = (SIMD2(Float(x), Float(y)) - center) / half
                mask[y * width + x] = min(max((1.05 - simd_length_squared(d)) * 4, 0), 1)
            }
        }
        return mask
    }

    // MARK: Choosing the area

    private static func suggestArea(mask: [Float], width: Int, height: Int, cat: CGRect?, head: Head?) -> FurArea {
        // The body: its middle and the direction it is longest in.
        var mass: Float = 0, sum = SIMD2<Float>.zero
        var xx: Float = 0, yy: Float = 0, xy: Float = 0
        let step = max(1, max(width, height) / 200)
        for y in stride(from: 0, to: height, by: step) {
            for x in stride(from: 0, to: width, by: step) where mask[y * width + x] > 0.5 {
                let p = SIMD2(Float(x), Float(y))
                mass += 1; sum += p
                xx += p.x * p.x; yy += p.y * p.y; xy += p.x * p.y
            }
        }
        let middle = mass > 0 ? sum / mass : SIMD2(Float(width), Float(height)) / 2
        let vx = xx / max(mass, 1) - middle.x * middle.x
        let vy = yy / max(mass, 1) - middle.y * middle.y
        let vxy = xy / max(mass, 1) - middle.x * middle.y
        let axis = 0.5 * atan2f(2 * vxy, vx - vy)                 // direction of the long axis, from +x
        let lying = axis - .pi / 2                                 // as a FurArea angle

        // Without a pose, the head is most likely in the top quarter of the cat's box.
        let headEnd = head?.center ?? cat.map { SIMD2(Float($0.midX), Float($0.minY)) } ?? SIMD2(middle.x, 0)

        func isFur(_ p: SIMD2<Float>) -> Bool {
            let x = Int(p.x), y = Int(p.y)
            guard x >= 0, y >= 0, x < width, y < height, mask[y * width + x] > 0.5 else { return false }
            if let head { return simd_distance(p, head.center) > head.radius }
            if let cat { return p.y > Float(cat.minY + cat.height * 0.2) }
            return true
        }
        func coverage(_ area: FurArea) -> Float {
            var hits: Float = 0
            for v in 0..<14 {
                for u in 0..<7 where isFur(area.point(u: (Float(u) + 0.5) / 7, v: (Float(v) + 0.5) / 14)) { hits += 1 }
            }
            return hits / 98
        }

        let longest = Float(max(width, height))
        var best = FurArea(center: middle, length: longest * 0.4, angle: lying)
        var bestScore: Float = 0
        for angle in [lying, 0, .pi / 2] {
            for i in 0..<9 {
                let length = longest * 0.95 * powf(0.82, Float(i))
                let stride = max(length * 0.08, 6)
                for cy in Swift.stride(from: stride, to: Float(height), by: stride) {
                    for cx in Swift.stride(from: stride, to: Float(width), by: stride) {
                        let area = FurArea(center: SIMD2(cx, cy), length: length, angle: angle)
                        guard isFur(area.center) else { continue }
                        let c = coverage(area)
                        guard c > 0.7 else { continue }
                        let score = powf(c, 8) * length.squareRoot() * (angle == lying ? 1.08 : 1)
                        if score > bestScore {
                            bestScore = score
                            best = area
                        }
                    }
                }
            }
        }
        // The coat starts at the head.
        if simd_dot(best.along, best.center - headEnd) < 0 { best.angle += .pi }
        return best
    }

    // MARK: Making the texture

    private static func straighten(_ scan: PhotoScan, area: FurArea) -> (colors: [SIMD3<Float>], weights: [Float]) {
        let w = coatWidth, h = coatHeight
        let width = scan.photo.width, height = scan.photo.height
        var colors = [SIMD3<Float>](repeating: .zero, count: w * h)
        var weights = [Float](repeating: 0, count: w * h)
        let corners = [(0, 0), (1, 0), (0, 1), (1, 1)]
        scan.pixels.withUnsafeBufferPointer { pixels in
            for y in 0..<h {
                for x in 0..<w {
                    let p = area.point(u: (Float(x) + 0.5) / Float(w), v: (Float(y) + 0.5) / Float(h)) - 0.5
                    let x0 = Int(floorf(p.x)), y0 = Int(floorf(p.y))
                    guard x0 >= 0, y0 >= 0, x0 + 1 < width, y0 + 1 < height else { continue }
                    let f = SIMD2(p.x - Float(x0), p.y - Float(y0))
                    var color = SIMD3<Float>.zero
                    var weight: Float = 0
                    for (dx, dy) in corners {
                        let i = (y0 + dy) * width + x0 + dx
                        let share = (dx == 0 ? 1 - f.x : f.x) * (dy == 0 ? 1 - f.y : f.y)
                        color += SIMD3(Float(pixels[i * 4]), Float(pixels[i * 4 + 1]), Float(pixels[i * 4 + 2])) / 255 * share
                        weight += scan.mask[i] * share
                    }
                    // Half-transparent edges carry the colour of the background: leave them out.
                    colors[y * w + x] = color
                    weights[y * w + x] = weight > 0.85 ? 1 : 0
                }
            }
        }
        return (colors, weights)
    }

    /// Fills what isn't fur from the fur around it: averages go down a pyramid and come back up.
    static func fillGaps(_ colors: inout [SIMD3<Float>], weights: [Float], width: Int, height: Int) {
        guard width > 1, height > 1, weights.contains(where: { $0 < 1 }) else { return }
        let w = (width + 1) / 2, h = (height + 1) / 2
        var small = [SIMD3<Float>](repeating: .zero, count: w * h)
        var smallWeights = [Float](repeating: 0, count: w * h)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x, j = (y / 2) * w + x / 2
                small[j] += colors[i] * weights[i]
                smallWeights[j] += weights[i]
            }
        }
        for j in small.indices where smallWeights[j] > 0 {
            small[j] /= smallWeights[j]
            smallWeights[j] = min(smallWeights[j], 1)
        }
        fillGaps(&small, weights: smallWeights, width: w, height: h)

        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                guard weights[i] < 1 else { continue }
                // Between the four nearest averages, so no squares show.
                let sx = min(max((Float(x) - 0.5) / 2, 0), Float(w - 1)), sy = min(max((Float(y) - 0.5) / 2, 0), Float(h - 1))
                let x0 = Int(sx), y0 = Int(sy), x1 = min(x0 + 1, w - 1), y1 = min(y0 + 1, h - 1)
                let fx = sx - Float(x0), fy = sy - Float(y0)
                let top = small[y0 * w + x0] * (1 - fx) + small[y0 * w + x1] * fx
                let bottom = small[y1 * w + x0] * (1 - fx) + small[y1 * w + x1] * fx
                colors[i] = colors[i] * weights[i] + (top * (1 - fy) + bottom * fy) * (1 - weights[i])
            }
        }
    }

    /// Removes the photo's big soft shadows and bright spots, but only partly: a cat really can be
    /// darker on its back.
    static func evenLight(_ colors: inout [SIMD3<Float>], width: Int, height: Int) {
        let light = colors.map { simd_dot($0, SIMD3(0.299, 0.587, 0.114)) }
        let mean = max(light.reduce(0, +) / Float(light.count), 0.02)
        var wide = light.map { SIMD3<Float>(repeating: $0) }
        for _ in 0..<2 { wide = blur(wide, width: width, height: height, radius: width / 4) }
        for i in colors.indices {
            let correction = min(max(mean / max(wide[i].x, 0.02), 0.6), 1.7)
            colors[i] = simd_clamp(colors[i] * (1 + (correction - 1) * 0.5), .zero, .one)
        }
    }

    static func blur(_ source: [SIMD3<Float>], width: Int, height: Int, radius: Int) -> [SIMD3<Float>] {
        guard radius > 0 else { return source }
        /// One direction: `count` lines of `length` pixels.
        func pass(_ input: [SIMD3<Float>], count: Int, length: Int, line: Int, step: Int) -> [SIMD3<Float>] {
            var output = input
            for k in 0..<count {
                let start = k * line
                var sum = SIMD3<Float>.zero
                var n: Float = 0
                for i in 0..<min(radius, length) { sum += input[start + i * step]; n += 1 }
                for i in 0..<length {
                    if i + radius < length { sum += input[start + (i + radius) * step]; n += 1 }
                    if i - radius - 1 >= 0 { sum -= input[start + (i - radius - 1) * step]; n -= 1 }
                    output[start + i * step] = sum / n
                }
            }
            return output
        }
        let rows = pass(source, count: height, length: width, line: width, step: 1)
        return pass(rows, count: width, length: height, line: 1, step: width)
    }

    // MARK: Pixels

    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    static func readPixels(_ image: CGImage) -> [UInt8]? {
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let done = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return done ? pixels : nil
    }

    private static func makeImage(_ colors: [SIMD3<Float>], width: Int, height: Int) -> CGImage? {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for (i, color) in colors.enumerated() {
            let c = simd_clamp(color, .zero, .one) * 255
            pixels[i * 4] = UInt8(c.x)
            pixels[i * 4 + 1] = UInt8(c.y)
            pixels[i * 4 + 2] = UInt8(c.z)
        }
        return pixels.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
        }
    }
}
