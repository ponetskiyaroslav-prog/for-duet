//
//  CatAvatar.swift
//  FurSim
//

import SwiftUI

/// Round swatch of a cat's coat: the photo coat texture, or the preset's colours.
struct CatAvatar: View {
    let coat: CoatSource
    var image: CGImage?
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            switch coat {
            case .photo:
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.gray
                }
            case .preset(let preset):
                CoatSwatch(preset: preset)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
    }
}

struct CoatSwatch: View {
    let preset: CoatPreset

    var body: some View {
        let colors = preset.swatch
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(colors[0]))
            // Stripes or patches, just enough to read as fur.
            for i in 0..<5 {
                let y = size.height * (CGFloat(i) + 0.3) / 5
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addCurve(to: CGPoint(x: size.width, y: y + size.height * 0.05),
                              control1: CGPoint(x: size.width * 0.3, y: y - size.height * 0.08),
                              control2: CGPoint(x: size.width * 0.7, y: y + size.height * 0.12))
                let color = colors[1 + (i % (colors.count - 1))]
                context.stroke(path, with: .color(color.opacity(preset == .calico ? 0.9 : 0.75)),
                               lineWidth: size.height * (preset == .calico ? 0.16 : 0.09))
            }
        }
    }
}

/// "Bond 3" with a small progress bar under it.
struct BondMeter: View {
    let level: Int
    let progress: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.pink)
                Text("Bond \(level)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .tint(.pink)
                .frame(width: 56)
                .scaleEffect(x: 1, y: 0.6, anchor: .center)
        }
    }
}
