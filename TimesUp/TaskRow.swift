//
//  TaskRow.swift
//  TimesUp
//
//  Created by Drew Edgar on 06/11/2025.
//


// TaskRow.swift
import SwiftUI
import SwiftData

struct TaskRow: View {
    @Environment(\.modelContext) private var context
    @Bindable var task: TaskItem
    let mode: TimelineMode

    private var start: Date? {
        switch mode {
        case .planned: return task.plannedStart
        case .rescheduled: return task.scheduledStart
        }
    }
    private var duration: TimeInterval? {
        switch mode {
        case .planned: return task.plannedDuration
        case .rescheduled: return task.scheduledDuration
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            // Checkbox
            Button {
                task.isCompleted.toggle()
                do { try context.save() }
                catch { assertionFailure("SwiftData save failed: \(error)") }
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(task.isCompleted ? .green : .secondary)
                    .accessibilityLabel(task.isCompleted ? "Mark incomplete" : "Mark completed")
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(task.name)
                        .font(.headline)
                        .strikethrough(task.isCompleted, color: .secondary)
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    HStack(spacing: 8) {
                        Image(systemName: task.isTimeLocked ? "lock.fill" : "lock.open")
                            .foregroundStyle(task.isTimeLocked ? .red : .secondary)
                            .help(task.isTimeLocked ? "Time locked" : "Time flexible")
                        Image(systemName: task.duration.isLocked ? "lock.fill" : "lock.open")
                            .foregroundStyle(task.duration.isLocked ? .red : .secondary)
                            .help(task.duration.isLocked ? "Duration locked" : "Duration flexible")
                    }
                    .font(.caption)
                }

                if let s = start, let d = duration {
                    let e = s.addingTimeInterval(d)
                    Text("\(s.formatted(date: .omitted, time: .shortened)) – \(e.formatted(date: .omitted, time: .shortened)) • \(Int(round(d/60)))m")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    if mode == .rescheduled && task.scheduleStatus != .scheduled && !task.isCompleted {
                        Text(task.scheduleStatus == .skipped ? "Skipped (missed time-locked start)" : "Didn’t fit")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("—")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 8) // consistent row height feel
    }
}
