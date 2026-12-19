//
//  PettingScreen.swift
//  FurSim
//

import SwiftUI

struct PettingScreen: View {
    @Bindable var viewModel: PettingViewModel
    /// `-hideUI YES` launch argument: fur only, for screen recordings.
    private let hideUI = UserDefaults.standard.bool(forKey: "hideUI")

    var body: some View {
        ZStack {
            if let renderer = viewModel.renderer {
                FurMetalView(renderer: renderer)
                    .ignoresSafeArea()
                    .accessibilityLabel("Fur of \(viewModel.cat.name). Stroke with your finger.")
            } else {
                MetalUnavailableView()
            }

            VStack(spacing: 0) {
                TopBar(viewModel: viewModel)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                Spacer()
                ToolDock(viewModel: viewModel)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }
            .opacity(hideUI ? 0 : (viewModel.controlsDimmed ? 0.12 : 1))
            .animation(.easeInOut(duration: 0.5), value: viewModel.controlsDimmed)

            if !hideUI, let level = viewModel.bondLevelUp {
                BondToast(name: viewModel.cat.name, level: level) {
                    viewModel.dismissBondLevelUp()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.4), value: viewModel.bondLevelUp)
    }
}

private struct TopBar: View {
    let viewModel: PettingViewModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: viewModel.openCats) {
                HStack(spacing: 10) {
                    CatAvatar(coat: viewModel.cat.coat, image: viewModel.catCoatImage, size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(viewModel.cat.name)
                                .font(.headline)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                        PurrStatus(purr: viewModel.purr)
                    }
                }
                .padding(.leading, 6)
                .padding(.trailing, 14)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Choose or add a cat")

            Spacer()

            RoundIconButton(systemName: "arrow.counterclockwise", label: "Comb fur back", action: viewModel.resetFur)
            RoundIconButton(systemName: "gearshape.fill", label: "Settings", action: viewModel.openSettings)
        }
    }
}

private struct PurrStatus: View {
    let purr: Double

    var body: some View {
        HStack(spacing: 4) {
            PurrWave(level: purr)
                .frame(width: 22, height: 10)
            Text(purr > 0.05 ? (purr > 0.6 ? "Purring loudly" : "Purring") : "Stroke along the fur")
                .font(.caption)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
        }
        .animation(.easeInOut(duration: 0.3), value: purr > 0.05)
    }
}

/// Little animated bars that grow with the purr.
private struct PurrWave: View {
    let level: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: level < 0.02)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    let wave = 0.5 + 0.5 * sin(t * 9 + Double(i) * 1.3)
                    Capsule()
                        .fill(Color.pink.opacity(0.85))
                        .frame(width: 3, height: 3 + 7 * level * wave)
                }
            }
        }
    }
}

private struct ToolDock: View {
    @Bindable var viewModel: PettingViewModel

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ForEach(FurTool.allCases) { tool in
                    ToolButton(tool: tool,
                               isSelected: viewModel.tool == tool,
                               isLocked: tool.isPremium && !viewModel.isPremium) {
                        viewModel.select(tool: tool)
                    }
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "hand.point.up.left")
                    .foregroundStyle(.secondary)
                Slider(value: $viewModel.strength, in: 0...1)
                    .tint(.pink)
                    .accessibilityLabel(viewModel.tool == .hand ? "Pressure" : "Brush depth")
                Text(viewModel.tool == .hand ? "Pressure" : "Depth")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(width: 62, alignment: .trailing)
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct ToolButton: View {
    let tool: FurTool
    let isSelected: Bool
    let isLocked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: tool.systemImage)
                Text(tool.title)
                    .font(.subheadline.weight(.semibold))
                if isLocked {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(isSelected ? Color.white.opacity(0.22) : Color.white.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? Color.white.opacity(0.5) : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct BondToast: View {
    let name: String
    let level: Int
    let onDismiss: () -> Void

    var body: some View {
        VStack {
            HStack(spacing: 10) {
                Image(systemName: "heart.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.pink)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bond level \(level)")
                        .font(.subheadline.weight(.semibold))
                    Text("\(name) trusts you a little more.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.top, 70)
            .onTapGesture(perform: onDismiss)
            Spacer()
        }
        .task {
            try? await Task.sleep(for: .seconds(3))
            onDismiss()
        }
        .sensoryFeedback(.success, trigger: level)
    }
}

struct RoundIconButton: View {
    let systemName: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct MetalUnavailableView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
            Text("This device can't draw the fur.")
                .font(.headline)
            Text("Fur & Purr needs Metal graphics.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}
