import SwiftUI

/// Colours and shapes shared by every screen: warm dark surfaces, cream actions, coral hearts.
enum Theme {
    static let ink = Color(red: 0.085, green: 0.070, blue: 0.062)
    static let surface = Color(red: 0.145, green: 0.122, blue: 0.108)
    static let raised = Color.white.opacity(0.09)
    static let cream = Color(red: 1.0, green: 0.945, blue: 0.875)
    static let coral = Color(red: 1.0, green: 0.50, blue: 0.42)
    static let secondary = Color(red: 1.0, green: 0.945, blue: 0.875).opacity(0.68)

    static let panel = UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous)
    static func card(_ radius: CGFloat = 20) -> RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}

/// The main action of a screen: cream, full width.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Theme.cream, in: Theme.card(18))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.35)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// A quiet second choice.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.secondary)
            .frame(minHeight: 44)
            .padding(.horizontal, 12)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Round glass button over the fur.
struct GlassButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.cream)
                .frame(width: 46, height: 46)
                .background(.ultraThinMaterial, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A round picture of a coat.
struct CoatAvatar: View {
    let image: CGImage?
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                Theme.surface
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Theme.cream.opacity(0.35), lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// A thin bar from 0 to 1.
struct Meter: View {
    let value: Double
    var tint = Theme.coral

    var body: some View {
        GeometryReader { box in
            Capsule().fill(Theme.cream.opacity(0.16))
                .overlay(alignment: .leading) {
                    Capsule().fill(tint).frame(width: max(box.size.height, box.size.width * min(max(value, 0), 1)))
                }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// Text that explains, under a title.
extension View {
    func secondaryText() -> some View { foregroundStyle(Theme.secondary) }
}
