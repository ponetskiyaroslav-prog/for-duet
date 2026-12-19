//
//  FurRenderer.swift
//  FurSim
//
//  Fur engine (service layer). Owns the Metal state: generates the coat, runs the GPU
//  simulation every frame, turns finger touches into tool positions on the skin and draws
//  skin + hair. It knows nothing about the UI: the view model feeds it `parameters`
//  and receives `FurFrameStats` through `onFrame`.
//

import CoreMotion
import MetalKit
import QuartzCore
import simd
import UIKit

/// Everything the view model controls. Plain value, set every time something changes.
struct FurRenderParameters: Equatable {
    var tool: FurTool = .hand
    var strength: Float = 0.5
    var lengthScale: Float = 1.0
    var coatIndex: Int = CoatPreset.ginger.shaderIndex
    var quality: FurQuality = .medium
    var tiltGravity = true
    var breathing = true
    /// 0...1, a purring cat breathes a little deeper.
    var purr: Float = 0
}

/// What happened during one frame, reported to the view model.
struct FurFrameStats {
    var isTouching: Bool
    /// Finger speed on the skin, cm/s (fastest finger).
    var strokeSpeed: Float
    /// -1 (against the fur) ... 1 (along the fur), only meaningful while moving.
    var alongGrain: Float
    var frameDuration: Float
}

@MainActor
final class FurRenderer: NSObject, MTKViewDelegate {

    // MARK: Scene constants (centimetres)

    static let halfWidth: Float = 6.5      // across the back (X)
    static let zMin: Float = -15.0         // far edge (head side, top of the screen)
    static let zMax: Float = 12.0          // near edge (tail side, bottom of the screen)
    private static let curvature: Float = 0.018
    private static let baseLength: Float = 2.0
    private static let hairWidth: Float = 0.022
    private static let subSteps = 2
    private static let subStepDt: Float = 1.0 / 120.0
    private static let gravityScale: Float = 0.08
    private static let sampleCount = 4
    private static let colorFormat = MTLPixelFormat.bgra8Unorm
    private static let depthFormat = MTLPixelFormat.depth32Float

    private static var nodes: Int { Int(FUR_NODES) }
    private static var maxTouches: Int { Int(FUR_MAX_TOUCHES) }

    // MARK: Public interface

    var parameters = FurRenderParameters()
    var onFrame: (@MainActor (FurFrameStats) -> Void)?

    // MARK: Metal

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let simulatePipeline: MTLComputePipelineState
    private let resetPipeline: MTLComputePipelineState
    private let hairPipeline: MTLRenderPipelineState
    private let skinPipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState

    private var strandBuffer: MTLBuffer?
    private var posBuffer: MTLBuffer?
    private var prevBuffer: MTLBuffer?
    private var strandCount = 0
    private var builtQuality: FurQuality?

    private var skinVertexBuffer: MTLBuffer?
    private var skinIndexBuffer: MTLBuffer?
    private var skinIndexCount = 0

    private var coatTexture: MTLTexture
    private let placeholderTexture: MTLTexture
    private var photoBrightness: Float = 1.15

    // MARK: State

    private let motion = CMMotionManager()

    private struct TouchState {
        var current: SIMD3<Float>
        var lastFrame: SIMD3<Float>
        var radiusScale: Float
    }
    private var touches: [ObjectIdentifier: TouchState] = [:]
    private var touchOrder: [ObjectIdentifier] = []

    private var viewProj = matrix_identity_float4x4
    private var invViewProj = matrix_identity_float4x4
    private var cameraPos = SIMD3<Float>(0, 20, 10)
    private var viewSize = CGSize(width: 1, height: 1)

    private var time: Float = 0
    private var lastTimestamp: CFTimeInterval?
    private var needsReset = true

