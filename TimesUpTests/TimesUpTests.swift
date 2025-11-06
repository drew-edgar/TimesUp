//
//  TimesUpTests.swift
//  TimesUpTests
//
//  Created by Drew Edgar on 05/11/2025.
//

import Foundation
import Testing
@testable import TimesUp

@Suite("DayScheduler Engine")
struct DaySchedulerTests {

    // MARK: - Deterministic time helpers (UTC)

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }

    /// Build "2025-01-01 HH:mm" in UTC
    private func dt(_ hour: Int, _ minute: Int = 0) -> Date {
        DateComponents(calendar: cal, timeZone: cal.timeZone,
                       year: 2025, month: 1, day: 1, hour: hour, minute: minute).date!
    }

    private func makeEmptyPlan() -> DayPlan {
        DayPlan(date: dt(0), dayStart: dt(9), dayEnd: dt(20), tasks: [])
    }

    @discardableResult
    private func addTask(
        to plan: DayPlan,
        name: String,
        plannedStart: Date,
        plannedMinutes: Int,
        timeLocked: Bool,
        durationLocked: Bool,
        minMinutes: Int? = nil,
        maxMinutes: Int? = nil,
        completed: Bool = false
    ) -> TaskItem {
        let ti = TaskItem(
            name: name,
            plannedStart: plannedStart,
            plannedDuration: TimeInterval(plannedMinutes * 60),
            isTimeLocked: timeLocked,
            duration: DurationConstraint(
                isLocked: durationLocked,
                min: minMinutes.map { TimeInterval($0 * 60) },
                max: maxMinutes.map { TimeInterval($0 * 60) }
            ),
            isCompleted: completed
        )
        plan.tasks.append(ti)
        return ti
    }

    private func hm(_ date: Date) -> String {
        let f = DateFormatter(); f.timeZone = cal.timeZone; f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
    
    private let df: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.timeZone = TimeZone(secondsFromGMT: 0)   // keep tests deterministic
        f.dateFormat = "HH:mm"
        return f
    }()
    
    private func line(for t: TaskItem) -> String {
        switch t.scheduleStatus {
        case .scheduled:
            let d = t.scheduledDuration ?? 0
            let start = t.scheduledStart!
            let end = start.addingTimeInterval(d)
            return "• \(t.name): \(hm(start))–\(hm(end)) (\(Int(d/60))m) [scheduled]"
        case .skipped:
            return "• \(t.name): — [skipped (missed time-locked start)]"
        case .overflow:
            return "• \(t.name): — [didn’t fit]"
        case .planned:
            return "• \(t.name): — [not scheduled]"
        }
    }

    
    private func scheduleDump(_ plan: DayPlan) -> String {
        var lines: [String] = []
        lines.append("Day: \(df.string(from: plan.dayStart)) – \(df.string(from: plan.dayEnd))")
        lines.append("PLANNED:")
        for t in plan.tasks.sorted(by: { $0.plannedStart < $1.plannedStart }) {
            let end = t.plannedStart.addingTimeInterval(t.plannedDuration)
            lines.append("  • \(t.name): \(hm(t.plannedStart))–\(hm(end))  (\(Int(t.plannedDuration/60))m)"
                + (t.isTimeLocked ? " ⏱" : "")
                + (t.duration.isLocked ? " ⛓" : ""))
        }
        lines.append("RESCHEDULED:")
        for t in plan.tasks.sorted(by: { ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture) }) {
            lines.append(line(for: t))
        }
        return lines.joined(separator: "\n")
    }

    /// Attach a string to the Swift Testing report so it shows even on success.
    private func attach(_ title: String, _ text: String) {
        #expect(true, "\(title):\n\(text)")
    }

    // MARK: - Tests

    @Test("Time-locked task before deviation is skipped")
    func timeLockedBeforeDeviationIsSkipped() {
        let plan = makeEmptyPlan()
        let standup = addTask(
            to: plan, name: "Standup",
            plannedStart: dt(9,30), plannedMinutes: 30,
            timeLocked: true, durationLocked: true
        )
        _ = addTask(
            to: plan, name: "Deep Work",
            plannedStart: dt(10,0), plannedMinutes: 120,
            timeLocked: false, durationLocked: false, minMinutes: 60, maxMinutes: 180
        )

        let scheduler = DayScheduler()
        let result = scheduler.reschedule(plan: plan, deviationStart: dt(10,0))

        #expect(result.skippedTaskIDs.contains(standup.id))
        #expect(standup.scheduleStatus == .skipped)
    }

    @Test("Completed tasks are ignored completely")
    func completedTasksIgnored() {
        let plan = makeEmptyPlan()
        let email = addTask(
            to: plan, name: "Email",
            plannedStart: dt(9,30), plannedMinutes: 30,
            timeLocked: false, durationLocked: false, minMinutes: 10, maxMinutes: 60,
            completed: true
        )
        _ = addTask(
            to: plan, name: "Deep Work",
            plannedStart: dt(10,0), plannedMinutes: 120,
            timeLocked: false, durationLocked: false, minMinutes: 60, maxMinutes: 180
        )

        let scheduler = DayScheduler()
        _ = scheduler.reschedule(plan: plan, deviationStart: dt(9,0))

        #expect(email.isCompleted)
        #expect(email.scheduledStart == nil)
        #expect(email.scheduledDuration == nil)
    }

    @Test("No-min tasks are dropped first when short on time")
    func discardablesDroppedFirstWhenShort() {
        let plan = makeEmptyPlan()

        // Essential (explicit min > 0)
        let essential = addTask(
            to: plan, name: "Study",
            plannedStart: dt(9,30), plannedMinutes: 90,
            timeLocked: false, durationLocked: false, minMinutes: 60, maxMinutes: 120
        )

        // Discardable (no explicit min) -> should be overflowed first
        let discardable = addTask(
            to: plan, name: "Optional Reading",
            plannedStart: dt(11,30), plannedMinutes: 60,
            timeLocked: false, durationLocked: false, minMinutes: nil, maxMinutes: 90
        )

        // Only 60 minutes available in the day
        plan.dayStart = dt(10,0)
        plan.dayEnd   = dt(11,0)

        let scheduler = DayScheduler()
        let res = scheduler.reschedule(plan: plan, deviationStart: dt(10,0))

        // Optional should be dropped; essential should get scheduled time
        #expect(res.overflowTaskIDs.contains(discardable.id) || discardable.scheduleStatus == .overflow)
        #expect(essential.scheduleStatus == .scheduled)
        #expect((essential.scheduledDuration ?? 0) > 0)
    }

    @Test("Proportional shrink when tight but above minima")
    func proportionalShrink() {
        let plan = makeEmptyPlan()

        // A: base 120, min 60, max 150  (60m shrink room)
        let a = addTask(to: plan, name: "A", plannedStart: dt(9,30), plannedMinutes: 120,
                        timeLocked: false, durationLocked: false, minMinutes: 60, maxMinutes: 150)

        // B: base 60, min 60, max 90    (0m shrink room)
        let b = addTask(to: plan, name: "B", plannedStart: dt(11,30), plannedMinutes: 60,
                        timeLocked: false, durationLocked: false, minMinutes: 60, maxMinutes: 90)

        // Available gap = 150m → need to shrink 30m from base total (180 → 150)
        plan.dayStart = dt(9,0)
        plan.dayEnd   = dt(11,30)

        let scheduler = DayScheduler()
        _ = scheduler.reschedule(plan: plan, deviationStart: dt(9,0))

        // Expect B ~60m, A ~90m (all shrink comes from A)
        #expect(round((a.scheduledDuration ?? 0)/60) == 90)
        #expect(round((b.scheduledDuration ?? 0)/60) == 60)
    }

    @Test("Expand toward max when there is extra time")
    func expansionTowardMax() {
        let plan = makeEmptyPlan()
        let a = addTask(to: plan, name: "A", plannedStart: dt(9,30), plannedMinutes: 60,
                        timeLocked: false, durationLocked: false, minMinutes: 30, maxMinutes: 120)
        let b = addTask(to: plan, name: "B", plannedStart: dt(10,45), plannedMinutes: 60,
                        timeLocked: false, durationLocked: false, minMinutes: 30, maxMinutes: 180)

        // 5h day window (300m), base total 120 → expect some expansion
        plan.dayStart = dt(9,0)
        plan.dayEnd   = dt(14,0)

        let scheduler = DayScheduler()
        _ = scheduler.reschedule(plan: plan, deviationStart: dt(9,0))

        #expect((a.scheduledDuration ?? 0) >= 60*60)
        #expect((b.scheduledDuration ?? 0) >= 60*60)
        #expect((a.scheduledDuration ?? 0) <= 120*60)
        #expect((b.scheduledDuration ?? 0) <= 180*60)
        #expect(((a.scheduledDuration ?? 0) + (b.scheduledDuration ?? 0)) <= 300*60)
    }

    @Test("Placement respects fixed gaps (splitting allowed)")
    func placementRespectsFixedGaps() {
        let plan = makeEmptyPlan()

        // Fixed lunch 12:00–12:30
        _ = addTask(
            to: plan, name: "Lunch",
            plannedStart: dt(12,0), plannedMinutes: 30,
            timeLocked: true, durationLocked: true
        )

        // Flex 2h min=1h
        let deep = addTask(
            to: plan, name: "Deep Work",
            plannedStart: dt(9,30), plannedMinutes: 120,
            timeLocked: false, durationLocked: false, minMinutes: 60, maxMinutes: 180
        )

        plan.dayStart = dt(10,0)
        plan.dayEnd   = dt(14,0)

        let scheduler = DayScheduler()
        _ = scheduler.reschedule(plan: plan, deviationStart: dt(10,0))

        // If scheduled, first slice should appear before 12:00 (then continue after lunch)
        if let s = deep.scheduledStart {
            #expect(hm(s) <= "12:00")
        }
    }

    @Test("Extreme shortage after discarding no-min tasks overflows essential tail")
    func severeShortageOverflowsEssentialTail() {
        let plan = makeEmptyPlan()

        let optional = addTask(to: plan, name: "Optional", plannedStart: dt(10,0), plannedMinutes: 60,
                               timeLocked: false, durationLocked: false, minMinutes: nil, maxMinutes: 90)
        let e1 = addTask(to: plan, name: "E1", plannedStart: dt(10,0), plannedMinutes: 60,
                         timeLocked: false, durationLocked: false, minMinutes: 45, maxMinutes: 90)
        let e2 = addTask(to: plan, name: "E2", plannedStart: dt(11,0), plannedMinutes: 60,
                         timeLocked: false, durationLocked: false, minMinutes: 45, maxMinutes: 90)

        // Only 60 minutes in the day
        plan.dayStart = dt(12,0)
        plan.dayEnd   = dt(13,0)

        let scheduler = DayScheduler()
        let res = scheduler.reschedule(plan: plan, deviationStart: dt(12,0))

        // Optional dropped first
        #expect(res.overflowTaskIDs.contains(optional.id) || optional.scheduleStatus == .overflow)

        // Only one essential at min fits
        let scheduledEssentials = [e1, e2].filter { $0.scheduleStatus == .scheduled }
        #expect(scheduledEssentials.count == 1)
    }
    
    @Test("Example day")
    func exampleDay() {
        let plan = makeEmptyPlan()
        
        let e1 = addTask(to: plan, name: "breakfast", plannedStart: dt(10,0), plannedMinutes: 20,
                                             timeLocked: false, durationLocked: false, minMinutes: nil, maxMinutes: nil)
        
        let e2 = addTask(to: plan, name: "meeting", plannedStart: dt(12,0), plannedMinutes: 120,
                                             timeLocked: true, durationLocked: true, minMinutes: nil, maxMinutes: nil)
        
        let e3 = addTask(to: plan, name: "walk", plannedStart: dt(14,0), plannedMinutes: 90,
                        timeLocked: false, durationLocked: true, minMinutes: nil, maxMinutes: nil)

        
        plan.dayStart = dt(10,0)
        plan.dayEnd   = dt(18,0)
        
        let scheduler = DayScheduler()
        _ = scheduler.reschedule(plan: plan, deviationStart: dt(12,0))
        
        print("Hello")
        print(scheduleDump(plan))

        attach("Schedule Dump", scheduleDump(plan))
    }
}
