//
//  FurMetalView.swift
//  FurSim
//

import MetalKit
import SwiftUI

@MainActor
protocol FurTouchHandler: AnyObject {
    func touchesBegan(_ touches: Set<UITouch>, in view: UIView)
    func touchesMoved(_ touches: Set<UITouch>, in view: UIView)
    func touchesEnded(_ touches: Set<UITouch>, in view: UIView)
}

/// MTKView that forwards raw multi-touch to the fur engine.
final class FurMTKView: MTKView {
    weak var touchHandler: FurTouchHandler?

    override init(frame frameRect: CGRect, device: MTLDevice?) {
        super.init(frame: frameRect, device: device)
        isMultipleTouchEnabled = true
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        isMultipleTouchEnabled = true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchHandler?.touchesBegan(touches, in: self)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchHandler?.touchesMoved(touches, in: self)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchHandler?.touchesEnded(touches, in: self)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchHandler?.touchesEnded(touches, in: self)
    }
}

struct FurMetalView: UIViewRepresentable {
    let renderer: FurRenderer

    func makeUIView(context: Context) -> FurMTKView {
        let view = FurMTKView(frame: .zero, device: renderer.device)
        renderer.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: FurMTKView, context: Context) {}
}
