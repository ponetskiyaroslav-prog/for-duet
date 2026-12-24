import SwiftUI

struct PettingScreen: View {
    @Bindable var viewModel: PettingViewModel
    let showsControls: Bool
    private let isRecording = LaunchOptions.flag("hideUI")
    private let keepsControls = LaunchOptions.flag("keepControls")

    private var controlsOpacity: Double {
        if !showsControls || isRecording { return 0 }
        return viewModel.areControlsHidden && !keepsControls ? 0 : 1
    }

    var body: some View {
        ZStack {
            if let renderer = viewModel.renderer {
                FurView(renderer: renderer)
                    .ignoresSafeArea()
                    .accessibilityElement()
                    .accessibilityLabel("\(viewModel.cat.name)'s fur")
                    .accessibilityHint("Double tap to stroke")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { viewModel.strokeOnce() }
            } else {
                NoMetalView()
            }

            // Keeps the controls readable on a white cat.
            VStack {
                LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom).frame(height: 170)
                Spacer()
                LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom).frame(height: 170)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .opacity(controlsOpacity)

            HeartsLayer(viewModel: viewModel)

            VStack {
                TopBar(viewModel: viewModel)
                Spacer()
                ToolDock(viewModel: viewModel)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .opacity(controlsOpacity)
            .allowsHitTesting(controlsOpacity > 0)
            .accessibilityHidden(!showsControls)

            if showsControls, !isRecording, let toast = viewModel.toast {
                ToastView(toast: toast, cat: viewModel.cat, dismiss: viewModel.dismissToast)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.45), value: controlsOpacity)
        .animation(.spring(duration: 0.45), value: viewModel.toast)
    }
}

// MARK: - Top

private struct TopBar: View {
    let viewModel: PettingViewModel

    var body: some View {
        HStack(spacing: 10) {
            CatChip(viewModel: viewModel)
            Spacer(minLength: 0)
            GlassButton(symbol: "moon.fill", label: "Nap mode", action: viewModel.startNap)
            GlassButton(symbol: "gearshape.fill", label: "Settings", action: viewModel.openSettings)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

private struct CatChip: View {
    let viewModel: PettingViewModel

    var body: some View {
        Button(action: viewModel.openCats) {
            HStack(spacing: 10) {
                CoatAvatar(image: viewModel.catSwatch, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(viewModel.cat.name).font(.headline).lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
                    }
                    PurrLine(purr: viewModel.purr)
                }
            }
            .foregroundStyle(Theme.cream)
            .padding(.leading, 5)
            .padding(.trailing, 16)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(viewModel.cat.name), \(PurrLine.text(viewModel.purr))")
        .accessibilityHint("Shows your cats")
    }
}

private struct PurrLine: View {
    let purr: Double

    static func text(_ purr: Double) -> String {
        switch purr {
        case ..<0.05: return "Stroke along the fur"
        case ..<0.6: return "Purring"
        default: return "Purring loudly"
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            if purr >= 0.05 {
                Meter(value: purr).frame(width: 26)
            }
            Text(Self.text(purr)).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .animation(.easeInOut(duration: 0.25), value: purr)
    }
}

// MARK: - Bottom

private struct ToolDock: View {
    @Bindable var viewModel: PettingViewModel

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(FurTool.allCases) { tool in
                    ToolButton(tool: tool, isSelected: viewModel.tool == tool,
                               isLocked: tool.isPremium && !viewModel.isPremium) { viewModel.select(tool) }
                }
            }
            .padding(4)
            .background(Theme.raised, in: Theme.card(20))

            VStack(alignment: .leading, spacing: 0) {
                Text(viewModel.tool == .hand ? "Pressure" : "Depth")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.secondary)
                Slider(value: $viewModel.strength, in: 0...1)
                    .accessibilityLabel(viewModel.tool == .hand ? "Pressure" : "Brush depth")
            }

            Button(action: viewModel.combBack) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.cream)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Smooth the fur back")
        }
        .padding(8)
        .background(.ultraThinMaterial, in: Theme.card(26))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

private struct ToolButton: View {
    let tool: FurTool
    let isSelected: Bool
    let isLocked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: tool.symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(isSelected ? Theme.ink : Theme.cream)
                .frame(width: 52, height: 44)
                .background(isSelected ? Theme.cream : .clear, in: Theme.card(16))
                .overlay(alignment: .topTrailing) {
                    if isLocked {
                        Image(systemName: "lock.fill").font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.secondary).padding(5)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityLabel(tool.title)
        .accessibilityValue(isLocked ? "Premium" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Feedback

/// Hearts that float up from the cat's favorite spot.
private struct HeartsLayer: View {
    let viewModel: PettingViewModel

    var body: some View {
        ZStack {
            ForEach(viewModel.hearts) { heart in
                FloatingHeart(seed: heart.id) { viewModel.removeHeart(heart.id) }.position(heart.point)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .sensoryFeedback(.impact(weight: .light), trigger: viewModel.hearts.last?.id) { _, new in new != nil }
    }
}

private struct FloatingHeart: View {
    let seed: Int
    let onEnd: () -> Void
    @State private var isUp = false

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 34))
            .foregroundStyle(Theme.coral)
            .shadow(color: .black.opacity(0.3), radius: 6)
            .scaleEffect(isUp ? 1 : 0.3)
            .offset(x: isUp ? CGFloat(seed % 3 - 1) * 26 : 0, y: isUp ? -150 : -40)
            .opacity(isUp ? 0 : 1)
            .task {
                withAnimation(.easeOut(duration: 1.6)) { isUp = true }
                try? await Task.sleep(for: .seconds(1.7))
                onEnd()
            }
    }
}

private struct ToastView: View {
    let toast: PettingViewModel.Toast
    let cat: CatProfile
    let dismiss: () -> Void

    private var title: String {
        switch toast {
        case .bond(let level): return "Bond \(level): \(CatProfile.title(forLevel: level))"
        case .favoriteSpot: return "You found \(cat.name)'s favorite spot"
        }
    }

    private var text: String {
        switch toast {
        case .bond: return "\(cat.name) trusts you a little more."
        case .favoriteSpot: return "Stroke here and the purring grows twice as fast."
        }
    }

    var body: some View {
        VStack {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill").font(.title3).foregroundStyle(Theme.coral)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.cream)
                    Text(text).font(.caption).secondaryText()
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(.regularMaterial, in: Theme.card())
            .onTapGesture(perform: dismiss)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 72)
        .accessibilityElement(children: .combine)
        .task(id: toast) {
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled { dismiss() }
        }
        .sensoryFeedback(.success, trigger: toast)
    }
}

private struct NoMetalView: View {
    var body: some View {
        ContentUnavailableView("This iPhone can't draw the fur", systemImage: "exclamationmark.triangle",
                               description: Text("Fur & Purr needs Metal graphics."))
            .background(Theme.ink)
    }
}
