//
//  ScheduledAction.swift
//  AndromedaCore
//

import Foundation

public enum ScheduledAction: String, Codable, CaseIterable, Identifiable {
    case setLocation
    case simulateRoute
    case stopSimulation

    public var id: String { rawValue }
}
