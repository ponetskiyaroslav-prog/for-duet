import MetalKit
import SwiftUI

@MainActor
protocol FurTouchReceiver: AnyObject {
    func touchesBegan(_ touches: Set<UITouch>, in view: UIView)
    func touchesMoved(_ touches: Set<UITouch>, in view: UIView)
    func touchesEnded(_ touches: Set<UITouch>, in view: UIView)
}

/// The Metal surface. Hands raw touches to the renderer.
final class FurMTKView: MTKView {
    weak var receiver: FurTouchReceiver?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { receiver?.touchesBegan(touches, in: self) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { receiver?.touchesMoved(touches, in: self) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { receiver?.touchesEnded(touches, in: self) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { receiver?.touchesEnded(touches, in: self) }
}

struct FurView: UIViewRepresentable {
    let renderer: FurRenderer

    func makeUIView(context: Context) -> FurMTKView {
        let view = FurMTKView(frame: .zero, device: renderer.device)
        view.isMultipleTouchEnabled = true
        renderer.attach(to: view)
        return view
    }

    func updateUIView(_ view: FurMTKView, context: Context) {}
}
