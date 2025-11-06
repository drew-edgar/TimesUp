//
//  Scheduler.swift
//  TimesUp
//
//  Created by Drew Edgar on 05/11/2025.
//

import Foundation

/// An interval on the timeline tied to a task. The engine might split a task across multiple gaps,
/// so a task can have multiple blocks.
struct ScheduledBlock: Equatable {
    var start: Date
    var end: Date
    var taskID: UUID
}

/// Summary returned by one scheduling pass.
struct ScheduleResult {
    var scheduled: [ScheduledBlock]     // final timeline
    var skippedTaskIDs: [UUID]          // time-locked missed or could not fit
    var overflowTaskIDs: [UUID]         // not enough time even at minimum
}

/// The "reflow" engine
struct DayScheduler {

    /// Normalized flexible-task info for scheduling math
    struct FlexInfo {
        let task: TaskItem
        let min: TimeInterval           // minimum allowed duration (0 for discardable)
        let base: TimeInterval          // “planned”/target duration
        let max: TimeInterval           // maximum allowed duration
        let order: Int                  // preserves original user order
        let discardable: Bool           // true if no explicit min and not duration-locked
    }

    /// Re-schedule the day given a deviation (e.g., you woke up late).
    /// - Parameters:
    ///   - plan: the day plan to reflow
    ///   - deviationStart: the actual new earliest time you can start (e.g. dayStart + 1h)
    /// - Returns: schedule result; also mutates TaskItem scheduled fields in memory
    func reschedule(plan: DayPlan, deviationStart: Date) -> ScheduleResult {

        let dayStart = max(plan.dayStart, deviationStart)     // cannot start before deviation
        let dayEnd   = plan.dayEnd

        // --- Filter & sort tasks we can operate on ---
        let activeTasks = plan.tasks
            .filter { !$0.isCompleted }
            .sorted(by: { $0.plannedStart < $1.plannedStart })

        // --- 1) Pin time-locked tasks (whole or remaining portion) ---
        var fixedBlocks: [ScheduledBlock] = []
        var skippedTimeLockedIDs: Set<UUID> = []

        for t in activeTasks where t.isTimeLocked {
            // Decide the intended duration for the locked task
            let plannedEnd: Date = {
                let dur: TimeInterval = t.duration.isLocked
                    ? t.plannedDuration
                    : min(t.duration.max ?? t.plannedDuration, t.plannedDuration)
                return t.plannedStart.addingTimeInterval(dur)
            }()

            // If the event ends before the (late) dayStart → truly missed
            if plannedEnd <= dayStart || t.plannedStart >= dayEnd {
                skippedTimeLockedIDs.insert(t.id)
                continue
            }

            // Otherwise, block whichever portion still intersects the scheduling window
            let start = max(t.plannedStart, dayStart)
            let end   = min(plannedEnd, dayEnd)

            // Defensive guard: only add if there's positive length
            if end > start {
                fixedBlocks.append(.init(start: start, end: end, taskID: t.id))
            } else {
                skippedTimeLockedIDs.insert(t.id)
            }
        }


        fixedBlocks.sort(by: { $0.start < $1.start })
        let gaps = computeGaps(dayStart: dayStart, dayEnd: dayEnd, fixed: fixedBlocks)

        // --- 2) Build flexible pool (non time-locked) with discardable policy ---
        let flexTasks = activeTasks.filter { !$0.isTimeLocked }

        let flexInfos: [FlexInfo] = flexTasks.enumerated().map { (idx, t) in
            let isDurationLocked = t.duration.isLocked
            let hasExplicitMin = (t.duration.min != nil)

            let discardable = (!isDurationLocked && !hasExplicitMin)

            let minDur: TimeInterval
            let baseDur: TimeInterval
            let maxDur: TimeInterval

            if isDurationLocked {
                minDur = t.plannedDuration
                baseDur = t.plannedDuration
                maxDur = t.plannedDuration
            } else {
                // If no explicit min, mark as discardable and set min = 0
                minDur = hasExplicitMin ? (t.duration.min ?? 0) : 0
                baseDur = t.plannedDuration
                maxDur  = t.duration.max ?? max(t.plannedDuration,
                                                min(t.plannedDuration * 2, 8 * 60 * 60))
            }

            return FlexInfo(task: t, min: minDur, base: baseDur, max: maxDur,
                            order: idx, discardable: discardable)
        }

        // --- 3) Triage by capacity ---
        let totalGapTime = gaps.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }

