//
//  ScheduleRepeatRule.swift
//  AndromedaCore
//

import Foundation

public enum ScheduleRepeatRule: String, Codable, CaseIterable, Identifiable {
    case once
    case daily
    case weekly

    public var id: String { rawValue }
}
