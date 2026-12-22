import CoreGraphics
import Metal
import MetalKit

/// Turns coats into textures: built-in ones are painted once on the GPU, photo coats are uploaded.
/// The hair shader then only reads a texture, instead of working out the pattern for every point
/// of every hair in every frame.
@MainActor
final class CoatPainter {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private var swatches: [CoatPreset: CGImage] = [:]

    init(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary) throws {
        self.device = device
        self.queue = queue
        guard let function = library.makeFunction(name: "paintCoat") else { throw FurError.missingShader("paintCoat") }
        pipeline = try device.makeComputePipelineState(function: function)
    }

    func texture(for picture: CoatPicture) -> MTLTexture? {
        switch picture {
        case .preset(let preset):
            let patch = SIMD4<Float>(FurPatch.halfWidth, FurPatch.zMin, FurPatch.zMax, 0)
            return paint(preset, width: 256, height: 512, patch: patch)
        case .image(let image):
            return try? MTKTextureLoader(device: device).newTexture(cgImage: image, options: [
                .SRGB: false,
                .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue)
            ])
        }
    }

    /// A small square of the coat for avatars and tiles.
    func swatch(of preset: CoatPreset) -> CGImage? {
        if let image = swatches[preset] { return image }
        let side = 160
        guard let texture = paint(preset, width: side, height: side, patch: SIMD4(3.4, -6, 0.8, 0), wait: true) else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        texture.getBytes(&pixels, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        let image: CGImage? = pixels.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
        }
        swatches[preset] = image
        return image
    }

    private func paint(_ preset: CoatPreset, width: Int, height: Int, patch: SIMD4<Float>, wait: Bool = false) -> MTLTexture? {
        let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        description.usage = [.shaderRead, .shaderWrite]
        description.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: description),
              let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeComputeCommandEncoder() else { return nil }
        var index = preset.paintIndex
        var patch = patch
        let w = pipeline.threadExecutionWidth
        let h = max(1, min(8, pipeline.maxTotalThreadsPerThreadgroup / w))
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(texture, index: 0)
        encoder.setBytes(&index, length: MemoryLayout<UInt32>.stride, index: 0)
        encoder.setBytes(&patch, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        encoder.dispatchThreadgroups(MTLSize(width: (width + w - 1) / w, height: (height + h - 1) / h, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
        encoder.endEncoding()
        buffer.commit()
        if wait { buffer.waitUntilCompleted() }
        return texture
    }
}

enum FurError: Error {
    case missingShader(String)
    case noMetal
}
