import SwiftUI
import simd

/// The photo with a frame on it: drag, pinch and turn the frame to choose which fur to use.
struct PhotoAreaView: View {
    let scan: PhotoScan
    let onChange: (FurArea) -> Void
    @State private var area: FurArea
    /// The frame when the current gesture began.
    @State private var start: FurArea?
    @Environment(\.dismiss) private var dismiss

    init(scan: PhotoScan, area: FurArea, onChange: @escaping (FurArea) -> Void) {
        self.scan = scan
        self.onChange = onChange
        _area = State(initialValue: area)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                GeometryReader { box in
                    let scale = min(box.size.width / CGFloat(scan.size.x), box.size.height / CGFloat(scan.size.y))
                    let size = CGSize(width: CGFloat(scan.size.x) * scale, height: CGFloat(scan.size.y) * scale)
                    ZStack {
                        Image(decorative: scan.photo, scale: 1).resizable()
                        AreaFrame(area: area, scale: scale)
                    }
                    .frame(width: size.width, height: size.height)
                    .clipShape(Theme.card(18))
                    .contentShape(Rectangle())
                    .gesture(gestures(scale: scale))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Text("Put the frame on the cat's back or side, with the arrow pointing to the tail. Drag to move it, pinch to resize, turn with two fingers.")
                    .font(.footnote)
                    .secondaryText()
                    .multilineTextAlignment(.center)
                Button("Use this fur") {
                    onChange(area)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            .padding(20)
            .background(Theme.ink)
            .navigationTitle("Choose the fur")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Turn", systemImage: "rotate.right") {
                        withAnimation(.easeInOut(duration: 0.2)) { area.angle += .pi / 4 }
                    }
                }
            }
        }
        .interactiveDismissDisabled()      // dragging the frame down would close the sheet
        .fontDesign(.rounded)
    }

    private func gestures(scale: CGFloat) -> some Gesture {
        let drag = DragGesture(minimumDistance: 1).onChanged { value in
            let from = begin()
            let moved = SIMD2(Float(value.translation.width / scale), Float(value.translation.height / scale))
            area.center = simd_clamp(from.center + moved, .zero, scan.size)
        }
        let resize = MagnifyGesture().onChanged { value in
            let from = begin()
            let longest = max(scan.size.x, scan.size.y)
            area.length = min(max(from.length * Float(value.magnification), longest * 0.12), longest * 1.2)
        }
        let turn = RotateGesture().onChanged { value in
            area.angle = begin().angle + Float(value.rotation.radians)
        }
        return drag.simultaneously(with: resize).simultaneously(with: turn).onEnded { _ in start = nil }
    }

    private func begin() -> FurArea {
        if let start { return start }
        start = area
        return area
    }
}

private struct AreaFrame: View {
    let area: FurArea
    let scale: CGFloat

    var body: some View {
        let width = CGFloat(area.length / 2) * scale, height = CGFloat(area.length) * scale
        Theme.card(14)
            .strokeBorder(Theme.cream, lineWidth: 3)
            .overlay(alignment: .bottom) {
                Image(systemName: "arrow.down").font(.headline.weight(.bold)).foregroundStyle(Theme.cream).padding(.bottom, 10)
            }
            .frame(width: width, height: height)
            .rotationEffect(.radians(Double(area.angle)))
            .shadow(color: .black.opacity(0.6), radius: 5)
            .position(x: CGFloat(area.center.x) * scale, y: CGFloat(area.center.y) * scale)
            .accessibilityHidden(true)
    }
}
