//
//  Models.swift
//  TimesUp
//
//  Created by Drew Edgar on 05/11/2025.
//

import Foundation
import SwiftData

// Represents the status after (re)scheduling
enum TaskScheduleStatus: String, Codable, CaseIterable {
    case planned        // not yet scheduled for the day
    case scheduled      // scheduled with start & duration
    case skipped        // could not be placed (e.g. time-locked in the past)
    case overflow       // not enough room even after shrinking to minimums
}

// Encapsulates constraints on a task
struct DurationConstraint: Codable, Hashable {
    var isLocked: Bool                  // if true, duration must equal plannedDuration
    var min: TimeInterval?              // seconds; respected when !isLocked
    var max: TimeInterval?              // seconds; respected when !isLocked

    init(isLocked: Bool, min: TimeInterval? = nil, max: TimeInterval? = nil) {
        self.isLocked = isLocked
        self.min = min
        self.max = max
    }
}

@Model
final class TaskItem {
    @Attribute(.unique) var id: UUID
    var name: String
    var details: String
    var plannedStart: Date             // original planned start
    var plannedDuration: TimeInterval  // seconds
    var isTimeLocked: Bool             // must start exactly at plannedStart?

    // Duration rules
    var duration: DurationConstraint
    
    var isCompleted: Bool = false

    // Results of latest scheduling pass
    var scheduledStart: Date?
    var scheduledDuration: TimeInterval?
    var scheduleStatusRaw: String

    // Relationship
    @Relationship(inverse: \DayPlan.tasks) var day: DayPlan?

    // Convenience
    var scheduleStatus: TaskScheduleStatus {
        get { TaskScheduleStatus(rawValue: scheduleStatusRaw) ?? .planned }
        set { scheduleStatusRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        name: String,
        details: String = "",
        plannedStart: Date,
        plannedDuration: TimeInterval,
        isTimeLocked: Bool,
        duration: DurationConstraint,
        isCompleted: Bool = false
    ) {
        self.id = id
        self.name = name
        self.details = details
        self.plannedStart = plannedStart
        self.plannedDuration = plannedDuration
        self.isTimeLocked = isTimeLocked
        self.duration = duration
        self.isCompleted = isCompleted
        self.scheduledStart = nil
        self.scheduledDuration = nil
        self.scheduleStatusRaw = TaskScheduleStatus.planned.rawValue
    }
}

@Model
final class DayPlan {
    @Attribute(.unique) var id: UUID
    var date: Date
    var dayStart: Date        // e.g. wake-up
    var dayEnd: Date          // e.g. bedtime
    @Relationship var tasks: [TaskItem]

    init(
        id: UUID = UUID(),
        date: Date,
        dayStart: Date,
        dayEnd: Date,
        tasks: [TaskItem] = []
    ) {
        self.id = id
        self.date = date
        self.dayStart = dayStart
        self.dayEnd = dayEnd
        self.tasks = tasks
    }
}
