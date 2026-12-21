//
//  TravelMode.swift
//  AndromedaCore
//
//  Pure travel mode table. Localized names, icons and MKDirections mapping
//  live in the app target's TravelMode+App.swift extension.
//

import Foundation

public enum TravelMode: String, CaseIterable {
    case walking = "Walking"
    case cycling = "Cycling"
    case driving = "Driving"

    /// Base speed in meters per second.
    public var speed: Double {
        switch self {
        case .walking: return 5.0 / 3.6   // 5 km/h
        case .cycling: return 20.0 / 3.6  // 20 km/h
        case .driving: return 50.0 / 3.6  // 50 km/h
        }
    }
}