        // Split into essential (min > 0) and discardable (min == 0)
        let essential   = flexInfos.filter { !$0.discardable }.sorted { $0.order < $1.order }
        let discardable = flexInfos.filter {  $0.discardable }.sorted { $0.order < $1.order }

        let essentialMinSum = essential.reduce(0) { $0 + $1.min }

        // If even the essential minima don't fit, keep a prefix of essential at min,
        // overflow the rest of essential and all discardables.
        if totalGapTime < essentialMinSum {
            var keep: [FlexInfo] = []
            var acc: TimeInterval = 0

            for fi in essential {
                if acc + fi.min <= totalGapTime {
                    keep.append(fi); acc += fi.min
                } else { break }
            }

            var overflowIDs: [UUID] = []
            let keptIDs = Set(keep.map { $0.task.id })
            overflowIDs.append(contentsOf: essential.filter { !keptIDs.contains($0.task.id) }.map { $0.task.id })
            overflowIDs.append(contentsOf: discardable.map { $0.task.id })

            // Assign kept at their min
            var assigned: [UUID: TimeInterval] = [:]
            for fi in keep { assigned[fi.task.id] = fi.min }

            // Place base (min) in order
            var placed = placeFlexBase(plan: plan,
                                       fixedBlocks: fixedBlocks,
                                       gaps: gaps,
                                       flexSubset: keep,
                                       assigned: assigned)

            placed.sort(by: { $0.start < $1.start })

            // Write-back & return
            return writeBackAndSummarize(plan: plan,
                                         scheduledBlocks: placed,
                                         skippedTimeLocked: skippedTimeLockedIDs,
                                         overflowIDs: overflowIDs)
        }

        // Else, we can at least cover essential minima; include everything and proceed.
        let combined = (essential + discardable).sorted { $0.order < $1.order }

        // --- 4) Base assignment (no expansion here) ---
        let baseAssigned = computeBaseDurations(flexSubset: combined, totalGapTime: totalGapTime)

        // --- 5) Place base durations sequentially (user order) ---
        var placed = placeFlexBase(plan: plan,
                                   fixedBlocks: fixedBlocks,
                                   gaps: gaps,
                                   flexSubset: combined,
                                   assigned: baseAssigned)

        // --- 6) Post-placement expansion that doesn't shift anyone's start ---
        // (Uses only forward slack after each task's last block, up to its 'max')
        placed = expandWithoutShiftingStarts(plan: plan,
                                             scheduled: placed,
                                             flexSubset: combined,
                                             assigned: baseAssigned)

        placed.sort(by: { $0.start < $1.start })

