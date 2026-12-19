//
//  FurFrameRecorder.swift
//  FurSim
//
//  Writes the app's own rendered frames to an MP4 at a constant 60 fps, one simulation frame per
//  video frame. Used for demo videos: `simctl io recordVideo` grabs the simulator screen at uneven
//  times (bursts of frames, then gaps of up to 100 ms), which makes smooth fur look jumpy.
//  Launch arguments: `-captureVideo YES -captureSeconds 15` (file: Documents/capture.mp4).
//

import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import Metal

final class FurFrameRecorder: @unchecked Sendable {
    let url: URL
    let doneURL: URL
    let width: Int
    let height: Int
    let fps: Int32
    let maxFrames: Int

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let queue = DispatchQueue(label: "fursim.frame-recorder")
    private var finished = false

    /// Staging buffers the GPU copies each frame into; the semaphore keeps them from being reused too early.
    let buffers: [MTLBuffer]
    let slots: DispatchSemaphore

    init?(device: MTLDevice, width: Int, height: Int, fps: Int32 = 60, seconds: Double) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        url = docs.appendingPathComponent("capture.mp4")
        doneURL = docs.appendingPathComponent("capture.done")
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: doneURL)

        self.width = width
        self.height = height
        self.fps = fps
        maxFrames = max(1, Int(seconds * Double(fps)))

        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 24_000_000,
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoMaxKeyFrameIntervalKey: fps
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)

        var staging: [MTLBuffer] = []
        for _ in 0..<3 {
            guard let b = device.makeBuffer(length: width * 4 * height, options: .storageModeShared) else { return nil }
            staging.append(b)
        }
        self.writer = writer
        self.input = input
        self.adaptor = adaptor
        buffers = staging
        slots = DispatchSemaphore(value: staging.count)
    }

    /// Call when the GPU has finished copying frame `index` into `buffer`. Any thread.
    func append(buffer: MTLBuffer, frameIndex: Int, marker: CGPoint?) {
        queue.async { [self] in
            defer { slots.signal() }
            guard !finished else { return }
            var waited = 0
            while !input.isReadyForMoreMediaData && waited < 1000 {
                usleep(2000)
                waited += 1
            }
            guard let pool = adaptor.pixelBufferPool else { return }
            var pixelBuffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer)
            guard let pb = pixelBuffer else { return }
            CVPixelBufferLockBaseAddress(pb, [])
            if let dst = CVPixelBufferGetBaseAddress(pb) {
                let stride = CVPixelBufferGetBytesPerRow(pb)
                let src = buffer.contents()
                for y in 0..<height {
                    memcpy(dst.advanced(by: y * stride), src.advanced(by: y * width * 4), width * 4)
                }
                if let marker { drawFingertip(at: marker, into: dst, stride: stride) }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(frameIndex), timescale: fps))
        }
    }

    func finish() {
        queue.async { [self] in
            guard !finished else { return }
            finished = true
            input.markAsFinished()
            let done = doneURL
            writer.finishWriting {
                try? Data("done".utf8).write(to: done)
            }
        }
    }

    /// Same look as the on-screen fingertip of `-showTouch`, drawn into the video frame (pixels, top-left origin).
    private func drawFingertip(at p: CGPoint, into base: UnsafeMutableRawPointer, stride: Int) {
        guard let ctx = CGContext(data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: stride,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return }
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        let r: CGFloat = 26 * CGFloat(width) / 402
        let rect = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
        ctx.setShadow(offset: .zero, blur: r * 0.3, color: CGColor(gray: 0, alpha: 0.35))
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.22))
        ctx.fillEllipse(in: rect)
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.75))
        ctx.setLineWidth(r * 0.1)
        ctx.strokeEllipse(in: rect.insetBy(dx: r * 0.05, dy: r * 0.05))
    }
}
