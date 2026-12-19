//
//  RootView.swift
//  FurSim
//

import SwiftUI

struct RootView: View {
    let app: AppModel
    @Environment(\.scenePhase) private var scenePhase

    private var petting: PettingViewModel { app.petting }

    var body: some View {
        @Bindable var router = app.router
        ZStack {
            PettingScreen(viewModel: petting)

            if let onboarding = app.onboarding, !app.settings.hasCompletedOnboarding {
                OnboardingView(viewModel: onboarding)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: app.settings.hasCompletedOnboarding)
        .sheet(item: $router.sheet) { sheet in
            sheetContent(sheet)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { petting.appDidEnterBackground() }
        }
        .onAppear(perform: applyLaunchSheet)
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }

    @ViewBuilder
    private func sheetContent(_ sheet: AppSheet) -> some View {
        switch sheet {
        case .cats:
            CatsView(viewModel: app.makeCatsViewModel())
                .presentationDetents([.medium, .large])
        case .newCat:
            NewCatView(viewModel: app.makeNewCatViewModel())
                .presentationDetents([.large])
                .interactiveDismissDisabled()
        case .settings:
            SettingsView(viewModel: app.makeSettingsViewModel())
        case .paywall(let reason):
            PaywallView(viewModel: app.makePaywallViewModel(reason: reason))
        }
    }

    /// `-sheet paywall|cats|newCat|settings` and `-demoPhotoCoat YES` launch arguments (CI screenshots).
    private func applyLaunchSheet() {
        if UserDefaults.standard.bool(forKey: "demoPhotoCoat"), let photo = UIImage(named: "DemoCatPhoto") {
            Task {
                if let result = try? await CoatExtractor.scan(photo) {
                    app.library.previewCoat = (source: .photo(fileName: "demo"), image: Optional(result.coatTexture))
                }
            }
        }
        switch UserDefaults.standard.string(forKey: "sheet") {
        case "paywall": app.router.presentPaywall(.onboarding)
        case "cats": app.router.show(.cats)
        case "newCat": app.router.show(.newCat)
        case "settings": app.router.show(.settings)
        default: break
        }
    }
}
