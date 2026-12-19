//
//  CatsView.swift
//  FurSim
//

import SwiftUI

struct CatsView: View {
    @State private var viewModel: CatsViewModel

    init(viewModel: CatsViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(viewModel.cats) { cat in
                        Button {
                            viewModel.select(cat)
                        } label: {
                            CatRow(cat: cat,
                                   image: viewModel.coatImage(for: cat),
                                   isSelected: cat.id == viewModel.selectedID)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Rename", systemImage: "pencil") { viewModel.startRename(cat) }
                            if viewModel.canDelete {
                                Button("Delete", systemImage: "trash", role: .destructive) { viewModel.delete(cat) }
                            }
                        }
                        .swipeActions {
                            if viewModel.canDelete {
                                Button("Delete", systemImage: "trash", role: .destructive) { viewModel.delete(cat) }
                            }
                            Button("Rename", systemImage: "pencil") { viewModel.startRename(cat) }
                                .tint(.orange)
                        }
                    }
                } footer: {
                    Text("Bond grows while you pet. Long press a cat to rename it.")
                }

                Section {
                    Button(action: viewModel.addCat) {
                        Label("Add your cat", systemImage: "plus.circle.fill")
                            .font(.headline)
                    }
                }
            }
            .navigationTitle("Your cats")
            .navigationBarTitleDisplayMode(.inline)
            .alert("Rename", isPresented: Binding(
                get: { viewModel.renamingCat != nil },
                set: { if !$0 { viewModel.renamingCat = nil } })) {
                TextField("Name", text: $viewModel.renameText)
                Button("Save", action: viewModel.commitRename)
                Button("Cancel", role: .cancel) { viewModel.renamingCat = nil }
            }
        }
    }
}

private struct CatRow: View {
    let cat: CatProfile
    let image: CGImage?
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 14) {
            CatAvatar(coat: cat.coat, image: image, size: 52)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(cat.name)
                        .font(.headline)
                    if case .photo = cat.coat {
                        Image(systemName: "camera.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                BondMeter(level: cat.bondLevel, progress: cat.bondProgress)
            }
            Spacer()
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.pink)
                    .font(.title3)
            } else if cat.coat.needsPremium {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }
}