        // --- 7) Write-back & return ---
        return writeBackAndSummarize(plan: plan,
                                     scheduledBlocks: placed,
                                     skippedTimeLocked: skippedTimeLockedIDs,
                                     overflowIDs: [])
    }

    // MARK: - Helpers

    /// Compute open gaps between [dayStart, dayEnd] excluding fixed blocks
    private func computeGaps(dayStart: Date, dayEnd: Date, fixed: [ScheduledBlock]) -> [ScheduledBlock] {
        var result: [ScheduledBlock] = []
        var cursor = dayStart

        for block in fixed {
            if block.start > cursor {
                result.append(.init(start: cursor, end: block.start, taskID: UUID())) // gap id unused
            }
            cursor = max(cursor, block.end)
        }
        if cursor < dayEnd {
            result.append(.init(start: cursor, end: dayEnd, taskID: UUID()))
        }
        return result
    }
    
    
    private func availableGapTime(from fromTime: Date, in gaps: [ScheduledBlock]) -> TimeInterval {
        var total: TimeInterval = 0
        for g in gaps {
            // no overlap if the gap ends before the window
            if g.end <= fromTime { continue }
            let s = max(g.start, fromTime)
            if s < g.end { total += g.end.timeIntervalSince(s) }
        }
        return total
    }

    /// Assign durations for the base pass:
    /// - If total time < baseSum: shrink from base toward min proportionally
    /// - Else: give everyone exactly base (no expansion here)
    private func computeBaseDurations(
        flexSubset: [FlexInfo],
        totalGapTime: TimeInterval
    ) -> [UUID: TimeInterval] {

        let mins  = flexSubset.map { $0.min }
        let bases = flexSubset.map { $0.base }

        let minSum  = mins.reduce(0, +)
        let baseSum = bases.reduce(0, +)

        // Clamp to valid lower bound (if somehow < minSum, caller would have overflowed earlier)
        let available = max(totalGapTime, minSum)

        var assignments = [UUID: TimeInterval](minimumCapacity: flexSubset.count)

        if available >= baseSum - 0.5 {
            // Enough for bases → freeze at base
            for (idx, fi) in flexSubset.enumerated() {
                assignments[fi.task.id] = bases[idx]
            }
            return assignments
        }

        // Not enough for base → shrink proportionally base→min
        let shrinkNeeded = baseSum - available
        let shrinkRooms = zip(bases, mins).map { $0 - $1 } // base - min
        let roomSum = max(0.0001, shrinkRooms.reduce(0, +))

        for (idx, fi) in flexSubset.enumerated() {
            let portion = shrinkRooms[idx] / roomSum
            let assign = max(fi.min, fi.base - shrinkNeeded * portion)
            assignments[fi.task.id] = assign
        }
        return assignments
    }

    /// Place base-assigned flex tasks sequentially (user order) into gaps.
    /// - Do NOT start a task earlier than its plannedStart if there is enough capacity
    ///   after its plannedStart to place this task and all *later* tasks at their base-assigned times.
    /// - Still split across gaps as needed (contiguous not required).
    /// - Still respect fixed blocks (gaps already exclude them).
    /// Place base-assigned flex tasks sequentially (user order) into gaps.
    /// Rules:
    /// - Prefer keeping each task contiguous. Do NOT start a task before a fixed boundary
    ///   if there is enough capacity after that boundary to keep this task (and later tasks)
    ///   at their base-assigned durations.
    /// - Duration-locked tasks (min==base==max) must be placed as a single slice if possible.
    ///   We search ahead for a single gap that can contain them; only if none exists do we give up.
    /// - Flexible tasks may split, but only when necessary to make everything fit.
    private func placeFlexBase(
        plan: DayPlan,
        fixedBlocks: [ScheduledBlock],
        gaps: [ScheduledBlock],
        flexSubset: [FlexInfo],
        assigned: [UUID: TimeInterval]
    ) -> [ScheduledBlock] {

        var scheduled = fixedBlocks

        // Precompute: remaining base duration for each task and suffix sums (this task + all later tasks)
        let baseByID = Dictionary(uniqueKeysWithValues: flexSubset.map { ($0.task.id, assigned[$0.task.id] ?? 0) })
        var suffixRemaining: [Int: TimeInterval] = [:]
        var running: TimeInterval = 0
        for idx in flexSubset.indices.reversed() {
            running += baseByID[flexSubset[idx].task.id] ?? 0
            suffixRemaining[idx] = running
        }

        // Cursor over gaps
        var gapIdx = 0
        var cursor = gaps.first?.start
        func advanceCursor(_ to: Date) { cursor = (cursor.map { max($0, to) }) ?? to }
        if let first = gaps.first { cursor = first.start }

        // Local helper: find the next single gap that can fit `need` contiguously,
        // starting no earlier than `earliestStart`. Returns (gapIndex, actualStart) or nil.
        func nextGapThatFits(from startIndex: Int, earliestStart: Date, need: TimeInterval) -> (Int, Date)? {
            guard need > 0 else { return nil }
            var i = max(0, startIndex)
            while i < gaps.count {
                let g = gaps[i]
                let start = max(g.start, earliestStart)
                if start < g.end {
                    let cap = g.end.timeIntervalSince(start)
                    if cap + 0.5 >= need { return (i, start) }
                }
                i += 1
            }
            return nil
        }

        for (i, fi) in flexSubset.enumerated() {
            var need = baseByID[fi.task.id] ?? 0
            if need <= 0 { continue }

            let planned = fi.task.plannedStart
            let isDurLocked = (fi.min == fi.base && fi.base == fi.max)

            var startedThisTask = false

            while need > 0 {
                guard gapIdx < gaps.count else { break }
                let gap = gaps[gapIdx]
                advanceCursor(gap.start)
                guard let c = cursor else { break }

                if c >= gap.end { gapIdx += 1; continue }

                // Capacity guard: avoid starting before planned if not necessary
                if c < planned {
                    let needSuffix = suffixRemaining[i] ?? need
                    let haveAfterPlanned = availableGapTime(from: planned, in: gaps)
                    if haveAfterPlanned + 0.5 >= needSuffix {
                        cursor = planned
                        continue
                    }
                }

                let usableStart = max(c, gap.start)
                let usableEnd   = gap.end
                let usable      = usableEnd.timeIntervalSince(usableStart)
                if usable <= 0 { gapIdx += 1; continue }

                // --- Contiguity preference across fixed boundary on first placement ---
                if !startedThisTask && need > usable {
                    if isDurLocked {
                        // For duration-locked, try to find a single future gap that can fit the whole task
                        if let (fitIdx, fitStart) = nextGapThatFits(from: gapIdx + 1,
                                                                    earliestStart: usableEnd,
                                                                    need: need) {
                            gapIdx = fitIdx
                            cursor = fitStart
                            // re-loop, don't place in this small pre-locked gap
                            continue
                        }
                        // No single future gap can hold it → we will fail to place fully; fall through
                    } else {
                        // Flexible: if there is enough total capacity after this boundary
                        // for this task + all later tasks at base, skip this small gap to keep contiguous
                        let needSuffix = suffixRemaining[i] ?? need
                        let haveAfterThisGap = availableGapTime(from: usableEnd, in: gaps)
                        if haveAfterThisGap + 0.5 >= needSuffix {
                            gapIdx += 1
                            cursor = (gapIdx < gaps.count) ? gaps[gapIdx].start : usableEnd
                            continue
                        }
                        // Otherwise we must use this early time to make everything fit → allow split
                    }
                }
                // ---------------------------------------------------------------------

                // Place a slice within this gap
                let slice = min(need, usable)
                scheduled.append(.init(start: usableStart,
                                       end: usableStart.addingTimeInterval(slice),
                                       taskID: fi.task.id))
                need -= slice
                startedThisTask = true
                cursor = usableStart.addingTimeInterval(slice)

                if cursor! >= gap.end { gapIdx += 1 }
            }
        }

        scheduled.sort { $0.start < $1.start }
        return scheduled
    }




    /// Grow tasks up to their max using only the slack *after* each task,
    /// without shifting other tasks' start times (i.e., never crossing the next block's start).
    private func expandWithoutShiftingStarts(
        plan: DayPlan,
        scheduled: [ScheduledBlock],
        flexSubset: [FlexInfo],
        assigned: [UUID: TimeInterval]
    ) -> [ScheduledBlock] {

        var blocks = scheduled // working copy

        // Maps for quick lookup
        let maxByID  = Dictionary(uniqueKeysWithValues: flexSubset.map { ($0.task.id, $0.max) })
        // Base assigned used only to know who is eligible (everyone) and current totals
        // (we'll recompute totals from blocks)
        var blocksByTask = Dictionary(grouping: blocks) { $0.taskID }

        // Global chronological order
        blocks.sort { $0.start < $1.start }

        // For each task, only extend its LAST block forward into slack before the next block.
        for fi in flexSubset {
            let id = fi.task.id
            let maxDur = maxByID[id] ?? 0

            guard var myBlocks = blocksByTask[id], !myBlocks.isEmpty else { continue }
            myBlocks.sort { $0.end < $1.end }
            guard let last = myBlocks.last else { continue }

            // Current total for this task
            let currentTotal = blocksByTask[id]?.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } ?? 0
            var remainingGrowth = max(0, maxDur - currentTotal)
            if remainingGrowth <= 0 { continue }

            // Find earliest next block start after this last block (any task)
            let nextStart = blocks
                .filter { $0.start >= last.end && $0.taskID != id }
                .map { $0.start }
                .min() ?? plan.dayEnd

            let slack = max(0, nextStart.timeIntervalSince(last.end))
            let grow = min(slack, remainingGrowth)
            if grow <= 0 { continue }

            // Apply growth to the last block in the global list
            if let idxInGlobal = blocks.firstIndex(where: { $0.start == last.start && $0.end == last.end && $0.taskID == id }) {
                blocks[idxInGlobal].end = blocks[idxInGlobal].end.addingTimeInterval(grow)
            }

            // Update per-task view for subsequent checks (not strictly necessary after single pass)
            if let idxInTask = blocksByTask[id]?.firstIndex(where: { $0.start == last.start && $0.end == last.end && $0.taskID == id }) {
                blocksByTask[id]![idxInTask].end = blocksByTask[id]![idxInTask].end.addingTimeInterval(grow)
            }
        }

        return blocks.sorted { $0.start < $1.start }
    }

    /// Writes results back into the model objects and returns a ScheduleResult.
    private func writeBackAndSummarize(
        plan: DayPlan,
        scheduledBlocks: [ScheduledBlock],
        skippedTimeLocked: Set<UUID>,
        overflowIDs: [UUID]
    ) -> ScheduleResult {

        let scheduled = scheduledBlocks.sorted { $0.start < $1.start }

        // Aggregate totals and first starts
        var totalByID: [UUID: TimeInterval] = [:]
        var firstStartByID: [UUID: Date] = [:]
        for b in scheduled {
            totalByID[b.taskID, default: 0] += b.end.timeIntervalSince(b.start)
            firstStartByID[b.taskID] = firstStartByID[b.taskID] ?? b.start
        }

        for t in plan.tasks {
            if t.isCompleted { continue }

            if skippedTimeLocked.contains(t.id) {
                t.scheduledStart = nil
                t.scheduledDuration = nil
                t.scheduleStatus = .skipped
                continue
            }

            if let total = totalByID[t.id], total > 0 {
                t.scheduledStart = firstStartByID[t.id]
                t.scheduledDuration = total
                t.scheduleStatus = .scheduled
            } else if overflowIDs.contains(t.id) {
                t.scheduledStart = nil
                t.scheduledDuration = nil
                t.scheduleStatus = .overflow
            } else if t.isTimeLocked {
                // If time-locked but we didn't create a block (shouldn't happen unless out-of-range)
                t.scheduledStart = nil
                t.scheduledDuration = nil
                t.scheduleStatus = .skipped
            } else {
                t.scheduledStart = nil
                t.scheduledDuration = nil
                t.scheduleStatus = .overflow
            }
        }

        return ScheduleResult(
            scheduled: scheduled,
            skippedTaskIDs: Array(skippedTimeLocked),
            overflowTaskIDs: overflowIDs
        )
    }
}
