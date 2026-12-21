//
//  DaemonView.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import SwiftUI
import AlertKit

struct DaemonView: View {
    @State private var searchText = ""
    @State private var daemonFiles: [String] = []
    @State private var daemonLabels: [String: String] = [:]
    @State private var toDisable: [String] = []
    @State private var manageSheet: Bool = false
    @State private var isAlphabeticalOrder: Bool = false
    @State private var isEditing = false
    @State private var selectedItems: Set<String> = Set()
    @State private var initialcount: Int = 0
    @State private var cancelCount: Int = 0
    @AppStorage("isDaemonFirstRun") var isDaemonFirstRun: Bool = true
    
    var body: some View {
        AppNavigationContainer {
            DaemonMainView()
        }
    }
    @ViewBuilder
    private func DaemonMainView() -> some View {
        List {
            ForEach(daemonFiles.filter { searchText.isEmpty || $0.localizedCaseInsensitiveContains(searchText) }, id: \.self) { fileName in
                HStack {
                    if isEditing {
                            Image(systemName: selectedItems.contains(label(for: fileName)) ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(selectedItems.contains(label(for: fileName)) ? .accentColor : .gray)
                    }
                        Text(fileName)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundColor(toDisable.contains(label(for: fileName)) ? .red : .primary)
                    Spacer()
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if isEditing {
                        toggleSelection(for: label(for: fileName))
                        toDisable = Array(selectedItems)
                        miniimpactVibrate()
                    }
                }
                .swipeActions {
                    if let existingIndex = toDisable.firstIndex(of: label(for: fileName)) {
                        Button(role: .destructive) {
                            toDisable.remove(at: existingIndex)
                            if isAlphabeticalOrder {
                                daemonFiles.sort()
                            }
                        } label: {
                            Label("Enable", systemImage: "hand.thumbsup")
                        }
                        .tint(.green)
                    }
                    else {
                        Button(role: .destructive) {
                            toDisable.append(label(for: fileName))
                            if isAlphabeticalOrder {
                                daemonFiles.sort()
                            }
                        } label: {
                            Label("Disable", systemImage: "hand.thumbsdown")
                        }
                    }
                }
                .animation(.easeInOut, value: toDisable)
            }
        }
        .searchable(text: $searchText)
        .toolbar{
            ToolbarItem(placement: .navigationBarLeading) {
                Text("Daemons")
                    .font(.title2)
                    .bold()
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: {
                    if isEditing {
                        selectedItems.removeAll()
                        withAnimation {
                            isEditing = false
                        }
                    }
                    else {
                        selectedItems = Set(toDisable)
                        withAnimation {
                            isEditing.toggle()
                        }
                        AlertKitAPI.present(
                            title: "Selected",
                            icon: .done,
                            style: .iOS17AppleMusic,
                            haptic: .success
                        )
                    }
                }) {
                    if isEditing {
                        Text("Done")
                            .bold()
                    } else {
                        Image(systemName: "pencil")
                    }
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if !isEditing {
                    Toggle(isOn: $isAlphabeticalOrder) {
                        Label("Alphabetical", systemImage: "textformat")
                    }
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if !isEditing {
                    Button(action: {
                        do {
                            try PlistService.shared.prepareDisabledPlistForEditing()
                            manageSheet.toggle()
                        } catch {
                            sendLog("Failed to prepare disabled daemons plist: \(error.localizedDescription)")
                            UIApplication.shared.alert(body: error.localizedDescription)
                        }
                    }) {
                        Image(systemName: "list.bullet")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 24, height: 24)
                    }
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if !isEditing {
                    Button(action: {
                        if toDisable == [] {
                            AlertKitAPI.present(
                                title: "No Daemon Selected !",
                                icon: .error,
                                style: .iOS17AppleMusic,
                                haptic: .error
                            )
                        }
                        else {
                            initialcount = toDisable.count
                            cancelCount = 0
                            processNextDaemon()
                        }
                    }) {
                        Image(systemName: "checkmark")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 24, height: 24)
                    }
                }
            }
        }
        .onAppear {
            updateDaemonFiles()
        }
        .onChange(of: isAlphabeticalOrder) { newValue in
            if newValue {
                daemonFiles.sort()
            } else {
                updateDaemonFiles()
            }
        }
        .sheet(isPresented: $isDaemonFirstRun) {
            AppNavigationContainer {
                DaemonWelcomeView()
            }
        }
        .sheet(isPresented:$manageSheet) {
            CurrentlyDisabledDaemonView {
                AlertKitAPI.present(
                    title: "Saved !",
                    icon: .done,
                    style: .iOS17AppleMusic,
                    haptic: .success
                )
            }
        }
    }
    
    private func updateDaemonFiles() {
        let launchDaemonsURL = URL(fileURLWithPath: "/System/Library/LaunchDaemons/")
        do {
            let fileManager = FileManager.default
            let files = try fileManager.contentsOfDirectory(atPath: launchDaemonsURL.path)
            daemonFiles = files.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
            var loadedLabels: [String: String] = [:]
            var firstReadError: Error?
            for fileName in daemonFiles {
                do {
                    if let label = try PlistService.shared.readDaemonLabel(forFileNamed: fileName) {
                        loadedLabels[fileName] = label
                    }
                } catch {
                    if firstReadError == nil {
                        firstReadError = error
                    }
                }
            }
            daemonLabels = loadedLabels
            if let firstReadError {
                UIApplication.shared.alert(body: "Error reading plist: \(firstReadError)")
            }
        } catch {
            UIApplication.shared.alert(body: "error reading LaunchDaemons directory: \(error)")
        }
    }

    private func label(for fileName: String) -> String {
        return daemonLabels[fileName] ?? fileName
    }
    
    private func toggleSelection(for SfileName: String) {
        if selectedItems.contains(SfileName) {
            selectedItems.remove(SfileName)
        } else {
            selectedItems.insert(SfileName)
        }
    }
    
    private func processNextDaemon() {
        guard let nextDaemon = toDisable.first else {
            PlistService.shared.discardWorkingDisabledPlist()
            if cancelCount != initialcount {
                UIApplication.shared.alert(title: "Done.", body: "Successfully disabled selected daemons. Please manually reboot your device now.", withButton: false)
            }
            initialcount = 0
            cancelCount = 0
            return
        }

        UIApplication.shared.confirmAlert(title: "Are you sure you want to disable \(nextDaemon) ?", body: "You can still undo this action after by going to the manager icon.", onOK: {
            do {
                try PlistService.shared.setDaemonDisabled(nextDaemon, disabled: true)
                toDisable.removeFirst()
                processNextDaemon()
            } catch {
                sendLog("Failed to disable daemon \(nextDaemon): \(error.localizedDescription)")
                toDisable.removeAll()
                initialcount = 0
                cancelCount = 0
                PlistService.shared.discardWorkingDisabledPlist()
                UIApplication.shared.alert(title: "Error", body: "Failed to disable \(nextDaemon): \(error.localizedDescription)")
            }
        }, noCancel: false, onCancel: {
            cancelCount += 1
            toDisable.removeFirst()
            processNextDaemon()
        }, yes: true)
    }
}
