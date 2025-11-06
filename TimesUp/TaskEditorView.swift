// TaskEditorView.swift
import SwiftUI
import SwiftData

struct TaskEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    let plan: DayPlan
    var task: TaskItem? // nil = new

    @State private var name = ""
    @State private var details = ""
    @State private var start = Date()
    @State private var durationMin = 60

    @State private var isTimeLocked = false
    @State private var isDurLocked = false
    @State private var minMin: Int? = nil      // default: None
    @State private var maxMin: Int? = nil      // default: None
    @State private var isCompleted = false

    private var dayRange: ClosedRange<Date> {
        let cal = Calendar.current
        let d = cal.startOfDay(for: plan.date)
        let end = cal.date(byAdding: .day, value: 1, to: d)!.addingTimeInterval(-1)
        return d...end
    }

    var body: some View {
        Form {
            Section("Task") {
                TextField("Title", text: $name)
                TextField("Description", text: $details, axis: .vertical)
                    .lineLimit(2...4)
                DatePicker("Start",
                           selection: $start,
                           in: dayRange,
                           displayedComponents: [.hourAndMinute, .date])
                Stepper(value: $durationMin, in: 5...480, step: 5) {
                    HStack { Text("Duration"); Spacer(); Text("\(durationMin) min") }
                }
            }

            Section("Locks") {
                Toggle("Time-locked (must start exactly)", isOn: $isTimeLocked)
                Toggle("Duration-locked (exact length)", isOn: $isDurLocked)
            }

            Section("Flexible Duration Limits") {
                if isDurLocked {
                    Text("Not applicable while duration-locked")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    HStack {
                        Text("Minimum")
                        Spacer()
                        Picker("Min", selection: Binding(
                            get: { minMin ?? 0 },
                            set: { minMin = $0 == 0 ? nil : $0 }
                        )) {
                            Text("None").tag(0)
                            ForEach([5,10,15,20,25,30,45,60,90,120], id: \.self) { v in
                                Text("\(v)m").tag(v)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    HStack {
                        Text("Maximum")
                        Spacer()
                        Picker("Max", selection: Binding(
                            get: { maxMin ?? 0 },
                            set: { maxMin = $0 == 0 ? nil : $0 }
                        )) {
                            Text("None").tag(0)
                            ForEach([30,45,60,90,120,150,180,240,300,480], id: \.self) { v in
                                Text("\(v)m").tag(v)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }
            }

            Section {
                Toggle("Completed", isOn: $isCompleted)
            }
        }
        .navigationTitle(task == nil ? "Add Task" : "Edit Task")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear { loadInitial() }
    }

    private func loadInitial() {
        if let t = task {
            name = t.name
            details = t.details
            start = t.plannedStart
            durationMin = Int(t.plannedDuration / 60)
            isTimeLocked = t.isTimeLocked
            isDurLocked = t.duration.isLocked
            minMin = t.duration.min.map { Int($0/60) } // may be nil
            maxMin = t.duration.max.map { Int($0/60) }
            isCompleted = t.isCompleted
        } else {
            // new defaults
            let now = Date()
            let clamped = min(max(now, dayRange.lowerBound), dayRange.upperBound)
            start = max(plan.dayStart, clamped)
            durationMin = 60
            isTimeLocked = false
            isDurLocked = false
            minMin = nil    // None by default
            maxMin = nil    // None by default
            isCompleted = false
        }
    }

    private func save() {
        let durSec = TimeInterval(durationMin * 60)
        let minSec = minMin.map { TimeInterval($0 * 60) }
        let maxSec = maxMin.map { TimeInterval($0 * 60) }

        if let t = task {
            t.name = name
            t.details = details
            t.plannedStart = start
            t.plannedDuration = durSec
            t.isTimeLocked = isTimeLocked
            t.duration = .init(isLocked: isDurLocked, min: minSec, max: maxSec)
            t.isCompleted = isCompleted
        } else {
            let new = TaskItem(
                name: name,
                details: details,
                plannedStart: start,
                plannedDuration: durSec,
                isTimeLocked: isTimeLocked,
                duration: .init(isLocked: isDurLocked, min: minSec, max: maxSec),
                isCompleted: isCompleted
            )
            new.day = plan
            context.insert(new)
        }
        do { try context.save() } catch { assertionFailure("Save failed: \(error)") }
        dismiss()
    }
}
