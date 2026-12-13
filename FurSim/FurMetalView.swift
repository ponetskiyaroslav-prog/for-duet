//
//  FurMetalView.swift
//  FurSim
//

import MetalKit
import SwiftUI

/// MTKView that forwards raw multi-touch to the renderer.
final class TouchMTKView: MTKView {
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
    let settings: FurSettings

    final class Coordinator {
        var renderer: FurRenderer?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let view = TouchMTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        guard let renderer = FurRenderer(view: view, settings: settings) else {
            let label = UILabel()
            label.text = "Metal недоступен на этом устройстве"
            label.textAlignment = .center
            label.textColor = .white
            label.backgroundColor = .black
            return label
        }
        view.delegate = renderer
        view.touchHandler = renderer
        context.coordinator.renderer = renderer
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
