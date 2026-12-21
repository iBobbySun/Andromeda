//
//  ByeTimeHelper.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import Foundation
import SwiftUI

let STPath = URL(fileURLWithPath: "/var/mobile/Library/Preferences/com.apple.ScreenTimeAgent.plist")
let STString = "/var/mobile/Library/Preferences/com.apple.ScreenTimeAgent.plist"

let STBckPath = "/var/mobile/Library/Preferences/com.apple.ScreenTimeAgent.gerackup"

func DisableScreenTime(screentimeagentd: Bool, usagetrackingd: Bool, homed: Bool, familycircled: Bool){
    // Backuping ScreenTime preferences if they exists.
    if !FileManager.default.fileExists(atPath: STBckPath) {
        let copyResult = DaemonClient.shared.copy(from: STPath, to: URL(fileURLWithPath: STBckPath))
        if !copyResult.succeeded {
            do {
                try FileManager.default.copyItem(at: STPath, to: URL(fileURLWithPath: STBckPath))
            }
            catch {
                sendLog("BYETIME_BACKUP_ERR: \(error.localizedDescription)")
            }
        }
    }

    // Removing Screen Time preferences
    let removeResult1 = DaemonClient.shared.removeItem(at: STPath)
    if !removeResult1.succeeded {
        do {
            try FileManager.default.removeItem(at: STPath)
        }
        catch {
            sendLog("BYETIME_REMOVE_ERR: \(error.localizedDescription)")
        }
    }

    // Kill daemons
    if screentimeagentd {
        killall("ScreenTimeAgent")
    }
    if homed {
        killall("homed")
    }
    if usagetrackingd {
        killall("UsageTrackingAgent")
    }
    if familycircled {
        killall("familycircled")
    }

    // Remove ScreenTime preferences if STA respawned it (STA= ScreenTimeAgent)
    if FileManager.default.fileExists(atPath: STString) {
        let removeResult2 = DaemonClient.shared.removeItem(at: STPath)
        if !removeResult2.succeeded {
            do {
                try FileManager.default.removeItem(at: STPath)
            }
            catch {
                sendLog("BYETIME_REMOVE_ERR: \(error.localizedDescription)")
            }
        }
    }

    // Then we disable the daemons from launchd in one disabled.plist update.
    var labels: [String] = []
    if screentimeagentd {
        labels.append("com.apple.ScreenTimeAgent")
    }
    if homed {
        labels.append("com.apple.homed")
    }
    if usagetrackingd {
        labels.append("com.apple.UsageTrackingAgent")
    }
    if familycircled {
        labels.append("com.apple.familycircled")
    }

    do {
        try PlistService.shared.setDaemonsDisabled(labels, disabled: true)
        successVibrate()
        UIApplication.shared.alert(title: "Done !", body: "Please manually reboot your device", withButton: false)
    } catch {
        sendLog("BYETIME_DISABLE_ERR: \(error.localizedDescription)")
        UIApplication.shared.alert(title: "Error", body: "Failed to update disabled daemons. Please try again.")
    }
}

func enableBack() {
    if !FileManager.default.fileExists(atPath: STBckPath) {
        UIApplication.shared.confirmAlert(title: "Backup file not found.", body: "Do you want to look for other backup files (Cowabunga or TrollBox) ?", onOK: {
            removeScreenTimePreferences()
            if FileManager.default.fileExists(atPath: "/var/mobile/Library/Preferences/live.cclerc.ScreenTimeAgent.plist") {
                restoreScreenTimePreferences(from: "/var/mobile/Library/Preferences/live.cclerc.ScreenTimeAgent.plist")
            }
            else if FileManager.default.fileExists(atPath: "/var/mobile/Library/Preferences/.BACKUP_com.apple.ScreenTimeAgent.plist") {
                restoreScreenTimePreferences(from: "/var/mobile/Library/Preferences/.BACKUP_com.apple.ScreenTimeAgent.plist")
            }
            else {
                UIApplication.shared.confirmAlert(title: "Backup file still not found.", body: "No backup file found. Are you sure you want to proceed ? Old preferences might not be restored.", onOK: {
                    doStuff()
                }, noCancel: false)
            }
        }, noCancel: false)
    }
    else {
        removeScreenTimePreferences()
        restoreScreenTimePreferences(from: STBckPath)
    }
}

private func removeScreenTimePreferences() {
    guard FileManager.default.fileExists(atPath: STString) else { return }
    let removeResult = DaemonClient.shared.removeItem(at: STPath)
    if !removeResult.succeeded {
        do {
            try FileManager.default.removeItem(atPath: STString)
        } catch {
            sendLog("BYETIME_REMOVE_ERR: \(error.localizedDescription)")
        }
    }
}

private func restoreScreenTimePreferences(from backupPath: String) {
    let copyResult = DaemonClient.shared.copy(from: URL(fileURLWithPath: backupPath), to: STPath)
    if copyResult.succeeded {
        doStuff()
        return
    }
    sendLog("ST_REENABLE_COPY_ERR: filecopy failed with code \(copyResult.exitCode)")
    do {
        try FileManager.default.copyItem(atPath: backupPath, toPath: STString)
        doStuff()
    } catch {
        sendLog("ST_REENABLE_COPY_ERR: \(error.localizedDescription)")
        // Always proceed so the four launchd daemons can still be re-enabled,
        // but tell the user that their preferences were not restored.
        doStuff(backupRestoreFailed: true)
    }
}

func doStuff(backupRestoreFailed: Bool = false) {
    let entriesToRemove = ["com.apple.familycircled", "com.apple.UsageTrackingAgent", "com.apple.ScreenTimeAgent", "com.apple.homed"]
    do {
        try PlistService.shared.removeDisabledDaemons(entriesToRemove)
        if backupRestoreFailed {
            UIApplication.shared.alert(
                title: String(localized: "Preferences not restored"),
                body: String(localized: "The disabled daemons were re-enabled, but Screen Time preferences could not be restored. Please manually reboot your device.")
            )
        } else {
            UIApplication.shared.alert(title: "Done !", body: "Please manually reboot your device", withButton: false)
        }
    } catch {
        sendLog("ST_REENABLE_ERR_PLIST: \(error.localizedDescription)")
        UIApplication.shared.alert(title: "Error", body: "Failed to update disabled daemons. Please try again.")
    }
}
