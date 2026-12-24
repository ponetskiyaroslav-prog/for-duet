import SwiftUI

/// Pick how long, put the phone next to you, and the screen goes dark while the cat purrs.
struct NapView: View {
    @Bindable var viewModel: NapViewModel

    var body: some View {
        ZStack {
            Color.black.opacity(viewModel.isSleeping ? 0.93 : 0.62).ignoresSafeArea()
                .animation(.easeInOut(duration: 2), value: viewModel.isSleeping)
            if viewModel.isSleeping { sleeping } else { choosing }
        }
        .accessibilityAddTraits(.isModal)
        .onAppear { if LaunchOptions.string("screen") == "sleep" { viewModel.start(minutes: 20) } }
    }

    private var choosing: some View {
        VStack(spacing: 22) {
            Image(systemName: "moon.fill").font(.system(size: 44)).foregroundStyle(Theme.cream).accessibilityHidden(true)
            VStack(spacing: 8) {
                Text("Nap with \(viewModel.catName)").font(.title.weight(.bold)).foregroundStyle(Theme.cream)
                    .accessibilityAddTraits(.isHeader)
                Text("Put your phone next to you. The screen goes dark, and the purring fades away at the end.")
                    .multilineTextAlignment(.center)
                    .secondaryText()
            }
            HStack(spacing: 12) {
                ForEach(NapViewModel.lengths, id: \.self) { minutes in
                    Button { viewModel.start(minutes: minutes) } label: {
                        VStack(spacing: 0) {
                            Text("\(minutes)").font(.title.weight(.bold))
                            Text("min").font(.caption).secondaryText()
                        }
                        .foregroundStyle(Theme.cream)
                        .frame(maxWidth: .infinity, minHeight: 84)
                        .background(.ultraThinMaterial, in: Theme.card(22))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(minutes) minutes")
                }
            }
            Button("Not now", action: viewModel.wake).buttonStyle(QuietButtonStyle())
        }
        .padding(28)
    }

    private var sleeping: some View {
        VStack(spacing: 10) {
            Text("\(viewModel.catName) is asleep").font(.headline)
            Text(viewModel.clock).font(.system(size: 44, weight: .light, design: .rounded)).monospacedDigit()
            Text("Tap to wake up").font(.footnote)
        }
        .foregroundStyle(Theme.cream.opacity(0.4))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: viewModel.wake)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
