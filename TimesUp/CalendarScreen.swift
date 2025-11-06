//
//  CalendarScreen.swift
//  TimesUp
//
//  Created by Drew Edgar on 06/11/2025.
//


import SwiftUI
import SwiftData

struct CalendarScreen: View {
    @State private var selectedDate = Calendar.current.startOfDay(for: Date())

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                DatePicker(
                    "Pick a day",
                    selection: $selectedDate,
                    displayedComponents: [.date]
                )
                .datePickerStyle(.graphical)
                .padding(.horizontal)

                NavigationLink {
                    DayScreen(selectedDate: selectedDate)
                } label: {
                    Label("Open Day", systemImage: "calendar")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal)
            }
            .navigationTitle("Time's Up")
        }
    }
}
