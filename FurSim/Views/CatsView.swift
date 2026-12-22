import SwiftUI

struct CatsView: View {
    @Bindable var viewModel: CatsViewModel

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(viewModel.cats) { cat in
                        CatRow(cat: cat, swatch: viewModel.swatch(of: cat), isSelected: viewModel.isSelected(cat),
                               isLocked: viewModel.isLocked(cat), select: { viewModel.select(cat) }, edit: { viewModel.edit(cat) })
                            .swipeActions {
                                if viewModel.canDelete {
                                    Button("Delete", systemImage: "trash", role: .destructive) { viewModel.catToDelete = cat }
                                        .tint(.red)
                                }
                            }
                            .contextMenu {
                                Button("Edit", systemImage: "pencil") { viewModel.edit(cat) }
                                if viewModel.canDelete {
                                    Button("Delete", systemImage: "trash", role: .destructive) { viewModel.catToDelete = cat }
                                }
                            }
                    }
                }
                .listRowBackground(Theme.surface)

                Section {
                    Button(action: viewModel.addCat) {
                        Label("Add a cat", systemImage: "plus").font(.headline).foregroundStyle(Theme.cream)
                    }
                    .disabled(viewModel.isFull)
                } footer: {
                    Text(viewModel.isFull ? "Twelve cats is a full house." : "The bond grows while you pet. Every cat has a favorite spot somewhere on its back.")
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ink)
            .navigationTitle("Your cats")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Say goodbye to \(viewModel.catToDelete?.name ?? "this cat")?",
                                isPresented: Binding(get: { viewModel.catToDelete != nil }, set: { if !$0 { viewModel.catToDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: viewModel.confirmDelete)
            } message: {
                Text("Its coat and your bond will be gone for good.")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.ink)
        .fontDesign(.rounded)
    }
}

private struct CatRow: View {
    let cat: CatProfile
    let swatch: CGImage?
    let isSelected: Bool
    let isLocked: Bool
    let select: () -> Void
    let edit: () -> Void

    private var together: String {
        let days = cat.daysTogether()
        let minutes = Int(cat.bondSeconds / 60)
        let petting = minutes < 60 ? "\(minutes) min of petting" : "\(minutes / 60) h \(minutes % 60) min of petting"
        return "\(days == 1 ? "1 day" : "\(days) days") together, \(petting)"
    }

    var body: some View {
        HStack(spacing: 14) {
            Button(action: select) {
                HStack(spacing: 14) {
                    CoatAvatar(image: swatch, size: 56)
                        .overlay { if isSelected { Circle().strokeBorder(Theme.coral, lineWidth: 3) } }
                        .overlay(alignment: .bottomTrailing) {
                            if isLocked {
                                Image(systemName: "lock.fill").font(.caption2).padding(5).background(Theme.ink, in: Circle())
                            }
                        }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(cat.name).font(.headline).foregroundStyle(Theme.cream).lineLimit(1)
                            if cat.favoriteSpotFound {
                                Image(systemName: "heart.fill").font(.caption2).foregroundStyle(Theme.coral)
                                    .accessibilityLabel("Favorite spot found")
                            }
                        }
                        Text("Bond \(cat.bondLevel): \(cat.bondTitle)").font(.subheadline).secondaryText()
                        Meter(value: cat.bondProgress).frame(maxWidth: 160)
                        Text(together).font(.caption).secondaryText()
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)

            Button(action: edit) {
                Image(systemName: "pencil").font(.headline).foregroundStyle(Theme.secondary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(cat.name)")
        }
        .padding(.vertical, 4)
    }
}