    /// `-demo YES` launch argument: a virtual finger strokes the fur (CI screenshots, App Store previews).
    private let demoMode = UserDefaults.standard.bool(forKey: "demo")
    /// `-demoPattern stroke|grain|play|brush`: which path the virtual finger follows.
    private let demoPattern = DemoPattern.named(UserDefaults.standard.string(forKey: "demoPattern"))
    /// `-demoDelay 1.5`: seconds of still fur before the first demo stroke.
    private let demoDelay = max(UserDefaults.standard.float(forKey: "demoDelay"), 0)
    /// `-cameraZoom 1.8`: moves the camera closer (macro shots for videos).
    private let cameraZoom = max(UserDefaults.standard.float(forKey: "cameraZoom"), 1)
    /// `-showTouch YES`: draws a fingertip where the demo finger touches (screen recordings show no touches).
    private let showTouch = UserDefaults.standard.bool(forKey: "showTouch")
    private var touchIndicator: CAShapeLayer?
    /// `-captureVideo YES -captureSeconds 15`: the app records its own frames at a steady 60 fps with a
    /// fixed 1/60 s step, so videos are smooth even when the simulator's screen recording is not.
    private let captureMode = UserDefaults.standard.bool(forKey: "captureVideo")
    private let captureSeconds = UserDefaults.standard.object(forKey: "captureSeconds") == nil
        ? 15 : max(UserDefaults.standard.double(forKey: "captureSeconds"), 1)
    private var recorder: FurFrameRecorder?
    private var captureFrame = 0
    /// Video time (s) of the frame just drawn, while capturing.
    var captureTime: Double? { captureMode && captureFrame > 0 ? Double(captureFrame - 1) / 60 : nil }
    private static let demoToken = NSObject()
    private var demoTime: Float = 0
    private var demoElapsed: Float = 0
    private var demoSegment = -1

    // MARK: Init

    init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device,
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let simulateFn = library.makeFunction(name: "furSimulate"),
              let resetFn = library.makeFunction(name: "furReset"),
              let hairV = library.makeFunction(name: "hairVertex"),
              let hairF = library.makeFunction(name: "hairFragment"),
              let skinV = library.makeFunction(name: "skinVertex"),
              let skinF = library.makeFunction(name: "skinFragment")
        else { return nil }

        self.device = device
        self.queue = queue

        do {
            simulatePipeline = try device.makeComputePipelineState(function: simulateFn)
            resetPipeline = try device.makeComputePipelineState(function: resetFn)
            hairPipeline = try Self.makeRenderPipeline(device: device, label: "Hair", vertex: hairV, fragment: hairF)
            skinPipeline = try Self.makeRenderPipeline(device: device, label: "Skin", vertex: skinV, fragment: skinF)
        } catch {
            print("FurSim: pipeline error \(error)")
            return nil
        }

