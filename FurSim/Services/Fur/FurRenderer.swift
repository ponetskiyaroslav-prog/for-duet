import CoreMotion
import MetalKit
import QuartzCore
import simd
import UIKit

/// How the fur should look and behave. Set by the view model.
struct FurLook: Equatable {
    var tool = FurTool.hand
    /// 0...1: how hard the hand presses, how deep the brush goes.
    var strength: Float = 0.5
    var lengthScale: Float = 1
    var quality = FurQuality.balanced
    var tiltGravity = true
    var breathing = true
    /// 0...1: a purring cat breathes a little deeper.
    var purr: Float = 0
}

/// What happened during one frame.
struct FurFrame {
    /// Seconds since the previous frame.
    var duration: Float
    /// The user's own finger, not the automatic hand.
    var isTouchedByUser = false
    var isTouched = false
    /// Speed of the fastest finger, cm/s.
    var speed: Float = 0
    /// -1 against the fur ... 1 along the fur. 0 while the finger rests.
    var alongGrain: Float = 0
    /// Where that finger is: on the skin (cm) and in the view (points).
    var skin: SIMD2<Float> = .zero
    var screen: CGPoint = .zero
    /// -1 left edge ... 1 right edge.
    var pan: Float = 0
}

/// Draws the fur and moves it on the GPU. Knows nothing about cats or screens: it gets a `FurLook`
/// and a coat, and tells what the fingers did through `onFrame`.
@MainActor
final class FurRenderer: NSObject, MTKViewDelegate {

    private static let stepsPerFrame = 2
    private static let stepLength: Float = 1 / 120
    private static let gravityScale: Float = 0.08     // real hair is stiffer than a chain
    private static let hairWidth: Float = 0.022
    private static let samples = 4
    private static let maxTouches = Int(FUR_MAX_TOUCHES)
    private static let nodes = Int(FUR_NODES)

    // MARK: Interface

    var look = FurLook()
    var onFrame: ((FurFrame) -> Void)?
    /// A hand that strokes by itself. It lets go while the user is touching the fur.
    var autoStroke: StrokePath? {
        didSet {
            guard autoStroke != oldValue else { return }
            endAutoTouch()
            autoTime = 0
        }
    }
    /// Draws a fingertip where the automatic hand is.
    var showsAutoFinger = false

    let device: MTLDevice
    let painter: CoatPainter

    // MARK: Metal

    private let queue: MTLCommandQueue
    private let resetPipeline: MTLComputePipelineState
    private let simulatePipeline: MTLComputePipelineState
    private let hairPipeline: MTLRenderPipelineState
    private let skinPipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let skinVertices: MTLBuffer
    private let skinIndices: MTLBuffer
    private let skinIndexCount: Int

    private struct Coat {
        let quality: FurQuality
        let count: Int
        let strands: MTLBuffer
        let positions: MTLBuffer
        let previous: MTLBuffer
    }
    private var coat: Coat?
    private var coatInProgress: FurQuality?
    private var needsReset = false
    private let governor = DensityGovernor()

    private struct Dress {
        let texture: MTLTexture
        let brightness: Float
        let tips: Float
    }
    private var dress: Dress?
    private var previousDress: Dress?
    private var dressPicture: CoatPicture?
    private var reveal: Float = 1

    // MARK: Time, camera, touches

    private weak var view: FurMTKView?
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval?
    private var frames = 1
    private var time: Float = 0
    private var step: UInt32 = 0
    private var settling: Float = 0
    private var camera = FurCamera(size: CGSize(width: 1, height: 1))
    private let zoom = Float(max(LaunchOptions.number("cameraZoom") ?? 1, 1))
    private let motion = CMMotionManager()

    private struct Finger {
        var now: SIMD3<Float>
        var before: SIMD3<Float>
        /// Simulation steps since it landed.
        var age = 0
        let isAuto: Bool
    }
    private var fingers: [ObjectIdentifier: Finger] = [:]
    private var order: [ObjectIdentifier] = []

    private static let autoID = ObjectIdentifier(FurRenderer.self)
    private var autoTime: Float = 0
    private var autoSegment = -1
    private var autoRest: Float = 0
    private let fingertip = CAShapeLayer()

    #if DEBUG
    private let captureSeconds = LaunchOptions.number("captureSeconds")
    private var recorder: FurFrameRecorder?
    private var isRecorderReady = false
    #endif

