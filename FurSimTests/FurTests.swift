import CoreGraphics
import Metal
import simd
import XCTest
@testable import FurSim

final class FurGeometryTests: XCTestCase {
    func testAFingerLandsWhereItTouches() throws {
        let camera = FurCamera(size: CGSize(width: 402, height: 874))
        for point in [CGPoint(x: 201, y: 437), CGPoint(x: 40, y: 120), CGPoint(x: 370, y: 800)] {
            let skin = try XCTUnwrap(camera.skinPoint(at: point))
            XCTAssertEqual(skin.y, FurPatch.height(x: skin.x), accuracy: 0.01)
            let back = try XCTUnwrap(camera.screenPoint(of: skin))
            XCTAssertEqual(back.x, point.x, accuracy: 0.5)
            XCTAssertEqual(back.y, point.y, accuracy: 0.5)
        }
    }

    func testTheCoatCoversThePatchEvenlyWhenThinned() {
        let strands = FurPatch.makeStrands(count: 20_000)
        XCTAssertEqual(Double(strands.count), 20_000, accuracy: 400)
        let part = strands.prefix(strands.count * 4 / 10)
        let headHalf = part.filter { $0.rootPos.z < (FurPatch.zMin + FurPatch.zMax) / 2 }.count
        XCTAssertEqual(Double(headHalf) / Double(part.count), 0.5, accuracy: 0.03)
    }

    func testTheGovernorThinsOnlyWhenFramesAreLate() {
        let governor = DensityGovernor()
        for _ in 0..<300 { governor.record(gpuTime: 0.008) }
        XCTAssertEqual(governor.fraction, 1)
        for _ in 0..<30 { governor.record(gpuTime: 0.018) }
        XCTAssertEqual(governor.fraction, 0.75, accuracy: 0.03)
        for _ in 0..<3000 { governor.record(gpuTime: 0.03) }
        XCTAssertEqual(governor.fraction, DensityGovernor.minimum)
    }

    @MainActor
    func testEveryCoatCanBePainted() throws {
        let renderer = try XCTUnwrap(FurRenderer())
        for preset in CoatPreset.allCases {
            let swatch = try XCTUnwrap(renderer.painter.swatch(of: preset), preset.title)
            let pixels = try XCTUnwrap(PhotoCoatMaker.readPixels(swatch))
            XCTAssertGreaterThan(Set(stride(from: 0, to: pixels.count, by: 4).map { pixels[$0] }).count, 2, preset.title)
        }
    }

    /// The bug behind "the hairs jump": after a stroke the hairs kept whipping about for seconds.
    /// Runs the real shader and checks that the fur is at rest half a second after the finger has gone.
    func testFurComesToRestAfterAStroke() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let library = try XCTUnwrap(device.makeDefaultLibrary())
        func pipeline(_ name: String) throws -> MTLComputePipelineState {
            try device.makeComputePipelineState(function: XCTUnwrap(library.makeFunction(name: name)))
        }
        let reset = try pipeline("furReset"), simulate = try pipeline("furSimulate")

        let strands = FurPatch.makeStrands(count: 8_000)
        let nodes = strands.count * Int(FUR_NODES)
        let strandBuffer = try XCTUnwrap(device.makeBuffer(bytes: strands, length: MemoryLayout<FurStrand>.stride * strands.count))
        let positions = try XCTUnwrap(device.makeBuffer(length: 16 * nodes, options: .storageModeShared))
        let previous = try XCTUnwrap(device.makeBuffer(length: 16 * nodes, options: .storageModeShared))

        var u = FurUniforms()
        u.gravity = SIMD4(0, -981 * 0.08, 0, 1 / 120)
        u.lengthScale = 1
        u.strength = 0.6
        u.curvature = FurPatch.curvature
        u.plasticity = 0.06
        u.relax = 0.0004
        u.strandCount = UInt32(strands.count)

        func run(_ pipeline: MTLComputePipelineState) {
            let buffer = queue.makeCommandBuffer()!, encoder = buffer.makeComputeCommandEncoder()!
            encoder.setComputePipelineState(pipeline)
            encoder.setBuffer(strandBuffer, offset: 0, index: 0)
            encoder.setBuffer(positions, offset: 0, index: 1)
            encoder.setBuffer(previous, offset: 0, index: 2)
            encoder.setBytes(&u, length: MemoryLayout<FurUniforms>.stride, index: 3)
            let width = min(pipeline.maxTotalThreadsPerThreadgroup, 256)
            encoder.dispatchThreadgroups(MTLSize(width: (strands.count + width - 1) / width, height: 1, depth: 1),
                                         threadsPerThreadgroup: MTLSize(width: width, height: 1, depth: 1))
            encoder.endEncoding()
            buffer.commit()
            buffer.waitUntilCompleted()
        }
        /// How far the tips move in one step on average, cm.
        func tipMotion() -> Float {
            let now = positions.contents().bindMemory(to: SIMD4<Float>.self, capacity: nodes)
            let before = previous.contents().bindMemory(to: SIMD4<Float>.self, capacity: nodes)
            var sum: Float = 0
            for i in 0..<strands.count {
                let tip = i * Int(FUR_NODES) + Int(FUR_NODES) - 1
                sum += simd_distance(now[tip], before[tip])
            }
            return sum / Float(strands.count)
        }

