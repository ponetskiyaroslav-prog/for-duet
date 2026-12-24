import SwiftUI

/// The fur is always on screen; everything else lies on top of it.
struct RootView: View {
    let app: AppModel
    @Environment(\.scenePhase) private var scenePhase

    private var isOnboarding: Bool { !app.settings.hasCompletedOnboarding }
    private var showsControls: Bool {
        !isOnboarding && app.router.paywall == nil && app.router.editor == nil && !app.router.isNapping
    }

    var body: some View {
        @Bindable var router = app.router
        ZStack {
            PettingScreen(viewModel: app.petting, showsControls: showsControls)

            if isOnboarding {
                Keep(app.makeOnboarding()) { OnboardingView(viewModel: $0) }.transition(.opacity)
            }
            if let target = router.editor {
                Keep(app.makeEditor(target)) { CatEditorView(viewModel: $0) }.transition(.move(edge: .bottom))
                    .accessibilityHidden(router.paywall != nil)
            }
            if router.isNapping {
                Keep(app.makeNap()) { NapView(viewModel: $0) }.transition(.opacity)
            }
            if let reason = router.paywall {
                Keep(app.makePaywall(reason)) { PaywallView(viewModel: $0) }.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.1), value: router.editor)
        .animation(.spring(duration: 0.45, bounce: 0.1), value: router.paywall)
        .animation(.easeInOut(duration: 0.4), value: router.isNapping)
        .animation(.easeInOut(duration: 0.35), value: isOnboarding)
        .sheet(item: $router.sheet) { sheet in
            switch sheet {
            case .cats: Keep(app.makeCats()) { CatsView(viewModel: $0) }
            case .settings: Keep(app.makeSettings()) { SettingsView(viewModel: $0) }
            }
        }
        .onChange(of: router.paywall) { old, new in
            // A coat shown behind the paywall goes away with it, unless the editor is still trying it on.
            if old != nil, new == nil, router.editor == nil { app.library.tryOn = nil }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: app.didBecomeActive()
            case .background: app.willResignActive()
            default: break
            }
        }
        .onAppear(perform: openScreenForCI)
        .fontDesign(.rounded)
        .tint(Theme.coral)
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }

    /// `-screen paywall|brushPaywall|cats|editor|photo|adjust|settings|nap|sleep` opens a screen at launch.
    private func openScreenForCI() {
        let router = app.router
        switch LaunchOptions.string("screen") {
        case "paywall": router.presentPaywall(.welcome)
        case "brushPaywall": router.presentPaywall(.brush)
        case "photoPaywall": router.presentPaywall(.photoCoat)
        case "cats": router.sheet = .cats
        case "settings": router.sheet = .settings
        case "editor", "photo", "adjust": router.openEditor(.newCat)
        case "nap", "sleep": router.isNapping = true
        default: break
        }
    }
}
