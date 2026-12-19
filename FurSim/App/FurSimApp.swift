//
//  FurSimApp.swift
//  FurSim
//

import SwiftUI

@main
struct FurSimApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView(app: app)
        }
    }
}
