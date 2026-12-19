//
//  NewCatView.swift
//  FurSim
//

import PhotosUI
import SwiftUI

struct NewCatView: View {
    @State private var viewModel: NewCatViewModel
    @State private var photoItem: PhotosPickerItem?
    @FocusState private var nameFocused: Bool

    init(viewModel: NewCatViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    private let columns = [GridItem(.adaptive(minimum: 92), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Name")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("Your cat's name", text: $viewModel.name)
                            .textInputAutocapitalization(.words)
                            .focused($nameFocused)
                            .padding(14)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    }

                    PhotoCoatCard(viewModel: viewModel, photoItem: $photoItem)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Or pick a coat")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(CoatPreset.allCases) { preset in
                                PresetTile(preset: preset,
                                           isSelected: viewModel.choice == .preset(preset),
                                           isLocked: !preset.isFree && !viewModel.isPremium) {
                                    viewModel.choose(preset: preset)
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: viewModel.save) {
                    Text(viewModel.saveTitle)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                }
                .buttonStyle(.borderedProminent)
                .tint(.pink)
                .disabled(!viewModel.canSave)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .background(.bar)
            }
            .navigationTitle("Add your cat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: viewModel.cancel)
                }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        viewModel.scan(image)
                    }
                }
            }
            .onDisappear(perform: viewModel.sheetDidDisappear)
            .onAppear {
                // `-scanDemo YES` launch argument: scan the bundled sample photo (CI screenshots).
                if UserDefaults.standard.bool(forKey: "scanDemo"), let photo = UIImage(named: "DemoCatPhoto") {
                    viewModel.name = "Luna"
                    viewModel.scan(photo)
                }
            }
        }
    }
}

private struct PhotoCoatCard: View {
    let viewModel: NewCatViewModel
    @Binding var photoItem: PhotosPickerItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Your cat's real fur", systemImage: "camera.fill")
                    .font(.headline)
                Spacer()
                if !viewModel.isPremium {
                    Text("PREMIUM")
                        .font(.caption2.weight(.heavy))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.pink.opacity(0.25), in: Capsule())
                }
            }
            Text("Choose a clear photo where your cat's back or side fills most of the frame. We find your cat and grow its coat.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            switch viewModel.scanState {
            case .idle:
                EmptyView()
            case .scanning:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Finding your cat…")
                        .foregroundStyle(.secondary)
                }
            case .ready:
                HStack(spacing: 12) {
                    if let cutout = viewModel.cutout {
                        Image(decorative: cutout, scale: 1)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 96)
                    }
                    if let texture = viewModel.coatTexture {
                        Image(decorative: texture, scale: 1)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 48, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Coat ready", systemImage: "checkmark.seal.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.green)
                        Text("It's on the fur behind this sheet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if let note = viewModel.scanNote {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
            }

            let pickerTitle = viewModel.scanState == .idle ? "Choose a photo" : "Choose another photo"
            PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                Label(pickerTitle, systemImage: "photo.on.rectangle")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }
            .buttonStyle(.bordered)
            .tint(.pink)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(viewModel.choice == .photo ? Color.pink : .clear, lineWidth: 1.5))
        )
    }
}

private struct PresetTile: View {
    let preset: CoatPreset
    let isSelected: Bool
    let isLocked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                CoatSwatch(preset: preset)
                    .frame(height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topTrailing) {
                        if isLocked {
                            Image(systemName: "lock.fill")
                                .font(.caption2)
                                .padding(5)
                                .background(.ultraThinMaterial, in: Circle())
                                .padding(4)
                        }
                    }
                Text(preset.title)
                    .font(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 16)
                .strokeBorder(isSelected ? Color.pink : Color.white.opacity(0.1), lineWidth: isSelected ? 2 : 1))
        }
        .buttonStyle(.plain)
    }
}
