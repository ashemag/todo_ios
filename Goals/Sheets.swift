import SwiftUI

struct TemplateSheet: View {
    @EnvironmentObject private var store: GoalsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                let items = store.orderedTemplate
                Section {
                    ForEach(items) { item in
                        TemplateRow(item: item)
                    }
                    .onDelete { offsets in
                        for item in offsets.map({ items[$0] }) { store.deleteTemplateItem(item) }
                    }
                    .onMove {
                        store.move(in: templateList, ordered: items.map(\.id), offset: 0, count: items.count, from: $0, to: $1)
                    }
                    AddGoalRow(day: Days.today, placeholder: "Add a morning goal") { title, categoryId, priority in
                        store.addTemplateItem(title, categoryId: categoryId, priority: priority)
                    }
                } header: {
                    if store.isCustomOrder(templateList) && items.count > 1 {
                        SortByPriorityButton { withAnimation(.snappy) { store.sortByPriority(templateList) } }
                            .textCase(nil)
                    }
                } footer: {
                    Text("On every day from your first day on. Changes update today and upcoming days; past days and completed goals keep theirs. Long-press a goal to drag it.")
                }
            }
            .navigationTitle("Morning template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

struct TemplateRow: View {
    @EnvironmentObject private var store: GoalsStore
    let item: TemplateItem
    @State private var editing = false
    @State private var draft = ""

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(Color.secondary.opacity(0.5)).frame(width: 6, height: 6).frame(width: 22)
            Text(item.title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    draft = item.title
                    editing = true
                }
            PriorityMenu(selected: item.priority) { store.updateTemplateItem(item, priority: .some($0)) }
            CategoryMenu(selected: item.categoryId) { store.updateTemplateItem(item, categoryId: .some($0)) }
        }
        .alert("Edit morning goal", isPresented: $editing) {
            TextField("Goal", text: $draft)
            Button("Save") {
                let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty && title != item.title { store.updateTemplateItem(item, title: title) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct CategoriesSheet: View {
    @EnvironmentObject private var store: GoalsStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var color = "green"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.categories) { category in
                        CategoryRow(category: category)
                    }
                    .onDelete { offsets in
                        let items = offsets.map { store.categories[$0] }
                        for item in items { store.deleteCategory(item) }
                    }
                    HStack(spacing: 12) {
                        ColorMenu(selected: color) { color = $0 }
                        TextField("New category", text: $name)
                            .submitLabel(.done)
                            .onSubmit(add)
                        Button("Add", action: add)
                            .font(.subheadline.weight(.semibold))
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } footer: {
                    Text("Swipe to delete. Goals keep their text and lose the tag.")
                }
            }
            .navigationTitle("Categories")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func add() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        store.addCategory(String(clean.prefix(40)), color: color)
        name = ""
        let next = (CategoryPalette.keys.firstIndex(of: color) ?? 0) + 1
        color = CategoryPalette.keys[next % CategoryPalette.keys.count]
    }
}

struct CategoryRow: View {
    @EnvironmentObject private var store: GoalsStore
    let category: GoalCategory
    @State private var draft = ""

    var body: some View {
        HStack(spacing: 12) {
            ColorMenu(selected: category.color) { store.updateCategory(category, color: $0) }
            TextField("Name", text: $draft)
                .submitLabel(.done)
                .onSubmit(commit)
            let count = (store.data?.goals ?? []).filter { $0.categoryId == category.id }.count
            Text("\(count)")
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
        .onAppear { draft = category.name }
        .onChange(of: category.name) { _, value in draft = value }
    }

    private func commit() {
        let clean = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { draft = category.name } else if clean != category.name {
            store.updateCategory(category, name: String(clean.prefix(40)))
        }
    }
}

struct ColorMenu: View {
    let selected: String
    let onChange: (String) -> Void

    var body: some View {
        Menu {
            ForEach(CategoryPalette.keys, id: \.self) { key in
                Button {
                    onChange(key)
                } label: {
                    Label {
                        Text(CategoryPalette.label(key))
                    } icon: {
                        Image(systemName: key == selected ? "checkmark.circle.fill" : "circle.fill")
                    }
                }
                .tint(CategoryPalette.color(key))
            }
        } label: {
            Circle()
                .fill(CategoryPalette.color(selected))
                .frame(width: 14, height: 14)
                .frame(width: 22, height: 22)
        }
        .accessibilityLabel("Color: \(CategoryPalette.label(selected))")
    }
}

/// Sends a goal to any day.
struct MoveDaySheet: View {
    @EnvironmentObject private var store: GoalsStore
    @Environment(\.dismiss) private var dismiss
    let goal: DailyGoal
    @State private var date: Date

    init(goal: DailyGoal) {
        self.goal = goal
        _date = State(initialValue: Days.date(Days.shift(day: goal.day, by: 1)))
    }

    private var day: String { Days.formatter.string(from: date) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                Text(goal.title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.horizontal, 20)
                DatePicker("Day", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding(.horizontal, 12)
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
            .navigationTitle("Move to \(Days.relativeName(day))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Move") {
                        withAnimation(.snappy) { store.moveGoal(goal, to: day) }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(day == goal.day)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
