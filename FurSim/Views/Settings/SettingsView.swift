//
//  SettingsView.swift
//  FurSim
//

import StoreKit
import SwiftUI

struct SettingsView: View {
    @State private var viewModel: SettingsViewModel

    init(viewModel: SettingsViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if viewModel.isPremium {
                        Label("Premium is active", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.pink)
                        Button("Manage subscription", action: viewModel.manageSubscription)
                    } else {
                        Button(action: viewModel.upgrade) {
                            Label("Get Premium", systemImage: "sparkles")
                                .font(.headline)
                        }
                    }
                    Button("Restore purchases") { Task { await viewModel.restore() } }
                    if let message = viewModel.restoreMessage {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Premium")
                }

                Section("Sound and feel") {
                    VStack(alignment: .leading) {
                        Text("Purr volume")
                        Slider(value: $viewModel.settings.purrVolume, in: 0...1)
                            .tint(.pink)
                    }
                    Toggle("Fur sounds while stroking", isOn: $viewModel.settings.strokeSounds)
                    Toggle("Purr vibration", isOn: $viewModel.settings.haptics)
                }

                Section {
                    VStack(alignment: .leading) {
                        Text("Fur length")
                        Slider(value: $viewModel.settings.furLength, in: 0.6...1.6)
                            .tint(.pink)
                    }
                    Picker("Density", selection: Binding(
                        get: { viewModel.settings.quality },
                        set: { viewModel.selectQuality($0) })) {
                        ForEach(FurQuality.allCases) { q in
                            Text(q == .dense && !viewModel.isPremium ? "\(q.title) 🔒" : q.title).tag(q)
                        }
                    }
                    Toggle("Fur hangs when you tilt the phone", isOn: $viewModel.settings.tiltGravity)
                    Toggle("Cat breathes", isOn: $viewModel.settings.breathing)
                    Toggle("Hide controls while petting", isOn: $viewModel.settings.hideControlsWhilePetting)
                    Button("Comb the fur back", action: viewModel.combFurBack)
                } header: {
                    Text("Fur")
                } footer: {
                    Text("Light density saves battery on older iPhones.")
                }

                Section("About") {
                    Link("Terms of Use", destination: SettingsViewModel.termsURL)
                    Link("Privacy Policy", destination: SettingsViewModel.privacyURL)
                    if let mail = URL(string: "mailto:\(SettingsViewModel.supportEmail)") {
                        Link("Contact support", destination: mail)
                    }
                    LabeledContent("Version", value: viewModel.appVersion)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: viewModel.close)
                }
            }
            .manageSubscriptionsSheet(isPresented: $viewModel.showManageSubscriptions)
        }
    }
}
