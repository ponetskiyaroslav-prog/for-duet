//
//  OnboardingView.swift
//  FurSim
//
//  Shown over the live fur on first launch, so the user sees the cat from the first second.
//

import SwiftUI

struct OnboardingView: View {
    @Bindable var viewModel: OnboardingViewModel
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 18) {
                if viewModel.isLastPage {
                    namePage
                } else {
                    let page = viewModel.pages[viewModel.pageIndex]
                    Image(systemName: page.symbol)
                        .font(.system(size: 40))
                        .foregroundStyle(.pink)
                        .id(page.id)
                    Text(page.title)
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .multilineTextAlignment(.center)
                    Text(page.text)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    PageDots(count: viewModel.pages.count + 1, index: viewModel.pageIndex)

                    Button {
                        withAnimation(.easeInOut) { viewModel.next() }
                    } label: {
                        Text("Continue")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.pink)
                }
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .background(
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        )
    }

    private var namePage: some View {
        VStack(spacing: 16) {
            Image(systemName: "pawprint.fill")
                .font(.system(size: 40))
                .foregroundStyle(.pink)
            Text("What's your cat's name?")
                .font(.system(.title2, design: .rounded, weight: .bold))
            TextField("Name", text: $viewModel.catName)
                .textInputAutocapitalization(.words)
                .multilineTextAlignment(.center)
                .font(.title3)
                .focused($nameFocused)
                .padding(14)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                .submitLabel(.done)
                .onSubmit(viewModel.finish)
            Text("You can add a photo of your cat's real fur next.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button(action: viewModel.finish) {
                Text("Start petting")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
            }
            .buttonStyle(.borderedProminent)
            .tint(.pink)
        }
    }
}

private struct PageDots: View {
    let count: Int
    let index: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == index ? Color.pink : Color.white.opacity(0.25))
                    .frame(width: i == index ? 18 : 6, height: 6)
            }
        }
        .animation(.easeInOut, value: index)
    }
}
