//
//  SpeedModel.swift
//  AndromedaCore
//

import Foundation

public enum SpeedModel {
    /// Multiplier clamp shared by scheduled routes and route playback.
    public static func clampedMultiplier(_ multiplier: Double) -> Double {
        min(max(multiplier, 0.1), 10.0)
    }

    /// Effective speed in meters per second for a travel mode and multiplier.
    public static func effectiveSpeed(mode: TravelMode, speedMultiplier: Double) -> Double {
        max(mode.speed * speedMultiplier, 0.1)
    }
}
