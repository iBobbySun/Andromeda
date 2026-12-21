//
//  SettingsView.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import SwiftUI
import AlertKit
import AndromedaCore

struct SettingsView: View {
    @State var DebugStuff: Bool = false
    @State var MinimCal: String = ""
    @State var LocSimTries: String = ""
    @State var chinaCorrectionMode: ChinaCorrectionMode = ChinaCorrectionMode.current
    @State var localisation: String = SettingsView.initialLanguageSelection()
    @EnvironmentObject private var appSettings: SettingsStore

    private static let supportedLanguageSelections: Set<String> = [
        "system", "zh-Hans", "zh-Hant", "Base", "en-GB", "es", "es-419", "fr",
        "it", "ja", "ko", "ru", "sk", "sv", "tr", "vi",
    ]

    private static func initialLanguageSelection() -> String {
        let defaults = UserDefaults.standard
        if let stored = defaults.string(forKey: "languageCode"), !stored.isEmpty {
            if stored == "system" || supportedLanguageSelections.contains(stored) {
                return stored
            }
        }
        if let firstLanguage = (defaults.array(forKey: "AppleLanguages") as? [String])?.first,
           !firstLanguage.isEmpty {
            if supportedLanguageSelections.contains(firstLanguage) {
                return firstLanguage
            }
            if firstLanguage.hasPrefix("zh-Hans") { return "zh-Hans" }
            if firstLanguage.hasPrefix("zh-Hant") { return "zh-Hant" }
            let prefix = String(firstLanguage.split(separator: "-").first ?? "")
            if supportedLanguageSelections.contains(prefix) {
                return prefix
            }
        }
        return "system"
    }

    // Custom language
    let languageMapping: [String: String] = [
                "system": String(localized: "System Default"),
                "zh-Hans": "简体中文 (Simplified Chinese)",
                "zh-Hant": "繁體中文 (Traditional Chinese)",
                "Base": "English",
                "en-GB": "English (GB)",
                "es": "Spanish",
                "es-419": "Spanish (Latin America)",
                "fr": "French",
                "it": "Italian",
                "ja": "Japanese",
                "ko": "Korean",
                "ru": "Russian",
                "sk": "Slovak",
                "sv": "Swedish",
                "tr": "Turkish",
                "vi": "Vietnamese",
    ]
    var sortedLocalisalist: [String] {
        let others = languageMapping.keys.filter { $0 != "system" && $0 != "zh-Hans" && $0 != "Base" }.sorted()
        return ["system", "zh-Hans", "Base"] + others
    }