    // MARK: Setup

    /// Nil on a device without Metal.
    convenience init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device else { return nil }
        do {
            try self.init(metal: device)
        } catch {
            print("FurSim: the renderer can't start: \(error)")
            return nil
        }
    }

    private init(metal device: MTLDevice) throws {
        guard let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary() else { throw FurError.noMetal }

        func function(_ name: String) throws -> MTLFunction {
            guard let f = library.makeFunction(name: name) else { throw FurError.missingShader(name) }
            return f
        }
        func render(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = try function(vertex)
            d.fragmentFunction = try function(fragment)
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            d.depthAttachmentPixelFormat = .depth32Float
            d.rasterSampleCount = Self.samples
            return try device.makeRenderPipelineState(descriptor: d)
        }

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        let skin = FurPatch.makeSkin()
        guard let depthState = device.makeDepthStencilState(descriptor: depth),
              let vertices = device.makeBuffer(bytes: skin.vertices, length: MemoryLayout<SIMD4<Float>>.stride * skin.vertices.count),
              let indices = device.makeBuffer(bytes: skin.indices, length: MemoryLayout<UInt32>.stride * skin.indices.count)
        else { throw FurError.noMetal }

        self.device = device
        self.queue = queue
        self.depthState = depthState
        skinVertices = vertices
        skinIndices = indices
        skinIndexCount = skin.indices.count
        resetPipeline = try device.makeComputePipelineState(function: function("furReset"))
        simulatePipeline = try device.makeComputePipelineState(function: function("furSimulate"))
        hairPipeline = try render("hairVertex", "hairFragment")
        skinPipeline = try render("skinVertex", "skinFragment")
        painter = try CoatPainter(device: device, queue: queue, library: library)
        super.init()
    }

    /// Call once, from the view.
    func attach(to view: FurMTKView) {
        self.view = view
        view.colorPixelFormat = .bgra8Unorm
        view.depthStencilPixelFormat = .depth32Float
        view.sampleCount = Self.samples
        view.clearColor = MTLClearColor(red: 0.07, green: 0.065, blue: 0.065, alpha: 1)
        view.isPaused = true                  // our display link draws, so we know the exact frame times
        view.enableSetNeedsDisplay = false
        view.receiver = self
        view.delegate = self
        #if DEBUG
        if captureSeconds != nil { view.framebufferOnly = false }
        #endif

        fingertip.bounds = CGRect(x: 0, y: 0, width: 58, height: 58)
        fingertip.path = UIBezierPath(ovalIn: fingertip.bounds.insetBy(dx: 2, dy: 2)).cgPath
        fingertip.fillColor = UIColor(white: 1, alpha: 0.24).cgColor
        fingertip.strokeColor = UIColor(white: 1, alpha: 0.8).cgColor
        fingertip.lineWidth = 2.5
        fingertip.shadowOpacity = 0.35
        fingertip.shadowRadius = 6
        fingertip.shadowOffset = .zero
        fingertip.isHidden = true
        view.layer.addSublayer(fingertip)

        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        self.link?.invalidate()
        self.link = link
        if wantsToRun { setRunning(true) }
    }

    private var wantsToRun = false

    /// Stops drawing (and the motion sensor) while the fur can't be seen.
    func setRunning(_ running: Bool) {
        wantsToRun = running
        lastTime = nil
        link?.isPaused = !running
        if running, motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive {
            motion.deviceMotionUpdateInterval = 1 / 60
            motion.startDeviceMotionUpdates()
        } else if !running {
            motion.stopDeviceMotionUpdates()
            fingers.removeAll()
            order.removeAll()
            autoSegment = -1
        }
    }

    // MARK: Commands

    /// Lets every hair lie back the way it grew, over about a second.
    func combBack() { settling = 1.2 }

    /// Dresses the cat in another coat. With `animated` the new fur grows in from the head to the tail.
    func wear(_ picture: CoatPicture, animated: Bool) {
        guard picture != dressPicture, let texture = painter.texture(for: picture) else { return }
        dressPicture = picture
        var isPhoto = false
        if case .image = picture { isPhoto = true }
        previousDress = dress
        // Shading darkens the hair to about 0.8 of its colour; a photo coat has to match the photo.
        dress = Dress(texture: texture, brightness: isPhoto ? 1.25 : 1, tips: isPhoto ? 0.3 : 1)
        reveal = animated && previousDress != nil ? 0 : 1
    }

    // MARK: Frame clock

    @objc private func tick(_ link: CADisplayLink) {
        // Count whole screen refreshes. Measuring with a clock instead gives 15 ms, then 18 ms, and the
        // fur visibly stutters; ignoring lost frames (as before) makes the fur move in slow motion.
        let elapsed = link.targetTimestamp - (lastTime ?? link.targetTimestamp - 1 / 60)
        lastTime = link.targetTimestamp
        frames = min(max(Int((elapsed * 60).rounded()), 1), 3)
        #if DEBUG
        if captureSeconds != nil { frames = 1 }
        #endif
        view?.draw()
    }

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    nonisolated func draw(in view: MTKView) {
        MainActor.assumeIsolated { drawFrame(in: view) }
    }

    // MARK: Coat

    private func growCoatIfNeeded() {
        let quality = look.quality
        guard coat?.quality != quality, coatInProgress != quality else { return }
        coatInProgress = quality
        Task {
            let strands = await Task.detached(priority: .userInitiated) {
                FurPatch.makeStrands(count: quality.strandCount)
            }.value
            guard coatInProgress == quality else { return }
            coatInProgress = nil
            let bytes = MemoryLayout<SIMD4<Float>>.stride * strands.count * Self.nodes
            guard let strandBuffer = device.makeBuffer(bytes: strands, length: MemoryLayout<FurStrand>.stride * strands.count),
                  let positions = device.makeBuffer(length: bytes, options: .storageModePrivate),
                  let previous = device.makeBuffer(length: bytes, options: .storageModePrivate) else { return }
            coat = Coat(quality: quality, count: strands.count, strands: strandBuffer, positions: positions, previous: previous)
            needsReset = true
            governor.reset()
        }
    }

    // MARK: Drawing

    private func drawFrame(in view: MTKView) {
        growCoatIfNeeded()
        if camera.size != view.bounds.size { camera = FurCamera(size: view.bounds.size, zoom: zoom) }

        let duration = Float(frames) / 60
        time += duration
        moveAutoHand(duration)
        settling = max(0, settling - duration)
        if reveal < 1 {
            reveal = min(1, reveal + duration / 1.1)
            if reveal >= 1 { previousDress = nil }
        }

        guard let coat, let dress, let buffer = queue.makeCommandBuffer() else { return }
        let active = order.prefix(Self.maxTouches).compactMap { fingers[$0] }
        var u = makeUniforms(coat: coat, dress: dress)

        if let encoder = buffer.makeComputeCommandEncoder() {
            simulate(coat, fingers: active, uniforms: &u, encoder: encoder)
            encoder.endEncoding()
        }
        if let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable {
            if let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) {
                draw(coat, dress: dress, uniforms: &u, encoder: encoder)
                encoder.endEncoding()
            }
            #if DEBUG
            capture(drawable.texture, in: buffer)
            #endif
            buffer.present(drawable)
        }
        #if !targetEnvironment(simulator)
        Self.watch(buffer, governor: governor)
        #endif
        buffer.commit()

        report(active, duration: duration)
        updateFingertip()
        for id in order {
            guard var finger = fingers[id] else { continue }
            finger.before = finger.now
            finger.age += frames * Self.stepsPerFrame
            fingers[id] = finger
        }
    }

    /// Outside the main actor: Metal calls the handler on its own thread.
    nonisolated private static func watch(_ buffer: MTLCommandBuffer, governor: DensityGovernor) {
        buffer.addCompletedHandler { governor.record(gpuTime: $0.gpuEndTime - $0.gpuStartTime) }
    }

    private func makeUniforms(coat: Coat, dress: Dress) -> FurUniforms {
        // Gravity follows the phone. Device axes: x right, y up the screen, z out of the screen.
        var down = SIMD3<Float>(0, -1, 0)
        if look.tiltGravity, let g = motion.deviceMotion?.gravity {
            down = SIMD3(Float(g.x), Float(g.z), Float(-g.y))
        }
        let share = governor.fraction
        let before = previousDress ?? dress

        var u = FurUniforms()
        u.viewProj = camera.viewProjection
        u.cameraPos = SIMD4(camera.position, 1)
        u.lightDir = SIMD4(simd_normalize(SIMD3<Float>(-0.45, 1, 0.25)), 0)
        u.gravity = SIMD4(down * 981 * Self.gravityScale, Self.stepLength)
        u.lengthScale = look.lengthScale
        u.strength = look.strength
        u.hairWidth = Self.hairWidth / Float(share.squareRoot())    // fewer hairs are a little thicker
        u.curvature = FurPatch.curvature
        u.breath = look.breathing ? sinf(time * 2 * .pi * 0.28) * (0.06 + 0.04 * look.purr) : 0
        u.plasticity = 0.06
        u.relax = settling > 0 ? 0.04 : 0.0004
        u.coatReveal = reveal
        u.halfWidth = FurPatch.halfWidth
        u.zMin = FurPatch.zMin
        u.zMax = FurPatch.zMax
        u.coatLook = SIMD4(dress.brightness, dress.tips, before.brightness, before.tips)
        u.tool = UInt32(look.tool.rawValue)
        u.strandCount = UInt32(Double(coat.count) * share)
        return u
    }

    private func simulate(_ coat: Coat, fingers: [Finger], uniforms u: inout FurUniforms, encoder: MTLComputeCommandEncoder) {
        // Whole threadgroups (the kernels skip numbers past the last hair): works on every GPU.
        let width = min(simulatePipeline.maxTotalThreadsPerThreadgroup, resetPipeline.maxTotalThreadsPerThreadgroup, 256)
        let group = MTLSize(width: width, height: 1, depth: 1)
        encoder.setBuffer(coat.strands, offset: 0, index: 0)
        encoder.setBuffer(coat.positions, offset: 0, index: 1)
        encoder.setBuffer(coat.previous, offset: 0, index: 2)

        func run(_ pipeline: MTLComputePipelineState, hairs: Int) {
            encoder.setComputePipelineState(pipeline)
            encoder.setBytes(&u, length: MemoryLayout<FurUniforms>.stride, index: 3)
            encoder.dispatchThreadgroups(MTLSize(width: (hairs + width - 1) / width, height: 1, depth: 1), threadsPerThreadgroup: group)
        }

        if needsReset {
            needsReset = false
            let drawn = u.strandCount
            u.strandCount = UInt32(coat.count)
            run(resetPipeline, hairs: coat.count)
            u.strandCount = drawn
        }

        let steps = frames * Self.stepsPerFrame
        u.touchCount = UInt32(fingers.count)
        for i in 1...steps {
            step &+= 1
            u.step = step
            let part = Float(i) / Float(steps)
            withUnsafeMutableBytes(of: &u.touches) { raw in
                let slots = raw.bindMemory(to: FurTouch.self)
                for (j, finger) in fingers.enumerated() {
                    // A finger lands over a tenth of a second, so hairs don't snap down in one frame.
                    let press = min(Float(finger.age + i) / 12, 1)
                    slots[j] = FurTouch(position: SIMD4(simd_mix(finger.before, finger.now, SIMD3(repeating: part)), press),
                                        velocity: SIMD4((finger.now - finger.before) / Float(steps), look.tool.radius))
                }
            }
            run(simulatePipeline, hairs: Int(u.strandCount))
        }
    }

    private func draw(_ coat: Coat, dress: Dress, uniforms u: inout FurUniforms, encoder: MTLRenderCommandEncoder) {
        let size = MemoryLayout<FurUniforms>.stride
        let previous = previousDress?.texture ?? dress.texture
        encoder.setDepthStencilState(depthState)
        encoder.setFragmentBytes(&u, length: size, index: 0)
        encoder.setFragmentTexture(dress.texture, index: 0)
        encoder.setFragmentTexture(previous, index: 1)

        encoder.setRenderPipelineState(skinPipeline)
        encoder.setVertexBuffer(skinVertices, offset: 0, index: 0)
        encoder.setVertexBytes(&u, length: size, index: 1)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: skinIndexCount, indexType: .uint32,
                                      indexBuffer: skinIndices, indexBufferOffset: 0)

        encoder.setRenderPipelineState(hairPipeline)
        encoder.setVertexBuffer(coat.positions, offset: 0, index: 0)
        encoder.setVertexBuffer(coat.strands, offset: 0, index: 1)
        encoder.setVertexBytes(&u, length: size, index: 2)
        encoder.setVertexTexture(dress.texture, index: 0)
        encoder.setVertexTexture(previous, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Self.nodes * 2,
                               instanceCount: Int(u.strandCount))
    }

    private func report(_ active: [Finger], duration: Float) {
        var frame = FurFrame(duration: duration)
        frame.isTouched = !active.isEmpty
        frame.isTouchedByUser = active.contains { !$0.isAuto }
        var fastest: Float = -1
        for finger in active {
            let move = SIMD2(finger.now.x - finger.before.x, finger.now.z - finger.before.z)
            let distance = simd_length(move)
            guard distance > fastest else { continue }
            fastest = distance
            frame.speed = distance / duration
            frame.alongGrain = frame.speed > 1.5 ? simd_dot(move / distance, FurPatch.grain(x: finger.now.x, z: finger.now.z)) : 0
            frame.skin = SIMD2(finger.now.x, finger.now.z)
            frame.screen = camera.screenPoint(of: finger.now + SIMD3(0, 0.6, 0)) ?? .zero
            frame.pan = Float(frame.screen.x / camera.size.width) * 2 - 1
        }
        onFrame?(frame)
    }

    // MARK: The automatic hand

    private func moveAutoHand(_ duration: Float) {
        guard let path = autoStroke else { return }
        // The user's finger comes first; the hand comes back a moment after it has gone.
        if fingers.contains(where: { !$0.value.isAuto }) {
            autoRest = 1.5
            endAutoTouch()
            autoTime = 0
            return
        }
        if autoRest > 0 {
            autoRest -= duration
            return
        }
        autoTime += duration
        let (segment, point) = path.sample(at: autoTime)
        guard let point else {
            endAutoTouch()
            return
        }
        let p = SIMD3(point.x, FurPatch.height(x: point.x), point.y)
        if segment != autoSegment || fingers[Self.autoID] == nil {
            endAutoTouch()
            fingers[Self.autoID] = Finger(now: p, before: p, isAuto: true)
            order.append(Self.autoID)
            autoSegment = segment
        } else {
            fingers[Self.autoID]?.now = p
        }
    }

    private func endAutoTouch() {
        fingers[Self.autoID] = nil
        order.removeAll { $0 == Self.autoID }
        autoSegment = -1
    }

    private var autoFingerPoint: CGPoint? {
        guard showsAutoFinger, let p = fingers[Self.autoID]?.now else { return nil }
        return camera.screenPoint(of: p + SIMD3(0, 0.6, 0))
    }

    private func updateFingertip() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let point = autoFingerPoint {
            fingertip.position = point
            fingertip.isHidden = false
        } else {
            fingertip.isHidden = true
        }
        CATransaction.commit()
    }
}

