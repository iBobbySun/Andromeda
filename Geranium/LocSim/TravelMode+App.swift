//
//  TravelMode+App.swift
//  Andromeda
//
//  App-side presentation and MapKit mapping for AndromedaCore.TravelMode.
//

import Foundation
import MapKit
import AndromedaCore

extension TravelMode {
    var localizedName: String {
        switch self {
        case .walking: return String(localized: "Walking")
        case .cycling: return String(localized: "Cycling")
        case .driving: return String(localized: "Driving")
        }
    }

    func formattedSpeed(multiplier: Double) -> String {
        let kmh = speed * multiplier * 3.6
        if self == .walking && abs(kmh - kmh.rounded()) > 0.05 {
            return String(format: "%.1f km/h", kmh)
        }
        return "\(Int(kmh.rounded())) km/h"
    }

    var icon: String {
        switch self {
        case .walking: return "figure.walk"
        case .cycling: return "bicycle"
        case .driving: return "car.fill"
        }
    }

    var transportType: MKDirectionsTransportType {
        switch self {
        case .walking: return .walking
        case .cycling: return .walking
        case .driving: return .automobile
        }
    }
}