        let depthDesc = MTLDepthStencilDescriptor()
        depthDesc.depthCompareFunction = .less
        depthDesc.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depthDesc),
              let placeholder = Self.makePlaceholderTexture(device: device) else { return nil }
        self.depthState = depthState
        self.placeholderTexture = placeholder
        self.coatTexture = placeholder

        super.init()

        buildSkin()
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 60.0
            motion.startDeviceMotionUpdates()
        }
    }

    private static func makeRenderPipeline(device: MTLDevice, label: String,
                                           vertex: MTLFunction, fragment: MTLFunction) throws -> MTLRenderPipelineState {
        let desc = MTLRenderPipelineDescriptor()
        desc.label = label
        desc.vertexFunction = vertex
        desc.fragmentFunction = fragment
        desc.colorAttachments[0].pixelFormat = colorFormat
        desc.depthAttachmentPixelFormat = depthFormat
        desc.rasterSampleCount = sampleCount
        return try device.makeRenderPipelineState(descriptor: desc)
    }

    private static func makePlaceholderTexture(device: MTLDevice) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        desc.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        var pixel: [UInt8] = [200, 140, 80, 255]
        tex.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &pixel, bytesPerRow: 4)
        return tex
    }

    /// Connects the engine to a view. Call once from the view layer.
    func attach(to view: FurMTKView) {
        view.device = device
        view.colorPixelFormat = Self.colorFormat
        view.depthStencilPixelFormat = Self.depthFormat
        view.sampleCount = Self.sampleCount
        view.clearColor = MTLClearColor(red: 0.07, green: 0.065, blue: 0.065, alpha: 1)
        view.preferredFramesPerSecond = 60
        if captureMode { view.framebufferOnly = false }
        view.delegate = self
        view.touchHandler = self
        if showTouch && touchIndicator == nil {
            let size: CGFloat = 58
            let layer = CAShapeLayer()
            layer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            layer.path = UIBezierPath(ovalIn: layer.bounds.insetBy(dx: 2, dy: 2)).cgPath
            layer.fillColor = UIColor(white: 1, alpha: 0.22).cgColor
            layer.strokeColor = UIColor(white: 1, alpha: 0.75).cgColor
            layer.lineWidth = 2.5
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = 0.35
            layer.shadowRadius = 6
            layer.shadowOffset = .zero
            layer.isHidden = true
            view.layer.addSublayer(layer)
            touchIndicator = layer
        }
    }

    // MARK: Commands from the view model

    /// Combs every hair back to its natural direction.
    func resetFur() {
        needsReset = true
    }

    /// Sets (or clears) the coat texture made from a photo. Use with `coatIndex = CoatSource.photoShaderIndex`.
    func setPhotoCoat(_ image: CGImage?, brightness: Float = 1.15) {
        photoBrightness = brightness
        guard let image else {
            coatTexture = placeholderTexture
            return
        }
        let loader = MTKTextureLoader(device: device)
        if let tex = try? loader.newTexture(cgImage: image, options: [
            .SRGB: false,
            .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
            .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue)
        ]) {
            coatTexture = tex
        }
    }

    // MARK: Coat generation

    /// Direction the fur lies in on the skin: towards the tail (+Z) and slightly away from the spine.
    private static func grain(x: Float, z: Float) -> SIMD2<Float> {
        simd_normalize(SIMD2<Float>(0.12 * x + 0.2 * sinf(z * 0.4), 1))
    }

    private static func surfaceHeight(x: Float) -> Float {
        -curvature * x * x
    }

    private static func surfaceNormal(x: Float) -> SIMD3<Float> {
        simd_normalize(SIMD3<Float>(2 * curvature * x, 1, 0))
    }

    private func buildCoat(quality: FurQuality) {
        let target = quality.strandCount
        let width = 2 * Self.halfWidth
        let depth = Self.zMax - Self.zMin
        let cols = max(1, Int((Float(target) * width / depth).squareRoot()))
        let rows = max(1, target / cols)
        let count = cols * rows

        var rng = SplitMix64(seed: 0xF00D_CA75)
        var strands = [FurStrand]()
        strands.reserveCapacity(count)

        let cellW = width / Float(cols)
        let cellD = depth / Float(rows)

        for r in 0..<rows {
            for c in 0..<cols {
                let x = -Self.halfWidth + (Float(c) + rng.unit()) * cellW
                let z = Self.zMin + (Float(r) + rng.unit()) * cellD
                let y = Self.surfaceHeight(x: x)
                let n = Self.surfaceNormal(x: x)

                // Lying direction: the grain with a bit of randomness, projected on the skin, lifted a little.
                let g = Self.grain(x: x, z: z)
                let angle = (rng.unit() - 0.5) * 0.35
                let ca = cosf(angle), sa = sinf(angle)
                let gr = SIMD2<Float>(g.x * ca - g.y * sa, g.x * sa + g.y * ca)
                var flat = SIMD3<Float>(gr.x, 0, gr.y)
                flat = simd_normalize(flat - n * simd_dot(flat, n))
                let natural = simd_normalize(flat * 0.85 + n * (0.28 + rng.unit() * 0.12))

                let length = Self.baseLength * (0.75 + rng.unit() * 0.4)
                let widthScale = 0.7 + rng.unit() * 0.6
                let seed = rng.unit()

                strands.append(FurStrand(
                    rootPos: SIMD4<Float>(x, y, z, length),
                    normal: SIMD4<Float>(n, seed),
                    groom: SIMD4<Float>(natural, 0),
                    natural: SIMD4<Float>(natural, widthScale)
                ))
            }
        }

        let nodeBytes = MemoryLayout<SIMD4<Float>>.stride * count * Self.nodes
        strandBuffer = strands.withUnsafeBytes { raw in
            device.makeBuffer(bytes: raw.baseAddress!, length: raw.count, options: .storageModeShared)
        }
        posBuffer = device.makeBuffer(length: nodeBytes, options: .storageModePrivate)
        prevBuffer = device.makeBuffer(length: nodeBytes, options: .storageModePrivate)
        strandBuffer?.label = "Strands"
        posBuffer?.label = "Positions"
        prevBuffer?.label = "Previous positions"

        strandCount = count
        builtQuality = quality
        needsReset = true
    }

    private func buildSkin() {
        let nx = 48, nz = 160
        let margin: Float = 1.0
        var verts = [SIMD4<Float>]()
        verts.reserveCapacity((nx + 1) * (nz + 1))
        for j in 0...nz {
            let z = (Self.zMin - margin) + (Self.zMax - Self.zMin + 2 * margin) * Float(j) / Float(nz)
            for i in 0...nx {
                let x = -(Self.halfWidth + margin) + 2 * (Self.halfWidth + margin) * Float(i) / Float(nx)
                verts.append(SIMD4<Float>(x, Self.surfaceHeight(x: x) - 0.01, z, 1))
            }
        }
        var indices = [UInt32]()
        indices.reserveCapacity(nx * nz * 6)
        for j in 0..<nz {
            for i in 0..<nx {
                let a = UInt32(j * (nx + 1) + i)
                let b = a + 1
                let c = a + UInt32(nx + 1)
                let d = c + 1
                indices.append(contentsOf: [a, c, b, b, c, d])
            }
        }
        skinVertexBuffer = verts.withUnsafeBytes { raw in
            device.makeBuffer(bytes: raw.baseAddress!, length: raw.count, options: .storageModeShared)
        }
        skinIndexBuffer = indices.withUnsafeBytes { raw in
            device.makeBuffer(bytes: raw.baseAddress!, length: raw.count, options: .storageModeShared)
        }
        skinIndexCount = indices.count
    }

    // MARK: Camera & picking

    private func updateCamera(size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        viewSize = size
        let aspect = Float(size.width / size.height)
        let fovy: Float = 40 * .pi / 180
        let tilt: Float = 0.42
        let target = SIMD3<Float>(0, 0, 0)
        let dist = max(4.8 / (tanf(fovy * 0.5) * aspect), 14) / cameraZoom
        cameraPos = target + SIMD3<Float>(0, cosf(tilt), sinf(tilt)) * dist

        let view = float4x4.lookAt(eye: cameraPos, target: target, up: SIMD3<Float>(0, 1, 0))
        let proj = float4x4.perspective(fovyRadians: fovy, aspect: aspect, near: 1, far: 100)
        viewProj = proj * view
        invViewProj = viewProj.inverse
    }

    /// Ray-cast a point in view coordinates (points) onto the skin.
    private func skinPoint(at location: CGPoint) -> SIMD3<Float>? {
        let x = Float(location.x / viewSize.width) * 2 - 1
        let y = 1 - Float(location.y / viewSize.height) * 2
        let nearH = invViewProj * SIMD4<Float>(x, y, 0, 1)
        let farH = invViewProj * SIMD4<Float>(x, y, 1, 1)
        let origin = nearH.xyz / nearH.w
        let dir = simd_normalize(farH.xyz / farH.w - origin)
        guard abs(dir.y) > 1e-4 else { return nil }

        var t = (0 - origin.y) / dir.y
        for _ in 0..<4 {
            let px = origin.x + dir.x * t
            t = (Self.surfaceHeight(x: px) - origin.y) / dir.y
        }
        guard t > 0 else { return nil }
        return origin + dir * t
    }

    // MARK: MTKViewDelegate (MTKView calls these on the main thread)

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        MainActor.assumeIsolated {
            updateCamera(size: view.bounds.size)
        }
    }

    nonisolated func draw(in view: MTKView) {
        MainActor.assumeIsolated {
            drawFrame(in: view)
        }
    }

    private func drawFrame(in view: MTKView) {
        let params = parameters
        if builtQuality != params.quality {
            buildCoat(quality: params.quality)
        }
        guard let strandBuffer, let posBuffer, let prevBuffer,
              let skinVertexBuffer, let skinIndexBuffer, strandCount > 0 else { return }

        let now = CACurrentMediaTime()
        let frameDt: Float = captureMode
            ? 1.0 / 60.0
            : Float(min(max(now - (lastTimestamp ?? now - 1.0 / 60.0), 1.0 / 240.0), 1.0 / 20.0))
        lastTimestamp = now
        time += frameDt

        if view.bounds.size != viewSize { updateCamera(size: view.bounds.size) }

        // Gravity follows the phone's tilt (portrait). Device: x right, y up the screen, z out of the screen.
        var g = SIMD3<Float>(0, -1, 0)
        if params.tiltGravity, let m = motion.deviceMotion {
            g = SIMD3<Float>(Float(m.gravity.x), Float(m.gravity.z), Float(-m.gravity.y))
        }
        let gravity = g * 981 * Self.gravityScale

        let breath: Float = params.breathing
            ? sinf(time * 2 * .pi * 0.28) * (0.06 + 0.04 * params.purr)
            : 0

        var u = FurUniforms()
        u.viewProj = viewProj
        u.cameraPos = SIMD4<Float>(cameraPos, 1)
        u.lightDir = SIMD4<Float>(simd_normalize(SIMD3<Float>(-0.45, 1.0, 0.25)), 0)
        u.gravity = SIMD4<Float>(gravity, Self.subStepDt)
        u.params0 = SIMD4<Float>(params.lengthScale, params.strength, Float(params.tool.rawValue), time)
        u.params1 = SIMD4<Float>(0, Float(params.coatIndex), 0.06, 0.0004)
        u.surface = SIMD4<Float>(Self.curvature, breath, 1.0, Self.hairWidth)
        u.patch = SIMD4<Float>(Self.halfWidth, Self.zMin, Self.zMax, photoBrightness)

        if demoMode { updateDemoTouch(frameDt: frameDt) }
        if showTouch { updateTouchIndicator() }

        let active: [TouchState] = touchOrder.prefix(Self.maxTouches).compactMap { touches[$0] }
        var count32 = UInt32(strandCount)

        guard let commandBuffer = queue.makeCommandBuffer() else { return }
        commandBuffer.label = "Fur frame"

        if let compute = commandBuffer.makeComputeCommandEncoder() {
            // Uniform threadgroups (the kernels skip ids past the end): works on every GPU and the simulator.
            let threadWidth = min(simulatePipeline.maxTotalThreadsPerThreadgroup,
                                  resetPipeline.maxTotalThreadsPerThreadgroup, 256)
            let group = MTLSize(width: threadWidth, height: 1, depth: 1)
            let groups = MTLSize(width: (strandCount + threadWidth - 1) / threadWidth, height: 1, depth: 1)

            compute.setBuffer(strandBuffer, offset: 0, index: 0)
            compute.setBuffer(posBuffer, offset: 0, index: 1)
            compute.setBuffer(prevBuffer, offset: 0, index: 2)
            compute.setBytes(&count32, length: MemoryLayout<UInt32>.stride, index: 4)

            if needsReset {
                needsReset = false
                compute.setComputePipelineState(resetPipeline)
                compute.setBytes(&u, length: MemoryLayout<FurUniforms>.stride, index: 3)
                compute.dispatchThreadgroups(groups, threadsPerThreadgroup: group)
            }

            compute.setComputePipelineState(simulatePipeline)
            let baseRadius = params.tool.radius
            for step in 0..<Self.subSteps {
                let f = Float(step + 1) / Float(Self.subSteps)
                u.params1.x = Float(active.count)
                withUnsafeMutableBytes(of: &u.touches) { raw in
                    let slots = raw.bindMemory(to: FurTouch.self)
                    for (i, t) in active.enumerated() {
                        let p = simd_mix(t.lastFrame, t.current, SIMD3<Float>(repeating: f))
                        let v = (t.current - t.lastFrame) / Float(Self.subSteps)
                        slots[i] = FurTouch(position: SIMD4<Float>(p, 1),
                                            velocity: SIMD4<Float>(v, baseRadius * t.radiusScale))
                    }
                }
                compute.setBytes(&u, length: MemoryLayout<FurUniforms>.stride, index: 3)
                compute.dispatchThreadgroups(groups, threadsPerThreadgroup: group)
            }
            compute.endEncoding()
        }

        if let rpd = view.currentRenderPassDescriptor, let drawable = view.currentDrawable {
            rpd.depthAttachment.clearDepth = 1
            if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: rpd) {
                enc.setDepthStencilState(depthState)
                enc.setCullMode(.none)

                enc.setRenderPipelineState(skinPipeline)
                enc.setVertexBuffer(skinVertexBuffer, offset: 0, index: 0)
                enc.setVertexBytes(&u, length: MemoryLayout<FurUniforms>.stride, index: 1)
                enc.setFragmentBytes(&u, length: MemoryLayout<FurUniforms>.stride, index: 0)
                enc.setFragmentTexture(coatTexture, index: 0)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: skinIndexCount,
                                          indexType: .uint32, indexBuffer: skinIndexBuffer, indexBufferOffset: 0)

                enc.setRenderPipelineState(hairPipeline)
                enc.setVertexBuffer(posBuffer, offset: 0, index: 0)
                enc.setVertexBuffer(strandBuffer, offset: 0, index: 1)
                enc.setVertexBytes(&u, length: MemoryLayout<FurUniforms>.stride, index: 2)
                enc.setVertexTexture(coatTexture, index: 0)
                enc.setFragmentBytes(&u, length: MemoryLayout<FurUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0,
                                   vertexCount: Self.nodes * 2, instanceCount: strandCount)
                enc.endEncoding()
            }
            if captureMode { encodeCapture(of: drawable.texture, in: commandBuffer, viewScale: view.contentScaleFactor) }
            commandBuffer.present(drawable)
        }
        commandBuffer.commit()

        onFrame?(makeStats(active: active, frameDt: frameDt))

        for id in touchOrder {
            if let cur = touches[id]?.current { touches[id]?.lastFrame = cur }
        }
    }

    private func makeStats(active: [TouchState], frameDt: Float) -> FurFrameStats {
        var maxSpeed: Float = 0
        var along: Float = 0
        var movingCount: Float = 0
        for t in active {
            let v = SIMD2<Float>(t.current.x - t.lastFrame.x, t.current.z - t.lastFrame.z)
            let dist = simd_length(v)
            let speed = dist / max(frameDt, 1e-4)
            maxSpeed = max(maxSpeed, speed)
            if speed > 1.5 {
                along += simd_dot(v / dist, Self.grain(x: t.current.x, z: t.current.z))
                movingCount += 1
            }
        }
        return FurFrameStats(isTouching: !active.isEmpty,
                             strokeSpeed: maxSpeed,
                             alongGrain: movingCount > 0 ? along / movingCount : 0,
                             frameDuration: frameDt)
    }

    // MARK: Video capture

    private func encodeCapture(of texture: MTLTexture, in commandBuffer: MTLCommandBuffer, viewScale: CGFloat) {
        if recorder == nil && captureFrame == 0 {
            recorder = FurFrameRecorder(device: device, width: texture.width, height: texture.height,
                                        seconds: captureSeconds)
            if recorder == nil { print("FurSim: video capture could not start") }
        }
        guard let recorder, captureFrame < recorder.maxFrames,
              let blit = commandBuffer.makeBlitCommandEncoder() else { return }

        recorder.slots.wait()
        let buffer = recorder.buffers[captureFrame % recorder.buffers.count]
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0,
                  sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: recorder.width, height: recorder.height, depth: 1),
                  to: buffer, destinationOffset: 0,
                  destinationBytesPerRow: recorder.width * 4,
                  destinationBytesPerImage: recorder.width * 4 * recorder.height)
        blit.endEncoding()

        var marker: CGPoint?
        if showTouch, let p = touches[ObjectIdentifier(Self.demoToken)]?.current {
            let c = viewProj * SIMD4<Float>(p + SIMD3<Float>(0, 0.6, 0), 1)
            if c.w > 0 {
                marker = CGPoint(x: CGFloat((c.x / c.w + 1) * 0.5) * CGFloat(recorder.width),
                                 y: CGFloat((1 - c.y / c.w) * 0.5) * CGFloat(recorder.height))
            }
        }
        Self.addCaptureHandler(to: commandBuffer, recorder: recorder, buffer: buffer,
                               frameIndex: captureFrame, marker: marker)
        captureFrame += 1
        if captureFrame == recorder.maxFrames { recorder.finish() }
    }

    /// Built outside the main actor: the handler runs on a Metal thread.
    nonisolated private static func addCaptureHandler(to commandBuffer: MTLCommandBuffer, recorder: FurFrameRecorder,
                                                      buffer: MTLBuffer, frameIndex: Int, marker: CGPoint?) {
        commandBuffer.addCompletedHandler { _ in
            recorder.append(buffer: buffer, frameIndex: frameIndex, marker: marker)
        }
    }

    // MARK: Demo finger

    private func updateDemoTouch(frameDt: Float) {
        let id = ObjectIdentifier(Self.demoToken)
        demoElapsed += frameDt
        guard demoElapsed >= demoDelay else { return }
        demoTime = (demoTime + frameDt).truncatingRemainder(dividingBy: demoPattern.period)

        let (segment, xz) = demoPattern.sample(at: demoTime)
        guard let xz else {
            if touches[id] != nil {
                touches[id] = nil
                touchOrder.removeAll { $0 == id }
            }
            demoSegment = segment
            return
        }
        let point = SIMD3<Float>(xz.x, Self.surfaceHeight(x: xz.x), xz.y)
        if touches[id] == nil || segment != demoSegment {
            touches[id] = TouchState(current: point, lastFrame: point, radiusScale: 1)
            if !touchOrder.contains(id) { touchOrder.append(id) }
        } else {
            touches[id]?.current = point
        }
        demoSegment = segment
    }

    /// Places the fingertip layer over the demo touch, projected to view coordinates.
    private func updateTouchIndicator() {
        guard let layer = touchIndicator else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let p = touches[ObjectIdentifier(Self.demoToken)]?.current {
            let lifted = p + SIMD3<Float>(0, 0.6, 0)   // roughly the top of the fur
            let c = viewProj * SIMD4<Float>(lifted, 1)
            if c.w > 0 {
                let x = (c.x / c.w + 1) * 0.5 * Float(viewSize.width)
                let y = (1 - c.y / c.w) * 0.5 * Float(viewSize.height)
                layer.position = CGPoint(x: CGFloat(x), y: CGFloat(y))
                layer.isHidden = false
            }
        } else {
            layer.isHidden = true
        }
        CATransaction.commit()
    }
}

