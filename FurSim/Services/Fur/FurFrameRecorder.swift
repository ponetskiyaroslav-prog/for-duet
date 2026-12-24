#if DEBUG
import AVFoundation
import CoreGraphics
import Metal

/// Writes the app's own frames to an MP4, one drawn frame per video frame. For CI videos only.
final class FurFrameRecorder: @unchecked Sendable {
    private static let fps: Int32 = 60

    private let width: Int
    private let height: Int
    private let maxFrames: Int
    private let doneURL: URL
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let queue = DispatchQueue(label: "fursim.recorder")
    /// The GPU copies frames here; the semaphore keeps a buffer from being reused too early.
    private let buffers: [MTLBuffer]
    private let free: DispatchSemaphore
    private var frame = 0

    init?(device: MTLDevice, width: Int, height: Int, seconds: Double) {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = documents.appendingPathComponent("capture.mp4")
        doneURL = documents.appendingPathComponent("capture.done")
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: doneURL)
        self.width = width
        self.height = height
        maxFrames = max(1, Int(seconds * Double(Self.fps)))

        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 24_000_000,
                                              AVVideoExpectedSourceFrameRateKey: Self.fps,
                                              AVVideoMaxKeyFrameIntervalKey: Self.fps]
        ])
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height
        ])
        let staging = (0..<3).compactMap { _ in device.makeBuffer(length: width * height * 4, options: .storageModeShared) }
        self.writer = writer
        buffers = staging
        free = DispatchSemaphore(value: staging.count)
        guard writer.canAdd(input), staging.count == 3 else { return nil }
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
    }

    func record(_ texture: MTLTexture, in commands: MTLCommandBuffer, marker: CGPoint?) {
        guard frame < maxFrames, let blit = commands.makeBlitCommandEncoder() else { return }
        free.wait()
        let buffer = buffers[frame % buffers.count]
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: width, height: height, depth: 1), to: buffer, destinationOffset: 0,
                  destinationBytesPerRow: width * 4, destinationBytesPerImage: width * height * 4)
        blit.endEncoding()
        let index = frame, isLast = frame == maxFrames - 1
        frame += 1
        commands.addCompletedHandler { [self] _ in
            queue.async { [self] in
                append(buffer, index: index, marker: marker)
                free.signal()
                if isLast { finish() }
            }
        }
    }

    private func append(_ buffer: MTLBuffer, index: Int, marker: CGPoint?) {
        for _ in 0..<1000 where !input.isReadyForMoreMediaData { usleep(2000) }
        var pixels: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool else { return }
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixels)
        guard let pixels else { return }
        CVPixelBufferLockBaseAddress(pixels, [])
        if let target = CVPixelBufferGetBaseAddress(pixels) {
            let stride = CVPixelBufferGetBytesPerRow(pixels)
            for y in 0..<height {
                memcpy(target.advanced(by: y * stride), buffer.contents().advanced(by: y * width * 4), width * 4)
            }
            if let marker { drawFingertip(at: marker, in: target, stride: stride) }
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: Self.fps))
    }

    private func finish() {
        input.markAsFinished()
        writer.finishWriting { [doneURL] in try? Data("done".utf8).write(to: doneURL) }
    }

    private func drawFingertip(at p: CGPoint, in base: UnsafeMutableRawPointer, stride: Int) {
        guard let c = CGContext(data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: stride,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return }
        c.translateBy(x: 0, y: CGFloat(height))
        c.scaleBy(x: 1, y: -1)
        let r = 27 * CGFloat(width) / 402
        let ring = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
        c.setFillColor(CGColor(gray: 1, alpha: 0.24))
        c.fillEllipse(in: ring)
        c.setStrokeColor(CGColor(gray: 1, alpha: 0.8))
        c.setLineWidth(r * 0.1)
        c.strokeEllipse(in: ring)
    }
}
#endif
