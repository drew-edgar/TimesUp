//
//  TimesUpApp.swift
//  TimesUp
//
//  Created by Drew Edgar on 05/11/2025.
//

// TimesUpApp.swift
import SwiftUI
import SwiftData

@main
struct TimesUpApp: App {
    var body: some Scene {
        WindowGroup {
            CalendarScreen()
        }
        .modelContainer(for: [DayPlan.self, TaskItem.self]) // single source of truth
    }
}

