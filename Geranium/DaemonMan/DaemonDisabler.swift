//
//  DaemonDisabler.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import Foundation

func daemonManagement(key: String, value: Bool, plistPath: String) {
    // copy plist
    var error = DaemonClient.shared.copy(from: URL(fileURLWithPath: plistPath), to: URL(fileURLWithPath: "/var/mobile/Documents/disabled.plist"))
    print(error)
    error = DaemonClient.shared.setPermission(url: URL(fileURLWithPath: "/var/mobile/Documents/disabled.plist"))
    guard let plistData = FileManager.default.contents(atPath: "/var/mobile/Documents/disabled.plist"),
          var plistDictionary = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? NSMutableDictionary
    else {
        print("Error")
        return
    }
    plistDictionary[key] = value
    print("new data being transmitted")
    if let newData = try? PropertyListSerialization.data(fromPropertyList: plistDictionary, format: .xml, options: 0) {
        do {
            try newData.write(to: URL(fileURLWithPath: "/var/mobile/Documents/disabled.plist"))
        } catch {
            print("Error \(error)")
        }
    } else {
        print("Error data convert")
    }
    // we need to do shit with roothelper
    print("roothelper")
    let removeResult = DaemonClient.shared.removeItem(at: URL(fileURLWithPath: plistPath))
    print(removeResult)
    print("roothelper2")
    let moveResult = DaemonClient.shared.move(from: URL(fileURLWithPath :"/var/mobile/Documents/disabled.plist"), to: URL(fileURLWithPath: plistPath))
    if !moveResult.succeeded {
        sendLog("error while deleting daemon. roothelper returned \(moveResult.exitCode)")
    }
    DaemonClient.shared.setDaemonPermission(url: URL(fileURLWithPath: plistPath))
    DaemonClient.shared.removeItem(at: URL(fileURLWithPath: "/var/mobile/Documents/disabled.plist"))
    print(moveResult)
}
