////
////  TimelineView.swift
////  TimesUp
////
////  Created by Drew Edgar on 06/11/2025.
////
//
//import SwiftUI
//import SwiftData
//
//
//struct TimelineView: View {
//    let plan: DayPlan
//    let mode: TimelineMode
//
//    private var blocks: [TaskBlock] {
//        switch mode {
//        case .planned:
//            return plan.tasks
//                .sorted { $0.plannedStart < $1.plannedStart }
//                .map { .init(task: $0, start: $0.plannedStart, duration: $0.plannedDuration, source: .planned) }
//        case .rescheduled:
//            return plan.tasks
//                .filter { $0.scheduleStatus == .scheduled && $0.scheduledStart != nil && ($0.scheduledDuration ?? 0) > 0 }
//                .sorted { ($0.scheduledStart ?? .distantPast) < ($1.scheduledStart ?? .distantPast) }
//                .map { .init(task: $0, start: $0.scheduledStart!, duration: $0.scheduledDuration!, source: .rescheduled) }
//        }
//    }
//
//    var body: some View {
//        GeometryReader { geo in
//            let totalSeconds = max(60.0, plan.dayEnd.timeIntervalSince(plan.dayStart))
//            let pxPerSec = geo.size.height / totalSeconds
//
//            ScrollView {
//                ZStack(alignment: .topLeading) {
//                    // Hour grid
//                    TimeGrid(plan: plan, pxPerSec: pxPerSec)
//
//                    // Task blocks
//                    ForEach(blocks) { blk in
//                        TaskBlockView(block: blk, plan: plan, pxPerSec: pxPerSec)
//                    }
//                }
//                .frame(height: max(geo.size.height, CGFloat(totalSeconds) * pxPerSec))
//            }
//        }
//        .padding(.horizontal)
//    }
//}
//
//private struct TimeGrid: View {
//    let plan: DayPlan
//    let pxPerSec: CGFloat
//
//    var body: some View {
//        let cal = Calendar.current
//        let comps = cal.dateComponents([.hour], from: plan.dayStart, to: plan.dayEnd)
//        let hours = (0...(comps.hour ?? 0))
//        return VStack(spacing: 0) {
//            ForEach(hours, id: \.self) { i in
//                HStack {
//                    let tickDate = cal.date(byAdding: .hour, value: i, to: plan.dayStart)!
//                    Text(tickDate.formatted(date: .omitted, time: .shortened))
//                        .font(.caption2)
//                        .frame(width: 56, alignment: .leading)
//                        .foregroundStyle(.secondary)
//                    Rectangle()
//                        .fill(Color.secondary.opacity(0.15))
//                        .frame(height: 1)
//                }
//                .frame(height: 3600 * pxPerSec, alignment: .top)
//            }
//        }
//    }
//}
//
//struct TaskBlock: Identifiable {
//    enum Source { case planned, rescheduled }
//    let id = UUID()
//    let task: TaskItem
//    let start: Date
//    let duration: TimeInterval
//    let source: Source
//}
//
//private func offsetY(for date: Date, in plan: DayPlan, pxPerSec: CGFloat) -> CGFloat {
//    CGFloat(max(0, date.timeIntervalSince(plan.dayStart))) * pxPerSec
//}
//
//private func height(for duration: TimeInterval, pxPerSec: CGFloat) -> CGFloat {
//    max(36, CGFloat(duration) * pxPerSec) // min tap target
//}
//
//struct TaskBlockView: View {
//    @Environment(\.modelContext) private var context
//    let block: TaskBlock
//    let plan: DayPlan
//    let pxPerSec: CGFloat
//
//    @State private var showEditor = false
//    @State private var showDeleteAlert = false
//
//    var body: some View {
//        let y = offsetY(for: block.start, in: plan, pxPerSec: pxPerSec)
//        let h = height(for: block.duration, pxPerSec: pxPerSec)
//
//        let startStr = block.start.formatted(date: .omitted, time: .shortened)
//        let endStr = block.start.addingTimeInterval(block.duration).formatted(date: .omitted, time: .shortened)
//        let lengthMin = Int(round(block.duration / 60))
//
//        return VStack(alignment: .leading, spacing: 6) {
//            HStack(alignment: .firstTextBaseline) {
//                Text(block.task.name)
//                    .font(.subheadline.weight(.semibold))
//                    .lineLimit(1)
//                Spacer()
//                HStack(spacing: 8) {
//                    // Time lock
//                    Image(systemName: block.task.isTimeLocked ? "lock.fill" : "lock.open")
//                        .imageScale(.small)
//                        .foregroundStyle(block.task.isTimeLocked ? .red : .secondary)
//
//                    // Duration lock
//                    Image(systemName: block.task.duration.isLocked ? "lock.fill" : "lock.open")
//                        .imageScale(.small)
//                        .foregroundStyle(block.task.duration.isLocked ? .red : .secondary)
//                }
//            }
//            Text("\(startStr) – \(endStr) • \(lengthMin)m")
//                .font(.caption)
//                .foregroundStyle(.secondary)
//        }
//        .padding(10)
//        .background(
//            RoundedRectangle(cornerRadius: 12, style: .continuous)
//                .fill(block.source == .planned ? Color.blue.opacity(0.15) : Color.green.opacity(0.18))
//        )
//        .overlay(
//            RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary)
//        )
//        .frame(maxWidth: .infinity, alignment: .leading)
//        .position(x: UIScreen.main.bounds.width/2 - 24, y: y + h/2) // basic centering minus padding
//        .frame(height: h)
//        .contextMenu {
//            Button("Edit", systemImage: "pencil") { showEditor = true }
//            Button(role: .destructive) {
//                showDeleteAlert = true
//            } label: {
//                Label("Delete", systemImage: "trash")
//            }
//            Divider()
//            Button(block.task.isCompleted ? "Mark as Incomplete" : "Mark as Completed", systemImage: "checkmark.circle") {
//                block.task.isCompleted.toggle()
//                try? context.save()
//            }
//        }
//        .onTapGesture { showEditor = true }
//        .sheet(isPresented: $showEditor) {
//            TaskEditorView(plan: plan, task: block.task)
//        }
//        .alert("Delete Task?", isPresented: $showDeleteAlert) {
//            Button("Delete", role: .destructive) {
//                context.delete(block.task)
//                try? context.save()
//            }
//            Button("Cancel", role: .cancel) {}
//        } message: {
//            Text(block.task.name)
//        }
//    }
//}
