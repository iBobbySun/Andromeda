//
//  CurrentlyDisabledDaemonView.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import SwiftUI

struct CurrentlyDisabledDaemonView: View {
    @Environment(\.dismiss) var dismiss
    var onSaved: (() -> Void)? = nil
    @State private var data: [String: Bool] = [:]
    @State private var didLoadSuccessfully = false
    var body: some View {
        NavigationView {
            List {
                Section(header: Text("Disabled Daemons Manager"), footer: Text("This is a list of all the currently disabled daemons. Swipe to the right to enable back the daemon.")) {
                    ForEach(data.sorted(by: { $0.key < $1.key }).filter { $0.value == true }, id: \.key) { key, _ in
                        Text(key)
                            .swipeActions {
                                Button(role: .destructive) {
                                    removeDaemon(key: key)
                                } label: {
                                    Label("Disable", systemImage: "xmark")
                                }
                            }
                    }
                }
                Section(header: Text("Screwed up ?"), footer: Text("Delete currently disabled daemon list, and start-over. iOS will generate the file back from scratch next reboot.")) {
                    Button("Reset") {
                        do {
                            try PlistService.shared.resetDisabledDaemons()
                            data = [:]
                            didLoadSuccessfully = false
                            UIApplication.shared.alert(title:"Done !", body:"Please manually reboot your device", withButton: false)
                        } catch {
                            sendLog("Failed to reset disabled daemons: \(error.localizedDescription)")
                            UIApplication.shared.alert(title: "Error", body: error.localizedDescription)
                        }
                    }
                }
            }
            .interactiveDismissDisabled()
            .navigationBarTitle("Manage")
            .navigationBarItems(
                leading: Button("Cancel") {
                    PlistService.shared.discardWorkingDisabledPlist()
                    close()
                },
                trailing: Button("Save") {
                    if saveIt() {
                        close()
                        onSaved?()
                    }
                }
                .disabled(!didLoadSuccessfully)
            )
        }
        .onAppear {
            loadIt()
        }
    }
    private func loadIt() {
        do {
            data = try PlistService.shared.readWorkingDisabledDaemons()
            didLoadSuccessfully = true
        } catch {
            data = [:]
            didLoadSuccessfully = false
            sendLog("Failed to load disabled daemons: \(error.localizedDescription)")
            UIApplication.shared.alert(title: "Error", body: error.localizedDescription)
        }
    }
    @discardableResult
    private func saveIt() -> Bool {
        guard didLoadSuccessfully else { return false }
        do {
            try PlistService.shared.saveWorkingDisabledDaemons(data)
            return true
        } catch {
            sendLog("Failed to save disabled daemons: \(error.localizedDescription)")
            UIApplication.shared.alert(title: "Error", body: error.localizedDescription)
            return false
        }
    }
    
    private func removeDaemon(key: String) {
        data[key] = nil
    }
    
    func close() {
        dismiss()
    }
}

#Preview {
    CurrentlyDisabledDaemonView()
}
