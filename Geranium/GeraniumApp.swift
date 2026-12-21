//
//  AndromedaApp.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import SwiftUI
@main
struct GeraniumApp: App {
    @ObservedObject private var appSettings = SettingsStore.shared
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appSettings)
                .onAppear {
                    if checkSandbox(), !appSettings.tsBypass, !appSettings.isFirstRun {
                        UIApplication.shared.alert(title:"Andromeda wasn't installed with TrollStore", body:"Unable to create test file. The app cannot work without the correct entitlements. Please use TrollStore to install it.", withButton:true)
                    }
                    _ = DaemonClient.shared.loadMCM()
                    ScheduledLocationManager.shared.refreshDiagnostics()
                }
                .sheet(isPresented: $appSettings.isFirstRun) {
                    AppNavigationContainer {
                        WelcomeView(loggingAllowed: $appSettings.loggingAllowed, updBypass: $appSettings.updBypass)
                    }
                    .environmentObject(appSettings)
                }
        }
    }
}
