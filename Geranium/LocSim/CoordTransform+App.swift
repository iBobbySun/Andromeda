//
//  CoordTransform+App.swift
//  Andromeda
//
//  App-side presentation and persistence for AndromedaCore coordinate types.
//  Shared by the main app and the Bookmark Location share extension.
//

import CoreLocation
import Foundation
import AndromedaCore

extension CoordinateSystem {
    var localizedDisplayName: String {
        switch self {
        case .wgs84: return String(localized: "WGS-84 (GPS / Overseas / Standard GPX)")
        case .gcj02: return String(localized: "GCJ-02 (Amap / Tencent / Apple China)")
        case .bd09: return String(localized: "BD-09 (Baidu Maps)")
        }
    }
}

extension ChinaCorrectionMode {
    var localizedTitle: String {
        switch self {
        case .auto: return String(localized: "Auto (Mainland China Only)")
        case .off: return String(localized: "Off (Pure WGS-84)")
        case .always: return String(localized: "Always On (Force GCJ-02)")
        }
    }

    private static let suiteName = "group.live.cclerc.geraniumBookmarks"
    private static let storageKey = "chinaCorrectionMode"

    static var current: ChinaCorrectionMode {
        get {
            let defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
            if let raw = defaults.string(forKey: storageKey),
               let mode = ChinaCorrectionMode(rawValue: raw) {
                return mode
            }
            return .auto
        }
        set {
            let defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
            defaults.set(newValue.rawValue, forKey: storageKey)
        }
    }
}
