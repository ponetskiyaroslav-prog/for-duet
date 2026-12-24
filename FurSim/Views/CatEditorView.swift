import PhotosUI
import SwiftUI

/// A panel under the live fur: whatever is picked here is on the cat at once.
struct CatEditorView: View {
    @Bindable var viewModel: CatEditorViewModel
    @State private var photo: PhotosPickerItem?
    @FocusState private var isNaming: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: 18) {
                HStack {
                    Text(viewModel.title).font(.title3.weight(.bold)).foregroundStyle(Theme.cream).lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Cancel", action: viewModel.cancel).buttonStyle(QuietButtonStyle())
                }

                PhotoCard(viewModel: viewModel, photo: $photo)

                CoatStrip(viewModel: viewModel)

                NameField(name: $viewModel.name, prompt: "Your cat's name").focused($isNaming)

                Button(viewModel.saveTitle, action: viewModel.save)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!viewModel.canSave)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .background(Theme.ink.opacity(0.96), in: Theme.panel)
            .background(alignment: .bottom) { Theme.ink.frame(height: 60).offset(y: 50).ignoresSafeArea() }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            viewModel.usePhoto { try await item.loadTransferable(type: Data.self) }
            photo = nil          // so the same photo can be picked again
        }
        .sheet(isPresented: $viewModel.isAdjustingPhoto) {
            if let scan = viewModel.scan, let area = viewModel.area {
                PhotoAreaView(scan: scan, area: area) { viewModel.adjust(to: $0) }
            }
        }
        .onAppear(perform: openForCI)
    }

    /// `-screen photo` and `-screen adjust` use the picture CI put at `-photoPath`.
    private func openForCI() {
        let screen = LaunchOptions.string("screen")
        guard screen == "photo" || screen == "adjust", let path = LaunchOptions.string("photoPath") else { return }
        viewModel.name = "Luna"
        viewModel.usePhoto { try Data(contentsOf: URL(fileURLWithPath: path)) }
        if screen == "adjust" {
            Task {
                while viewModel.photoState == .working { try? await Task.sleep(for: .seconds(0.3)) }
                viewModel.isAdjustingPhoto = true
            }
        }
    }
}

private struct PhotoCard: View {
    let viewModel: CatEditorViewModel
    @Binding var photo: PhotosPickerItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                preview
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(Theme.cream)
                    Text(text).font(.footnote).secondaryText().fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                PhotosPicker(selection: $photo, matching: .images) {
                    Label(viewModel.photoState == .none ? "Choose a photo" : "Another photo", systemImage: "photo")
                        .modifier(SmallButton())
                }
                if viewModel.scan != nil, viewModel.photoState == .ready {
                    Button { viewModel.isAdjustingPhoto = true } label: {
                        Label("Adjust", systemImage: "crop.rotate").modifier(SmallButton())
                    }
                }
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Theme.surface, in: Theme.card(22))
        .overlay { Theme.card(22).strokeBorder(viewModel.choice == .photo ? Theme.coral : .clear, lineWidth: 2) }
        .contentShape(Theme.card(22))
        .onTapGesture(perform: viewModel.choosePhotoCoat)
    }

    @ViewBuilder private var preview: some View {
        ZStack {
            if let coat = viewModel.photoCoat {
                Image(decorative: coat, scale: 1).resizable().scaledToFill()
            } else {
                Theme.raised
                Image(systemName: "camera.fill").font(.title2).foregroundStyle(Theme.coral)
            }
            if viewModel.photoState == .working {
                Color.black.opacity(0.4)
                ProgressView().tint(Theme.cream)
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(Theme.card(16))
        .accessibilityHidden(true)
    }

    private var title: String {
        switch viewModel.photoState {
        case .none: return "Your own cat's fur"
        case .working: return "Finding your cat"
        case .ready: return "Your cat's fur is on"
        case .failed: return "That didn't work"
        }
    }

    private var text: String {
        switch viewModel.photoState {
        case .none: return "Pick a photo where its back or side fills the frame. It stays on your iPhone."
        case .working: return "This takes a few seconds."
        case .ready: return viewModel.photoNote ?? "Look up, and stroke it."
        case .failed(let message): return message
        }
    }

    private struct SmallButton: ViewModifier {
        func body(content: Content) -> some View {
            content
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.cream)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Theme.raised, in: Theme.card(14))
                .contentShape(Rectangle())
        }
    }
}

private struct CoatStrip: View {
    let viewModel: CatEditorViewModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(CoatPreset.allCases) { preset in
                    let isSelected = viewModel.choice == .preset(preset)
                    Button { viewModel.choose(preset) } label: {
                        VStack(spacing: 6) {
                            CoatAvatar(image: viewModel.swatch(of: preset), size: 58)
                                .overlay { if isSelected { Circle().strokeBorder(Theme.coral, lineWidth: 3) } }
                                .overlay(alignment: .bottomTrailing) {
                                    if preset.isPremium && !viewModel.isPremium {
                                        Image(systemName: "lock.fill").font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(Theme.cream).padding(5).background(Theme.ink, in: Circle())
                                    }
                                }
                            Text(preset.title).font(.caption2.weight(.medium)).secondaryText().lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(preset.title)
                    .accessibilityValue(preset.isPremium && !viewModel.isPremium ? "Premium" : "")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.horizontal, -20)
        .sensoryFeedback(.selection, trigger: viewModel.choice)
    }
}
