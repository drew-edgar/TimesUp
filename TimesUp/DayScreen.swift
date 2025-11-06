//
//  TimesUp
//
//  Created by Drew Edgar on 06/11/2025.
//


// DayScreen.swift
import SwiftUI
import SwiftData

enum TimelineMode: String, CaseIterable, Identifiable { case planned, rescheduled; var id: String { rawValue } }

struct DayScreen: View {
    @Environment(\.modelContext) private var context
    @Query private var plans: [DayPlan]

    let selectedDate: Date
    @State private var planRef: DayPlan? = nil
    @State private var mode: TimelineMode = .planned
    @State private var showAdd = false
    @State private var showEditDay = false
    @State private var showDeviationPicker = false
    @State private var deviation = Date()

    init(selectedDate: Date) {
        let day = Calendar.current.startOfDay(for: selectedDate)
        self.selectedDate = day
        let next = Calendar.current.date(byAdding: .day, value: 1, to: day)!
        _plans = Query(
            filter: #Predicate<DayPlan> { p in p.date >= day && p.date < next },
            sort: \.date
        )
    }

    private var plan: DayPlan {
        if let p = plans.first { return p }
        let cal = Calendar.current
        let dayStart = cal.date(bySettingHour: 9, minute: 0, second: 0, of: selectedDate)!
        let dayEnd   = cal.date(bySettingHour: 20, minute: 0, second: 0, of: selectedDate)!
        let new = DayPlan(date: selectedDate, dayStart: dayStart, dayEnd: dayEnd)
        context.insert(new)
        do { try context.save() }
        catch { assertionFailure("SwiftData save failed: \(error)") }
        return new
    }

    private var dayRange: ClosedRange<Date> {
        let cal = Calendar.current
        let start = cal.date(bySettingHour: 0, minute: 0, second: 0, of: selectedDate)!
        let end = cal.date(bySettingHour: 23, minute: 59, second: 59, of: selectedDate)!
        return start...end
    }

    private var rows: [TaskItem] {
        switch mode {
        case .planned:
            return plan.tasks.sorted { $0.plannedStart < $1.plannedStart }
        case .rescheduled:
            return plan.tasks
                .filter { $0.scheduleStatus == .scheduled && $0.scheduledStart != nil }
                .sorted { ($0.scheduledStart ?? .distantPast) < ($1.scheduledStart ?? .distantPast) }
        }
    }

    var body: some View {
        List {
            if rows.isEmpty {
                ContentUnavailableView("No tasks yet", systemImage: "text.badge.plus", description: Text("Add a task to this day."))
            } else {
                Section(mode == .planned ? "Planned" : "Rescheduled") {
                    ForEach(rows) { t in
                        TaskRow(task: t, mode: mode)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    context.delete(t); try? context.save()
                                } label: { Label("Delete", systemImage: "trash") }

                                NavigationLink {
                                    TaskEditorView(plan: plan, task: t)
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                                .tint(.indigo)
                            }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(selectedDate.formatted(date: .abbreviated, time: .omitted))
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    showEditDay = true
                } label: { Image(systemName: "calendar.badge.clock") }

                Menu {
                    Button {
                        deviation = Date().clamped(to: dayRange)
                        runScheduler(deviation: deviation)
                    } label: {
                        Label("Reschedule from Now", systemImage: "clock.fill")
                    }
                    Button {
                        deviation = plan.dayStart
                        showDeviationPicker = true
                    } label: {
                        Label("Pick Deviation Time…", systemImage: "clock")
                    }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }

                Button {
                    showAdd = true
                } label: { Image(systemName: "plus") }
            }
            ToolbarItem(placement: .principal) {
                Picker("", selection: $mode) {
                    Text("Planned").tag(TimelineMode.planned)
                    Text("Rescheduled").tag(TimelineMode.rescheduled)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 260)
            }
        }
        .sheet(isPresented: $showAdd) {
            NavigationStack { TaskEditorView(plan: plan, task: nil) }
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showEditDay) {
            DaySettingsView(plan: plan, day: selectedDate)
                .presentationDetents([.height(260)])
        }
        .sheet(isPresented: $showDeviationPicker) {
            NavigationStack {
                Form {
                    DatePicker("Deviation Time",
                               selection: $deviation,
                               in: dayRange,
                               displayedComponents: [.hourAndMinute])
                }
                .navigationTitle("Reschedule")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Run") { runScheduler(deviation: deviation) }
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { showDeviationPicker = false }
                    }
                }
            }
            .presentationDetents([.height(200)])
        }
    }

    private func runScheduler(deviation: Date) {
        let scheduler = DayScheduler()
        _ = scheduler.reschedule(plan: plan, deviationStart: deviation.clamped(to: dayRange))
        do { try context.save() }
        catch { assertionFailure("SwiftData save failed: \(error)") }
        mode = .rescheduled
        showDeviationPicker = false
    }
}

public extension Date {
    /// Returns `self` clamped inside the given date range.
    public func clamped(to range: ClosedRange<Date>) -> Date {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
