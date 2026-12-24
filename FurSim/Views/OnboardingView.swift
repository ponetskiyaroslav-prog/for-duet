import SwiftUI

/// The first minute, over the live cat: the user learns by petting it.
struct OnboardingView: View {
    @Bindable var viewModel: OnboardingViewModel
    @FocusState private var isNaming: Bool

    var body: some View {
        VStack {
            Spacer()
            Group {
                switch viewModel.step {
                case .pet: petCard
                case .name: nameCard
                case .photo: photoCard
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial, in: Theme.card(30))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.35), value: viewModel.step)
        .onChange(of: viewModel.isLessonDone) { _, done in if done { viewModel.next() } }
        .sensoryFeedback(.success, trigger: viewModel.step)
    }

    private var petCard: some View {
        VStack(spacing: 14) {
            Title("Meet \(viewModel.catName)")
            Text("Stroke slowly down the back, the way the fur grows, until you hear a purr.")
                .multilineTextAlignment(.center)
                .secondaryText()
            HStack(spacing: 10) {
                Image(systemName: "heart.fill").foregroundStyle(Theme.coral)
                Meter(value: viewModel.purr / 0.5).frame(height: 8)
            }
            .animation(.easeOut(duration: 0.3), value: viewModel.purr)
            .padding(.vertical, 6)
            Button("Skip", action: viewModel.next).buttonStyle(QuietButtonStyle())
        }
    }

    private var nameCard: some View {
        VStack(spacing: 14) {
            Title("\(viewModel.catName) likes you")
            Text("What would you like to call this cat?").secondaryText()
            NameField(name: $viewModel.name, prompt: "Name")
                .focused($isNaming)
                .onSubmit(viewModel.next)
            Button("Continue", action: viewModel.next).buttonStyle(PrimaryButtonStyle())
        }
    }

    private var photoCard: some View {
        VStack(spacing: 14) {
            Title("Do you have a cat?")
            Text("Pick a photo and \(viewModel.catName) will grow your cat's real fur, stripes, spots and all. The photo stays on your iPhone.")
                .multilineTextAlignment(.center)
                .secondaryText()
            Button("Use a photo of my cat", action: viewModel.usePhoto).buttonStyle(PrimaryButtonStyle())
            Button("Not now", action: viewModel.finish).buttonStyle(QuietButtonStyle())
        }
    }

    private struct Title: View {
        let text: String
        init(_ text: String) { self.text = text }
        var body: some View {
            Text(text).font(.title2.weight(.bold)).foregroundStyle(Theme.cream)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Where the user types a cat's name.
struct NameField: View {
    @Binding var name: String
    let prompt: String

    var body: some View {
        TextField(prompt, text: $name)
            .font(.title3.weight(.semibold))
            .foregroundStyle(Theme.cream)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .background(Theme.raised, in: Theme.card(16))
            .onChange(of: name) { _, new in
                if new.count > CatProfile.maxNameLength { name = String(new.prefix(CatProfile.maxNameLength)) }
            }
    }
}