/// Paths for the virtual demo finger, in surface coordinates: x across the back,
/// z from the head (top of the screen, negative) to the tail (bottom, positive). Along the fur = z grows.
struct DemoPattern {
    struct Segment {
        let duration: Float
        /// nil = finger lifted. `u` runs 0...1 over the segment.
        let path: ((Float) -> SIMD2<Float>)?
    }

    let segments: [Segment]
    var period: Float { segments.reduce(0) { $0 + $1.duration } }

    func sample(at time: Float) -> (Int, SIMD2<Float>?) {
        var t = time
        for (i, seg) in segments.enumerated() {
            if t < seg.duration || i == segments.count - 1 {
                return (i, seg.path.map { $0(min(max(t / seg.duration, 0), 1)) })
            }
            t -= seg.duration
        }
        return (0, nil)
    }

    private static func smooth(_ u: Float) -> Float { u * u * (3 - 2 * u) }
    private static func line(_ a: SIMD2<Float>, _ b: SIMD2<Float>, wobble: Float = 0) -> (Float) -> SIMD2<Float> {
        { u in
            let e = smooth(u)
            var p = a + (b - a) * e
            p.x += wobble * sinf(e * .pi * 2)
            return p
        }
    }
    private static func lift(_ d: Float) -> Segment { Segment(duration: d, path: nil) }

