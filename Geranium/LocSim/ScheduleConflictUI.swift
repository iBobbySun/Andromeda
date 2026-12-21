//
//  ScheduleConflictUI.swift
//  Andromeda
//
//  Localized conflict dialog helpers shared by the scheduled task list and editor.
//

import Foundation

// MARK: - Conflict text helpers

func conflictDialogMessage(for conflicts: [ScheduleConflict]) -> String {
    let lines = conflicts.map { "• \($0.summary)" }.joined(separator: "\n")
    return String(
        format: String(localized: "Only one scheduled task can run at a time. Overlaps with:\n%@"),
        lines
    )
}

func conflictDelayLabel(
    for task: ScheduledLocation,
    suggested: (hour: Int, minute: Int, oneOffDate: Date?)
) -> String {
    let timeText: String
    if task.repeatRule == .once, let date = suggested.oneOffDate {
        timeText = ScheduledLocation.dateTimeFormatter.string(from: date)
    } else {
        timeText = String(format: "%02d:%02d", suggested.hour, suggested.minute)
    }
    return String(format: String(localized: "Delay to %@ & Enable"), timeText)
}

func conflictSaveDelayLabel(
    for task: ScheduledLocation,
    suggested: (hour: Int, minute: Int, oneOffDate: Date?)
) -> String {
    let timeText: String
    if task.repeatRule == .once, let date = suggested.oneOffDate {
        timeText = ScheduledLocation.dateTimeFormatter.string(from: date)
    } else {
        timeText = String(format: "%02d:%02d", suggested.hour, suggested.minute)
    }
    return String(format: String(localized: "Delay to %@ & Save"), timeText)
}
