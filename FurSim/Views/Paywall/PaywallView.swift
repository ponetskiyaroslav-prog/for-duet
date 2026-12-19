//
//  PaywallView.swift
//  FurSim
//

import SwiftUI

struct PaywallView: View {
    @State private var viewModel: PaywallViewModel
    @Environment(\.openURL) private var openURL

    init(viewModel: PaywallViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.20, green: 0.09, blue: 0.12), Color(red: 0.05, green: 0.04, blue: 0.05)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 22) {
                    Hero()
                        .padding(.top, 36)

                    VStack(spacing: 8) {
                        Text(viewModel.reason.headline)
                            .font(.system(.title, design: .rounded, weight: .bold))
                            .multilineTextAlignment(.center)
                        Text("Calm, purring company whenever you need it.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(PaywallViewModel.benefits) { benefit in
                            HStack(spacing: 12) {
                                Image(systemName: benefit.icon)
                                    .foregroundStyle(.pink)
                                    .frame(width: 26)
                                Text(benefit.text)
                                    .font(.callout)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)

                    plansSection

                    VStack(spacing: 10) {
                        Button {
                            Task { await viewModel.purchase() }
                        } label: {
                            ZStack {
                                if viewModel.isPurchasing {
                                    ProgressView()
                                } else {
                                    Text(viewModel.ctaTitle)
                                        .font(.headline)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.pink)
                        .disabled(viewModel.selectedPlan == nil || viewModel.isPurchasing)

                        Text(viewModel.legalText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        HStack(spacing: 18) {
                            Button("Restore") { Task { await viewModel.restore() } }
                            Button("Terms") { openURL(SettingsViewModel.termsURL) }
                            Button("Privacy") { openURL(SettingsViewModel.privacyURL) }
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }

            Button(action: viewModel.close) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .padding(16)
            .accessibilityLabel("Close")
        }
        .task { await viewModel.onAppear() }
        .alert("Fur & Purr", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var plansSection: some View {
        if viewModel.isLoading {
            ProgressView().frame(height: 120)
        } else if let error = viewModel.loadError {
            Text(error)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(height: 120)
        } else {
            VStack(spacing: 10) {
                ForEach(viewModel.plans) { plan in
                    PlanCard(plan: plan, isSelected: viewModel.selectedPlan?.id == plan.id) {
                        viewModel.selectedPlanID = plan.id
                    }
                }
            }
        }
    }
}

private struct Hero: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.pink.opacity(0.25))
                .frame(width: 120, height: 120)
                .blur(radius: 24)
                .scaleEffect(pulse ? 1.15 : 0.9)
            Image(systemName: "pawprint.fill")
                .font(.system(size: 54))
                .foregroundStyle(Color.pink.gradient)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { pulse = true }
        }
        .accessibilityHidden(true)
    }
}

private struct PlanCard: View {
    let plan: PaywallViewModel.Plan
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? .pink : .secondary)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(plan.title).font(.headline)
                        if let badge = plan.badge {
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.pink, in: Capsule())
                        }
                    }
                    Text(plan.hasTrial ? "Free trial, then \(plan.detail.lowercased())" : plan.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(plan.price)
                    .font(.headline)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(isSelected ? 0.12 : 0.05)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isSelected ? Color.pink : Color.white.opacity(0.1), lineWidth: isSelected ? 2 : 1))
        }
        .buttonStyle(.plain)
    }
}