    static func named(_ name: String?) -> DemoPattern {
        switch name {
        case "grain":
            // Along the fur, against it (the hair stands up), then smooth it back down slowly.
            return DemoPattern(segments: [
                Segment(duration: 2.6, path: line([0.3, -5], [0.3, 4], wobble: 0.5)),
                lift(0.6),
                Segment(duration: 2.4, path: line([-0.3, 4], [-0.3, -5])),
                lift(0.9),
                Segment(duration: 3.4, path: line([0, -5.5], [0, 4.5], wobble: 0.4)),
                lift(1.2)
            ])
        case "play":
            // Fast, slow, circles, zigzag: shows that every hair follows the finger.
            return DemoPattern(segments: [
                Segment(duration: 0.8, path: line([-2, -8], [-2, 6])),
                lift(0.35),
                Segment(duration: 3.0, path: line([1.6, -8], [1.6, 6])),
                lift(0.4),
                Segment(duration: 3.2, path: { u in
                    let a = u * .pi * 2 * 1.5
                    return SIMD2<Float>(2.6 * sinf(a), -1 - 2.6 * cosf(a))
                }),
                lift(0.35),
                Segment(duration: 2.6, path: { u in
                    let tri = 2 * abs(2 * (u * 3 - floorf(u * 3 + 0.5)))  // 0...2 triangle wave
                    return SIMD2<Float>(2.6 * (tri - 1), -8 + 14 * u)
                }),
                lift(1.2)
            ])
        case "brush":
            // Three long passes side by side: the brush leaves stripes.
            return DemoPattern(segments: [
                Segment(duration: 2.0, path: line([-2.4, -9], [-2.4, 7])),
                lift(0.35),
                Segment(duration: 2.0, path: line([0, -9], [0, 7])),
                lift(0.35),
                Segment(duration: 2.0, path: line([2.4, -9], [2.4, 7])),
                lift(1.3)
            ])
        default:
            // A 3 s stroke down the back along a gentle S-curve, then a 1 s pause.
            return DemoPattern(segments: [
                Segment(duration: 3, path: { f in SIMD2<Float>(1.8 * sinf(f * 4.0), -9 + 15 * f) }),
                lift(1)
            ])
        }
    }
}

