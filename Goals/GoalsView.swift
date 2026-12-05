import SwiftUI
import UIKit

struct GoalsView: View {
    @EnvironmentObject private var store: GoalsStore
    @State private var showTemplate = false
    @State private var showCategories = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                DayStrip()
                    .padding(.vertical, 8)
                Divider().opacity(0.6)
                if store.data == nil {
                    Spacer()
                    if store.loading { ProgressView() }
                    Spacer()
                } else {
                    DayList()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { store.showMonth(-1) } label: { Image(systemName: "chevron.left") }
                }
                ToolbarItem(placement: .principal) {
                    Button(Days.monthTitle(store.month)) { store.goToToday() }
                        .font(.headline)
                        .buttonStyle(.plain)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { store.showMonth(1) } label: { Image(systemName: "chevron.right") }
                    Menu {
                        Button { store.goToToday() } label: { Label("Today", systemImage: "calendar") }
                        Button { showTemplate = true } label: { Label("Morning template", systemImage: "sun.max") }
                        Button { showCategories = true } label: { Label("Categories", systemImage: "tag") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showTemplate) { TemplateSheet().environmentObject(store) }
            .sheet(isPresented: $showCategories) { CategoriesSheet().environmentObject(store) }
            .overlay(alignment: .bottom) {
                if let error = store.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.red.opacity(0.9), in: Capsule())
                        .padding(.bottom, 12)
                        .onTapGesture { store.errorMessage = nil }
                        .task {
                            try? await Task.sleep(nanoseconds: 4_000_000_000)
                            store.errorMessage = nil
                        }
                }
            }
        }
    }
}

/// The month's days as a scrolling strip, each with its progress.
struct DayStrip: View {
    @EnvironmentObject private var store: GoalsStore

    var body: some View {
        let days = Days.days(inMonth: store.month)
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(days, id: \.self) { day in
                        DayChip(day: day)
                            .id(day)
                            .onTapGesture {
                                withAnimation(.snappy) { store.selectedDay = day }
                            }
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 70)
            .onAppear { proxy.scrollTo(store.selectedDay, anchor: .center) }
            .onChange(of: store.selectedDay) { _, day in
                withAnimation(.snappy) { proxy.scrollTo(day, anchor: .center) }
            }
            .onChange(of: store.month) { _, _ in
                proxy.scrollTo(store.selectedDay, anchor: .center)
            }
        }
    }
}

struct DayChip: View {
    @EnvironmentObject private var store: GoalsStore
    let day: String