        run(reset)
        for i in 0..<240 {               // two seconds down the back
            u.step += 1
            u.touchCount = 1
            let z = -9 + 16 * Float(i) / 240
            withUnsafeMutableBytes(of: &u.touches) {
                $0.bindMemory(to: FurTouch.self)[0] = FurTouch(position: SIMD4(0, 0, z, min(Float(i) / 12, 1)),
                                                               velocity: SIMD4(0, 0, 16 / 240, 1.7))
            }
            run(simulate)
        }
        XCTAssertGreaterThan(tipMotion(), 0.0005, "the stroke moved the fur")
        u.touchCount = 0
        for _ in 0..<60 { u.step += 1; run(simulate) }
        XCTAssertLessThan(tipMotion(), 0.0005, "the fur is at rest")
    }
}

final class PhotoCoatTests: XCTestCase {
    /// A "cat": an orange body lying across the photo, dark towards the head on the left, on green grass.
    private func photo() -> CGImage {
        let w = 600, h = 400
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.2, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.setFillColor(CGColor(red: 0.85, green: 0.5, blue: 0.2, alpha: 1))
        c.fill(CGRect(x: 100, y: 120, width: 400, height: 160))
        c.setFillColor(CGColor(red: 0.3, green: 0.15, blue: 0.1, alpha: 1))
        c.fill(CGRect(x: 100, y: 120, width: 80, height: 160))
        return c.makeImage()!
    }

    func testTheFrameRunsFromHeadToTail() {
        let area = FurArea(center: SIMD2(300, 200), length: 300, angle: -.pi / 2)     // head left, tail right
        XCTAssertEqual(area.point(u: 0.5, v: 0).x, 150, accuracy: 0.01)
        XCTAssertEqual(area.point(u: 0.5, v: 1).x, 450, accuracy: 0.01)
        XCTAssertEqual(area.point(u: 0.5, v: 1).y, 200, accuracy: 0.01)
    }

    func testTheCoatIsTheFurInTheFrame() throws {
        let scan = try PhotoCoatMaker.scan(photo())
        let area = FurArea(center: SIMD2(300, 200), length: 380, angle: -.pi / 2)
        let coat = try PhotoCoatMaker.coat(from: scan, area: area)
        XCTAssertEqual(coat.width, PhotoCoatMaker.coatWidth)
        XCTAssertEqual(coat.height, PhotoCoatMaker.coatHeight)
        let pixels = try XCTUnwrap(PhotoCoatMaker.readPixels(coat))
        func color(_ x: Int, _ y: Int) -> SIMD3<Float> {
            let i = (y * coat.width + x) * 4
            return SIMD3(Float(pixels[i]), Float(pixels[i + 1]), Float(pixels[i + 2])) / 255
        }
        let head = color(128, 30), body = color(128, 300)
        XCTAssertLessThan(head.x, body.x * 0.75, "the dark head end is at the top of the coat")
        XCTAssertGreaterThan(body.x, body.y * 1.3, "the coat is orange, not grass")
    }

    func testGapsAreFilledFromTheFurAround() {
        let w = 64, h = 128
        var colors = [SIMD3<Float>](repeating: SIMD3(0.8, 0.4, 0.2), count: w * h)
        var weights = [Float](repeating: 1, count: w * h)
        for y in 40..<80 { for x in 10..<50 { colors[y * w + x] = SIMD3(0, 1, 0); weights[y * w + x] = 0 } }
        PhotoCoatMaker.fillGaps(&colors, weights: weights, width: w, height: h)
        XCTAssertTrue(colors.allSatisfy { simd_distance($0, SIMD3(0.8, 0.4, 0.2)) < 0.02 })
    }

    func testAPhotoThatIsNotAnImage() {
        XCTAssertNil(PhotoCoatMaker.readPhoto(Data("hello".utf8)))
    }

    func testBlurKeepsAFlatColor() {
        let flat = [SIMD3<Float>](repeating: SIMD3(0.3, 0.6, 0.9), count: 20 * 30)
        XCTAssertTrue(PhotoCoatMaker.blur(flat, width: 20, height: 30, radius: 7).allSatisfy { simd_distance($0, flat[0]) < 0.001 })
    }
}