// MARK: - Touch input

extension FurRenderer: FurTouchHandler {

    /// Fixed tool size, as in the original mechanics. (Scaling by the finger's contact area made the
    /// tool radius change every frame on a real device and the hairs jump.)
    private static func radiusScale(for touch: UITouch) -> Float { 1 }

    func touchesBegan(_ set: Set<UITouch>, in view: UIView) {
        for touch in set {
            let id = ObjectIdentifier(touch)
            guard touchOrder.count < Self.maxTouches,
                  let p = skinPoint(at: touch.location(in: view)) else { continue }
            touches[id] = TouchState(current: p, lastFrame: p, radiusScale: Self.radiusScale(for: touch))
            touchOrder.append(id)
        }
    }

    func touchesMoved(_ set: Set<UITouch>, in view: UIView) {
        for touch in set {
            let id = ObjectIdentifier(touch)
            guard touches[id] != nil, let p = skinPoint(at: touch.location(in: view)) else { continue }
            touches[id]?.current = p
            touches[id]?.radiusScale = Self.radiusScale(for: touch)
        }
    }

    func touchesEnded(_ set: Set<UITouch>, in view: UIView) {
        for touch in set {
            let id = ObjectIdentifier(touch)
            touches[id] = nil
            touchOrder.removeAll { $0 == id }
        }
    }
}