    var body: some View {
        let selected = day == store.selectedDay
        let isToday = day == Days.today
        let progress = store.progress(on: day)
        let background = Color(uiColor: .systemBackground)
        VStack(spacing: 4) {
            Text(Days.weekdayLetter(day))
                .font(.caption2.weight(.medium))
                .foregroundStyle(selected ? background.opacity(0.7) : Color.secondary)
            Text(String(Int(day.suffix(2)) ?? 0))
                .font(.system(.callout, design: .rounded).weight(isToday ? .bold : .medium))
                .monospacedDigit()
            Group {
                if progress.total > 0 && progress.done == progress.total {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .heavy))
                        .foregroundStyle(Color.green)
                } else if progress.total > 0 {
                    ZStack(alignment: .leading) {
                        Capsule().fill(selected ? background.opacity(0.3) : Color.secondary.opacity(0.2))
                        Capsule()
                            .fill(selected ? background : Color.secondary)
                            .frame(width: 14 * CGFloat(progress.done) / CGFloat(max(progress.total, 1)))
                    }
                    .frame(width: 14, height: 2)
                } else {
                    Color.clear
                }
            }
            .frame(height: 8)
        }
        .frame(width: 42, height: 62)
        .foregroundStyle(selected ? background : Color.primary)
        .background(selected ? Color.primary : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            if isToday && !selected {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Days.title(day)), \(progress.done) of \(progress.total) done")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The selected day's checklist.
struct DayList: View {
    @EnvironmentObject private var store: GoalsStore
    /// Completed goals start collapsed.
    @State private var showDone = false
    /// Missed goals start collapsed too, at the top of the day.
    @State private var showMissed = false
    /// The goal being sent to a day picked from the calendar.
    @State private var moving: DailyGoal?

    var body: some View {
        let day = store.selectedDay
        let goals = store.goals(on: day)
        let ids = goals.map(\.id)
        let done = goals.filter(\.isDone)
        let open = goals.filter { !$0.isDone }
        let missed = store.missedGoals(on: day)
        let progress = store.progress(on: day)
        let missing = store.missingTemplate(on: day)
        List {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(Days.title(day)).font(.title3.weight(.semibold))
                    if day == Days.today {
                        Text("Today")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.primary, in: Capsule())
                            .foregroundStyle(Color(uiColor: .systemBackground))
                    }
                }
                HStack(spacing: 14) {
                    Text(goals.isEmpty ? "No goals yet" : "\(progress.done) of \(progress.total) done")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if store.isCustomOrder(day) && goals.count > 1 {
                        SortByPriorityButton { withAnimation(.snappy) { store.sortByPriority(day) } }
                    }
                }
                if progress.total > 0 {
                    ProgressView(value: Double(progress.done), total: Double(progress.total))
                        .tint(.primary)
                        .animation(.easeOut, value: progress.done)
                }
            }
            .padding(.vertical, 8)
            .listRowSeparator(.hidden)

            // Missed goals sit at the top, collapsed.
            if !missed.isEmpty {
                Button {
                    withAnimation(.snappy) { showMissed.toggle() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "slash.circle")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Text("\(missed.count) missed")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(showMissed ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(showMissed ? "Shown" : "Hidden")
                .listRowSeparator(.hidden)

                if showMissed {
                    ForEach(missed) { goal in
                        GoalRowView(goal: goal)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { store.delete(goal) } label: { Label("Delete", systemImage: "trash") }
                                Button {
                                    withAnimation(.snappy) { store.setMissed(goal, false) }
                                } label: {
                                    Label("Restore", systemImage: "arrow.uturn.backward")
                                }
                                .tint(.gray)
                            }
                            .listRowSeparator(.hidden)
                    }
                }
            }

            if !done.isEmpty {
                Button {
                    withAnimation(.snappy) { showDone.toggle() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Color.primary)
                        Text("\(done.count) completed")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(showDone ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(showDone ? "Shown" : "Hidden")
                .listRowSeparator(.hidden)

                if showDone {
                    ForEach(done) { goal in
                        row(goal)
                    }
                    .onMove { store.move(in: day, ordered: ids, offset: 0, count: done.count, from: $0, to: $1) }
                }
            }

            // Long-press a goal and drag to reorder it.
            ForEach(open) { goal in
                row(goal)
            }
            .onMove { store.move(in: day, ordered: ids, offset: done.count, count: open.count, from: $0, to: $1) }

            AddGoalRow(day: day)
                .listRowSeparator(.hidden)

            if !missing.isEmpty && day >= store.startDay {
                Button {
                    store.applyTemplate(on: day)
                } label: {
                    Label("Add \(missing.count) template \(missing.count == 1 ? "goal" : "goals")", systemImage: "sun.max")
                        .font(.footnote)
                }
                .foregroundStyle(.secondary)
                .listRowSeparator(.hidden)
            }

            GratitudeSection(day: day)
        }
        .listStyle(.plain)
        .refreshable { await store.load() }
        .keyboardDismissable()
        .animation(.default, value: goals)
        .sheet(item: $moving) { goal in
            MoveDaySheet(goal: goal).environmentObject(store)
        }
    }

    private func row(_ goal: DailyGoal) -> some View {
        let next = Days.shift(day: goal.day, by: 1)
        return GoalRowView(goal: goal)
            // Swipe right: a full swipe sends the goal to the next day.
            // Morning-template goals stay put: every day already has its own.
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if goal.templateItemId == nil {
                    Button {
                        withAnimation(.snappy) { store.moveGoal(goal, to: next) }
                    } label: {
                        Label(Days.relativeName(next), systemImage: "arrow.turn.down.right")
                    }
                    .tint(.indigo)
                    Button {
                        moving = goal
                    } label: {
                        Label("Pick day", systemImage: "calendar")
                    }
                    .tint(.gray)
                }
            }
            // Swipe left: delete, or mark missed (it moves to the missed group).
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) { store.delete(goal) } label: { Label("Delete", systemImage: "trash") }
                if !goal.isDone {
                    Button {
                        withAnimation(.snappy) { store.setMissed(goal, true) }
                    } label: {
                        Label("Missed", systemImage: "slash.circle")
                    }
                    .tint(.orange)
                }
            }
            .listRowSeparator(.hidden)
    }
}

