// DaySettingsView.swift
import SwiftUI
import SwiftData

struct DaySettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State var plan: DayPlan
    let day: Date

    private var dayRange: ClosedRange<Date> {
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let end = cal.date(byAdding: .day, value: 1, to: start)!.addingTimeInterval(-1)
        return start...end
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Day Start", selection: $plan.dayStart, in: dayRange, displayedComponents: [.hourAndMinute, .date])
                DatePicker("Day End", selection: $plan.dayEnd, in: dayRange, displayedComponents: [.hourAndMinute, .date])
            }
            .navigationTitle("Day Settings")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        // Ensure ordering
                        if plan.dayEnd <= plan.dayStart {
                            plan.dayEnd = Calendar.current.date(byAdding: .hour, value: 1, to: plan.dayStart)!
                        }
                        do { try context.save() }
                        catch { assertionFailure("SwiftData save failed: \(error)") }
                        dismiss()
                    }
                }
            }
        }
    }
}
