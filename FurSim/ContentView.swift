//
//  ContentView.swift
//  FurSim
//

import SwiftUI

struct ContentView: View {
    @StateObject private var settings = FurSettings()
    @State private var showSettings = false

    var body: some View {
        ZStack {
            FurMetalView(settings: settings)
                .ignoresSafeArea()

            VStack {
                HStack(spacing: 12) {
                    PurrBadge(level: settings.purrLevel, enabled: settings.purrEnabled)
                    Spacer()
                    RoundIconButton(systemName: "arrow.counterclockwise") {
                        settings.reset()
                    }
                    RoundIconButton(systemName: "slider.horizontal.3") {
                        showSettings = true
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)

                Spacer()

                ToolPanel(settings: settings)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .sheet(isPresented: $showSettings) {
            SettingsSheet(settings: settings)
                .presentationDetents([.medium, .large])
        }
    }
}

private struct ToolPanel: View {
    @ObservedObject var settings: FurSettings

    var body: some View {
        VStack(spacing: 12) {
            Picker("Инструмент", selection: $settings.tool) {
                ForEach(FurTool.allCases) { tool in
                    Text(tool.title).tag(tool)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 10) {
                Image(systemName: settings.tool == .hand ? "hand.raised" : "line.3.horizontal")
                    .frame(width: 22)
                Slider(value: $settings.strength, in: 0...1)
                Text(settings.tool == .hand ? "Нажим" : "Глубина")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(width: 62, alignment: .trailing)
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

private struct RoundIconButton: View {
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

private struct PurrBadge: View {
    let level: Double
    let enabled: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "heart.fill")
                .foregroundStyle(.pink)
                .scaleEffect(1 + 0.25 * level)
            Text(level > 0.05 ? "Мурчит" : "Гладь по шерсти")
                .font(.footnote.weight(.medium))
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(.ultraThinMaterial, in: Capsule())
        .opacity(enabled ? 1 : 0)
        .animation(.easeOut(duration: 0.2), value: level)
    }
}

private struct SettingsSheet: View {
    @ObservedObject var settings: FurSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Окрас") {
                    Picker("Окрас", selection: $settings.coat) {
                        ForEach(CoatKind.allCases) { coat in
                            Text(coat.title).tag(coat)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Шерсть") {
                    VStack(alignment: .leading) {
                        Text("Длина")
                        Slider(value: $settings.length, in: 0.6...1.6)
                    }
                    Picker("Густота", selection: $settings.quality) {
                        ForEach(FurQuality.allCases) { q in
                            Text(q.title).tag(q)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Toggle("Мурчание (звук и вибрация)", isOn: $settings.purrEnabled)
                    Toggle("Шерсть провисает при наклоне", isOn: $settings.tiltGravity)
                    Toggle("Кот дышит", isOn: $settings.breathing)
                } footer: {
                    Text("Звук мурчания тихий и не играет в беззвучном режиме, вибрация работает всегда. Кнопка ↺ причёсывает шерсть обратно.")
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }
}
