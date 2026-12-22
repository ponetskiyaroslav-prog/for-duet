import StoreKit
import SwiftUI

struct SettingsView: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    premium
                    sound
                    fur
                    about
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ink)
            .foregroundStyle(Theme.cream)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: viewModel.close) }
            }
            .manageSubscriptionsSheet(isPresented: $viewModel.isManagingSubscription)
            .alert("Fur & Purr Premium", isPresented: Binding(get: { viewModel.message != nil }, set: { if !$0 { viewModel.message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.message ?? "")
            }
        }
        .presentationBackground(Theme.ink)
        .fontDesign(.rounded)
    }

    private var premium: some View {
        Section {
            if viewModel.isPremium {
                Label("Premium is on", systemImage: "heart.fill")
                Button("Manage subscription") { viewModel.isManagingSubscription = true }
            } else {
                Button(action: viewModel.upgrade) { Label("Get Premium", systemImage: "heart.fill").font(.headline) }
                Button("Restore purchases") { Task { await viewModel.restore() } }
            }
        }
    }

    private var sound: some View {
        Section {
            LabeledSlider(title: "Purr volume", value: $viewModel.settings.purrVolume, range: 0...1)
            Toggle("Sound of the fur", isOn: $viewModel.settings.strokeSounds)
            Toggle("Purr you can feel", isOn: $viewModel.settings.haptics)
            Toggle("Play in silent mode", isOn: $viewModel.settings.playInSilentMode)
        } header: {
            Text("Sound and touch")
        } footer: {
            Text("Best with headphones. Your music keeps playing.")
        }
    }

    private var fur: some View {
        Section {
            LabeledSlider(title: "Fur length", value: $viewModel.settings.furLength, range: 0.6...1.5)
            Picker("Thickness", selection: $viewModel.quality) {
                ForEach(FurQuality.allCases) { quality in
                    Text(quality.isPremium && !viewModel.isPremium ? "\(quality.title) (Premium)" : quality.title).tag(quality)
                }
            }
            Toggle("Fur follows the tilt of the phone", isOn: $viewModel.settings.tiltGravity)
            Toggle("Breathing", isOn: $viewModel.settings.breathing)
            Toggle("Hide buttons while petting", isOn: $viewModel.settings.hideControlsWhilePetting)
        } header: {
            Text("Fur")
        } footer: {
            Text("Light fur saves battery on older iPhones.")
        }
    }

    private var about: some View {
        Section {
            NavigationLink("Privacy") { PrivacyView() }
            Link("Terms of Use", destination: AppLinks.terms)
            if let mail = AppLinks.supportEmail.flatMap({ URL(string: "mailto:\($0)") }) {
                Link("Contact support", destination: mail)
            }
            LabeledContent("Version", value: viewModel.version)
        } header: {
            Text("About")
        }
    }
}

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Slider(value: $value, in: range).accessibilityLabel(title)
        }
    }
}

struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Item("Your photos stay here", "A photo you pick is read on this iPhone to make a coat. It isn't uploaded, and the app keeps only the coat, not the photo.")
                Item("Nothing is collected", "The app has no accounts, no ads and no analytics. Your cats, their names and your bond are saved only on this iPhone.")
                Item("Subscriptions", "Payments go through Apple. The app only learns whether Premium is on.")
                Item("Deleting everything", "Delete a cat to remove its coat. Delete the app to remove all of it.")
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.ink)
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
    }

    private struct Item: View {
        let title: String
        let text: String

        init(_ title: String, _ text: String) {
            self.title = title
            self.text = text
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).foregroundStyle(Theme.cream)
                Text(text).secondaryText()
            }
        }
    }
}
