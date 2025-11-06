////
////  DayView.swift
////  TimesUp
////
////  Created by Drew Edgar on 06/11/2025.
////
//
//import SwiftUI
//import SwiftData
//
//struct DayView: View {
//    @Environment(\.modelContext) private var context
//    @Query private var plans: [DayPlan]
//
//    let selectedDate: Date
//    @State private var mode: TimelineMode = .planned
//    @State private var showAdd = false
//    @State private var showEditDay = false
//    @State private var rescheduleSheet = false
//    @State private var customDeviation = Date()
//
//    init(selectedDate: Date) {
//        self.selectedDate = Calendar.current.startOfDay(for: selectedDate)
//        let start = self.selectedDate
//        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
//        // Fetch today’s DayPlan (by date range)
//        _plans = Query(
//            filter: #Predicate<DayPlan> { plan in
//                plan.date >= start && plan.date < end
//            },
//            sort: \.date
//        )
//    }
//
//    private var plan: DayPlan {
//        if let p = plans.first { return p }
//        // Create one if missing
//        let cal = Calendar.current
//        let dayStart = cal.date(bySettingHour: 9, minute: 0, second: 0, of: selectedDate)!
//        let dayEnd   = cal.date(bySettingHour: 20, minute: 0, second: 0, of: selectedDate)!
//        let new = DayPlan(date: selectedDate, dayStart: dayStart, dayEnd: dayEnd)
//        context.insert(new)
//        try? context.save()
//        return new
//    }
//
//    var body: some View {
//        ZStack(alignment: .bottomTrailing) {
//            VStack(spacing: 8) {
//                Picker("", selection: $mode) {
//                    Text("Planned").tag(TimelineMode.planned)
//                    Text("Rescheduled").tag(TimelineMode.rescheduled)
//                }
//                .pickerStyle(.segmented)
//                .padding(.horizontal)
//
//                TimelineView(plan: plan, mode: mode)
//                    .id(mode) // refresh layout on toggle
//            }
//
//            // Floating Actions
//            VStack(spacing: 12) {
//                Button {
//                    showEditDay = true
//                } label: {
//                    Label("Day", systemImage: "calendar.badge.clock")
//                        .labelStyle(.iconOnly)
//                }
//                .buttonStyle(FABStyle())
//
//                Button {
//                    rescheduleSheet = true
//                    customDeviation = Date()
//                } label: {
//                    Label("Reschedule", systemImage: "arrow.triangle.2.circlepath")
//                        .labelStyle(.iconOnly)
//                }
//                .buttonStyle(FABStyle())
//
//                Button {
//                    showAdd = true
//                } label: {
//                    Label("Add Task", systemImage: "plus")
//                        .labelStyle(.iconOnly)
//                }
//                .buttonStyle(FABStyle())
//            }
//            .padding(.trailing, 16)
//            .padding(.bottom, 16)
//        }
//        .sheet(isPresented: $showAdd) {
//            TaskEditorView(plan: plan, task: nil)
//                .presentationDetents([.medium, .large])
//        }
//        .sheet(isPresented: $showEditDay) {
//            DaySettingsView(plan: plan)
//                .presentationDetents([.height(260)])
//        }
//        .confirmationDialog("Reschedule", isPresented: $rescheduleSheet, titleVisibility: .visible) {
//            Button("Use Now (\(Date.now.formatted(date: .omitted, time: .shortened)))") {
//                runScheduler(deviation: Date())
//            }
//            Button("Pick Time…") {
//                // Present a quick sheet to choose time
//                presentTimePicker()
//            }
//            Button("Cancel", role: .cancel) {}
//        }
//    }
//
//    private func presentTimePicker() {
//        // Simple inline modal using a sheet
//        let host = UIHostingController(rootView:
//            TimePickerSheet(date: $customDeviation) {
//                runScheduler(deviation: customDeviation)
//            }
//        )
//        UIApplication.shared.windows.first?.rootViewController?.present(host, animated: true)
//    }
//
//    private func runScheduler(deviation: Date) {
//        let scheduler = DayScheduler()
//        _ = scheduler.reschedule(plan: plan, deviationStart: deviation)
//        try? context.save()
//        mode = .rescheduled
//    }
//}
//
//// Floating button style
//struct FABStyle: ButtonStyle {
//    func makeBody(configuration: Configuration) -> some View {
//        configuration.label
//            .font(.system(size: 20, weight: .semibold))
//            .foregroundStyle(.white)
//            .padding(14)
//            .background(Circle().fill(configuration.isPressed ? Color.accentColor.opacity(0.7) : .accentColor))
//            .shadow(radius: 6, y: 3)
//    }
//}
//
//private struct TimePickerSheet: View {
//    @Binding var date: Date
//    var onConfirm: () -> Void
//    var body: some View {
//        NavigationStack {
//            VStack {
//                DatePicker("Deviation Time", selection: $date, displayedComponents: [.hourAndMinute, .date])
//                    .datePickerStyle(.wheel)
//                    .labelsHidden()
//                Spacer()
//            }
//            .padding()
//            .toolbar {
//                ToolbarItem(placement: .confirmationAction) {
//                    Button("Run") { onConfirm() }
//                }
//                ToolbarItem(placement: .cancellationAction) {
//                    Button("Close") {
//                        UIApplication.shared.windows.first?.rootViewController?.dismiss(animated: true)
//                    }
//                }
//            }
//        }
//    }
//}