    // Open Tab
    var defaultTabList: [Int: String] {
        [
            1: String(localized: "Home"),
            2: String(localized: "Daemons"),
            3: String(localized: "LocSim"),
            4: String(localized: "Cleaner"),
            5: String(localized: "Supervise"),
        ]
    }
    
    
    var body: some View {
        NavigationView {
            List {
                // MARK: - ByeTime Settings
                Section(header: Label("ByeTime", systemImage: "hourglass"), footer: Text("ByeTime allows you to completely disable Screen Time, iCloud or not.")) {
                    NavigationLink(destination: ByeTimeView(DebugStuff: $DebugStuff)) {
                        HStack {
                            Text("ByeTime Settings")
                        }
                    }
                }
                
                // MARK: - Language
                Section(header: Label("App Language", systemImage: "magnifyingglass"), footer: Text("Choose your preferred language. The app will exit to apply changes.")) {
                    Picker("Language", selection: $localisation) {
                        ForEach(sortedLocalisalist, id: \.self) { abbreviation in
                            Text(languageMapping[abbreviation] ?? abbreviation)
                                .tag(abbreviation)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: localisation) { newValue in
                        appSettings.languageCode = newValue
                        if newValue == "system" {
                            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
                        } else {
                            UserDefaults.standard.set([newValue], forKey: "AppleLanguages")
                        }
                        UIApplication.shared.confirmAlert(
                            title: String(localized: "Restart Required"),
                            body: String(localized: "The app needs to restart to apply language changes."),
                            onOK: {
                                exitGracefully()
                            },
                            noCancel: true
                        )
                    }
                }
                
                // MARK: - Debug
                Section(header: Label("Debug", systemImage: "chevron.left.forwardslash.chevron.right"), footer: Text("Show experimental debug values.")) {
                    Toggle(isOn: $DebugStuff) {
                        Text("Debug Info")
                    }
                    if DebugStuff {
                        Text("Language: \(localisation)")
                        Button("Reset Language") {
                            appSettings.languageCode = "Base"
                            UserDefaults.standard.set(["Base"], forKey: "AppleLanguages")
                            UIApplication.shared.confirmAlert(title: "Restart Required", body: "The app needs to restart.", onOK: {
                                exitGracefully()
                            }, noCancel: true)
                        }
                        Text("UUID: \(appSettings.usrUUID)")
                        Text("RootHelper: \(DaemonClient.shared.helperPath)")
                    }
                }
                
                // MARK: - Cleaner Settings
                Section(header: Label("Cleaner", systemImage: "trash"), footer: Text("Configure cleaning options.")) {
                    Toggle(isOn: $appSettings.keepCheckBoxesC) {
                        Text("Keep selection after cleaning")
                    }
                    Toggle(isOn: $appSettings.getSizes) {
                        Text("Calculate Cleaning Size")
                    }
                    .onChange(of: appSettings.getSizes) { newValue in
                        UIApplication.shared.confirmAlert(title: "Restart Required", body: "The app needs to restart.", onOK: {
                            exitGracefully()
                        }, noCancel: true)
                    }
                    Toggle(isOn: Binding<Bool>(
                        get: { !appSettings.tmpClean },
                        set: { appSettings.tmpClean = !$0 }
                    )) {
                        Text("Safe Clean (Enable for iOS 15)")
                    }
                    .onChange(of: appSettings.tmpClean) { newValue in
                        UIApplication.shared.confirmAlert(title: "Restart Required", body: "The app needs to restart.", onOK: {
                            exitGracefully()
                        }, noCancel: true)
                    }
                    
                    if DebugStuff {
                        HStack {
                            Text("Minimum Size:")
                            Spacer()
                            TextField("50.0 MB", text: $MinimCal)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .onChange(of: MinimCal) { newValue in
                                    MinimCal = newValue.replacingOccurrences(of: ",", with: ".")
                                }
                        }
                        .onAppear {
                            MinimCal = "\(appSettings.minimSizeC)"
                        }
                        .onChange(of: MinimCal) { newValue in
                            appSettings.minimSizeC = Double(MinimCal) ?? 50.0
                        }
                    }
                }
                
                // MARK: - LocSim Settings
                Section(
                    header: Label("LocSim", systemImage: "location.fill.viewfinder"),
                    footer: Text("Auto converts GCJ-02 to WGS-84 only inside Mainland China while keeping Hong Kong, Macau, Taiwan and overseas locations in pure WGS-84.")
                ) {
                    Picker("China GCJ-02 Correction", selection: $chinaCorrectionMode) {
                        ForEach(ChinaCorrectionMode.allCases) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: chinaCorrectionMode) { newMode in
                        ChinaCorrectionMode.current = newMode
                        AlertKitAPI.present(title: String(localized: "Saved!"), icon: .done, style: .iOS17AppleMusic, haptic: .success)
                    }

                    Toggle(isOn: $appSettings.locSimMultipleAttempts) {
                        Text("Try stopping LocSim multiple times")
                    }
                    if appSettings.locSimMultipleAttempts {
                        HStack {
                            Text("Attempts:")
                            Spacer()
                            TextField("3", text: $LocSimTries)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                        .onAppear {
                            LocSimTries = "\(appSettings.locSimAttemptNB)"
                        }
                        .onChange(of: LocSimTries) { newValue in
                            appSettings.locSimAttemptNB = Int(LocSimTries) ?? 1
                        }
                    }
                }
                
                // MARK: - Startup
                Section(header: Label("Startup", systemImage: "play"), footer: Text("Customize startup behavior.")) {
                    Picker("Default Tab", selection: $appSettings.defaultTab) {
                        ForEach(Array(defaultTabList.keys).sorted(), id: \.self) { key in
                            Text(defaultTabList[key] ?? "")
                                .tag(key)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: appSettings.defaultTab) { _ in
                        UIApplication.shared.confirmAlert(title: "Restart Required", body: "The app needs to restart.", onOK: {
                            exitGracefully()
                        }, noCancel: true)
                    }
                    Toggle(isOn: $appSettings.tsBypass) {
                        Text("Bypass TrollStore Pop Up")
                    }
                    .onChange(of: appSettings.tsBypass) { newValue in
                        AlertKitAPI.present(title: "Saved!", icon: .done, style: .iOS17AppleMusic, haptic: .success)
                    }
                }
                
                // MARK: - About
                Section(header: Label("About", systemImage: "info.circle")) {
                    HStack {
                        Text("App")
                        Spacer()
                        Text("Andromeda v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Developer")
                        Spacer()
                        Text("son3ra1n")
                            .foregroundColor(.indigo)
                    }
                    Button(action: {
                        if let url = URL(string: "https://github.com/son3ra1n/Andromeda") {
                            UIApplication.shared.open(url)
                        }
                    }) {
                        HStack {
                            Text("Source Code")
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                                .foregroundColor(.indigo)
                        }
                    }
                }
                
                // MARK: - Acknowledgments
                Section(header: Label("Acknowledgments", systemImage: "heart.fill"), footer: Text("Andromeda is inspired by and built upon the Geranium project by c22dev. Licensed under GPL-3.0.")) {
                    Button(action: {
                        UIApplication.shared.open(URL(string: "https://github.com/c22dev/Geranium")!)
                    }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Geranium by c22dev")
                                    .foregroundColor(.primary)
                                Text("Original project & core architecture")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                                .foregroundColor(.secondary)
                        }
                    }
                    Button(action: {
                        UIApplication.shared.open(URL(string: "https://github.com/BomberFish/Geranium")!)
                    }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("BomberFish")
                                    .foregroundColor(.primary)
                                Text("Daemon listing contributions")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}
