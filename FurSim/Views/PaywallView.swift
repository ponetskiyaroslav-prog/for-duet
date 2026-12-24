import SwiftUI

/// The cat stays alive above the offer: it is stroked, or brushed, while the user reads.
struct PaywallView: View {
    @Bindable var viewModel: PaywallViewModel
    @State private var showsPrivacy = false

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 0) {
                Spacer(minLength: 150)       // the cat
                offer
            }
            VStack(spacing: 0) {             // small screens and large text
                Color.clear.frame(height: 110)
                ScrollView { offer }
            }
        }
        .overlay(alignment: .topLeading) {
            GlassButton(symbol: "xmark", label: "Close", action: viewModel.close).padding(16)
        }
        .accessibilityAddTraits(.isModal)
        .task { await viewModel.load() }
        .alert("Fur & Purr Premium", isPresented: Binding(get: { viewModel.message != nil }, set: { if !$0 { viewModel.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.message ?? "")
        }
        .sheet(isPresented: $showsPrivacy) { NavigationStack { PrivacyView() }.fontDesign(.rounded) }
    }

    private var offer: some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text("Fur & Purr Premium").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.coral)
                Text(viewModel.reason.headline).font(.title.weight(.bold)).foregroundStyle(Theme.cream)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
            }

            VStack(alignment: .leading, spacing: 11) {
                ForEach(viewModel.benefits) { benefit in
                    HStack(spacing: 12) {
                        Image(systemName: benefit.symbol).font(.body.weight(.semibold)).foregroundStyle(Theme.coral).frame(width: 26)
                            .accessibilityHidden(true)
                        Text(benefit.text).font(.callout).foregroundStyle(Theme.cream)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            plans

            VStack(spacing: 8) {
                Button { Task { await viewModel.buy() } } label: {
                    if viewModel.isWorking { ProgressView().tint(Theme.ink) } else { Text(viewModel.buttonTitle) }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(viewModel.selected == nil || viewModel.isWorking)

                Text(viewModel.terms).font(.caption).secondaryText().multilineTextAlignment(.center)

                HStack(spacing: 6) {
                    Button("Restore") { Task { await viewModel.restore() } }
                    Link("Terms", destination: AppLinks.terms)
                    Button("Privacy") { showsPrivacy = true }
                }
                .buttonStyle(QuietButtonStyle())
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 24)
        .background {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: Theme.ink.opacity(0.94), location: 0.09), .init(color: Theme.ink, location: 0.3)],
                           startPoint: .top, endPoint: .bottom)
                .padding(.top, -50)
                .ignoresSafeArea()
        }
    }

    @ViewBuilder private var plans: some View {
        if !viewModel.plans.isEmpty {
            VStack(spacing: 10) {
                ForEach(viewModel.plans) { plan in
                    PlanRow(plan: plan, isSelected: viewModel.selected?.id == plan.id) { viewModel.selectedID = plan.id }
                }
            }
            .sensoryFeedback(.selection, trigger: viewModel.selectedID)
        } else if viewModel.isLoading {
            ProgressView().tint(Theme.cream).frame(height: 130)
        } else {
            VStack(spacing: 10) {
                Text("The App Store can't be reached right now.").font(.callout).foregroundStyle(Theme.cream)
                HStack(spacing: 6) {
                    Button("Try again") { Task { await viewModel.load() } }
                    if viewModel.canUnlockForTesting {
                        Button("Unlock for testing", action: viewModel.unlockForTesting)
                    }
                }
                .buttonStyle(QuietButtonStyle())
            }
            .frame(height: 130)
        }
    }
}

private struct PlanRow: View {
    let plan: PaywallViewModel.Plan
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(isSelected ? Theme.coral : Theme.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(plan.title).font(.headline).foregroundStyle(Theme.cream)
                        if let badge = plan.badge {
                            Text(badge).font(.caption2.weight(.bold)).foregroundStyle(Theme.ink)
                                .padding(.horizontal, 7).padding(.vertical, 3).background(Theme.coral, in: Capsule())
                        }
                    }
                    if let trial = plan.trial { Text("\(trial) free").font(.caption).secondaryText() }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(plan.price).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.cream)
                    if let detail = plan.detail { Text(detail).font(.caption).secondaryText() }
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 62)
            .background(Theme.surface, in: Theme.card(18))
            .overlay { Theme.card(18).strokeBorder(isSelected ? Theme.coral : .clear, lineWidth: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