// MARK: - Touches

extension FurRenderer: FurTouchReceiver {
    func touchesBegan(_ touches: Set<UITouch>, in view: UIView) {
        for touch in touches {
            guard order.count < Self.maxTouches, let p = camera.skinPoint(at: touch.location(in: view)) else { continue }
            let id = ObjectIdentifier(touch)
            fingers[id] = Finger(now: p, before: p, isAuto: false)
            if !order.contains(id) { order.append(id) }
        }
    }

    func touchesMoved(_ touches: Set<UITouch>, in view: UIView) {
        for touch in touches {
            guard let p = camera.skinPoint(at: touch.location(in: view)) else { continue }
            fingers[ObjectIdentifier(touch)]?.now = p
        }
    }

    func touchesEnded(_ touches: Set<UITouch>, in view: UIView) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            fingers[id] = nil
            order.removeAll { $0 == id }
        }
    }
}

// MARK: - Video for CI

#if DEBUG
extension FurRenderer {
    /// `-captureSeconds 15`: saves the first seconds as Documents/capture.mp4 at an even 60 fps. The
    /// simulator's own screen recording loses frames, and smooth fur looks jumpy on it.
    private func capture(_ texture: MTLTexture, in buffer: MTLCommandBuffer) {
        guard let seconds = captureSeconds else { return }
        if !isRecorderReady {
            isRecorderReady = true
            recorder = FurFrameRecorder(device: device, width: texture.width, height: texture.height, seconds: seconds)
        }
        var marker: CGPoint?
        if let point = autoFingerPoint {
            marker = CGPoint(x: point.x / camera.size.width * CGFloat(texture.width),
                             y: point.y / camera.size.height * CGFloat(texture.height))
        }
        recorder?.record(texture, in: buffer, marker: marker)
    }
}
#endif