struct GoalRowView: View {
    @EnvironmentObject private var store: GoalsStore
    let goal: DailyGoal
    @State private var editing = false

    var body: some View {
        HStack(spacing: 12) {
            if goal.isMissed {
                // Missed: tap the icon to restore it to the day.
                Button {
                    withAnimation(.snappy) { store.setMissed(goal, false) }
                } label: {
                    Image(systemName: "slash.circle")
                        .font(.title3)
                        .foregroundStyle(Color.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Restore")
            } else {
                Button {
                    withAnimation(.snappy) { store.toggle(goal) }
                } label: {
                    Image(systemName: goal.isDone ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(goal.isDone ? Color.primary : Color.secondary.opacity(0.5))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(goal.isDone ? "Mark not done" : "Mark done")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(goal.title)
                    .strikethrough(goal.isDone, color: .secondary)
                    .foregroundStyle(goal.isDone || goal.isMissed ? Color.secondary : Color.primary)
                if let preview = descriptionPreview(goal.description) {
                    Text(preview)
                        .font(.footnote)
                        .foregroundStyle(goal.isDone ? HierarchicalShapeStyle.tertiary : HierarchicalShapeStyle.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { editing = true }

            PriorityMenu(selected: goal.priority) { store.setPriority(goal, $0) }
            CategoryMenu(selected: goal.categoryId) { store.setCategory(goal, $0) }
        }
        .padding(.vertical, 2)
        .sheet(isPresented: $editing) {
            GoalEditSheet(heading: "Goal", title: goal.title, details: goal.description) { title, details in
                store.update(goal, title: title, description: details)
            }
        }
    }
}

struct AddGoalRow: View {
    @EnvironmentObject private var store: GoalsStore
    let day: String
    var placeholder = "Add a goal"
    var onAdd: ((String, String?, Priority?) -> Void)? = nil
    @State private var title = ""
    @State private var categoryId: String?
    @State private var priority: Priority?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle")
                .font(.title3)
                .foregroundStyle(Color.secondary.opacity(0.5))
            EntryField(placeholder: placeholder, text: $title, focused: $focused, onReturn: add)
            PriorityMenu(selected: priority) { priority = $0 }
            CategoryMenu(selected: categoryId) { categoryId = $0 }
        }
        .padding(.vertical, 2)
    }

    /// Return adds the goal and keeps the keyboard up for the next one;
    /// Return on an empty field puts the keyboard away.
    private func add(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        title = ""
        guard !clean.isEmpty else {
            focused = false
            return
        }
        if let onAdd { onAdd(clean, categoryId, priority) } else {
            store.addGoal(clean, categoryId: categoryId, priority: priority, on: day)
        }
        priority = nil
    }
}

/// A one-line entry field whose Return key adds what's typed without
/// dropping the keyboard. A standard TextField ends editing on Return, so
/// refocusing it after each add made the keyboard fall and pop back up. A
/// vertical TextField keeps focus on Return; the newline is taken back out
/// here and handed to `onReturn` with the text typed so far.
struct EntryField: View {
    let placeholder: String
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    let onReturn: (String) -> Void

    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .lineLimit(1...4)
            .focused(focused)
            .onChange(of: text) { _, value in
                guard value.contains("\n") else { return }
                onReturn(value.replacingOccurrences(of: "\n", with: ""))
            }
    }
}

/// Puts the keyboard away from wherever it is.
@MainActor func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

extension View {
    /// Dragging the list down lowers the keyboard, and a key above the
    /// keyboard puts it away.
    func keyboardDismissable() -> some View {
        scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button { hideKeyboard() } label: {
                        Image(systemName: "keyboard.chevron.compact.down")
                    }
                    .accessibilityLabel("Hide keyboard")
                }
            }
    }
}
