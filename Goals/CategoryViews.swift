import SwiftUI

struct CategoryTag: View {
    let category: GoalCategory

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(CategoryPalette.color(category.color)).frame(width: 6, height: 6)
            Text(category.name).lineLimit(1)
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(CategoryPalette.color(category.color))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(CategoryPalette.color(category.color).opacity(0.12), in: Capsule())
    }
}

/// The tag on a goal; tap to change or clear it.
struct CategoryMenu: View {
    @EnvironmentObject private var store: GoalsStore
    let selected: String?
    var showsEmpty = true
    let onChange: (String?) -> Void

    var body: some View {
        Menu {
            ForEach(store.categories) { category in
                Button {
                    onChange(category.id)
                } label: {
                    if category.id == selected {
                        Label(category.name, systemImage: "checkmark")
                    } else {
                        Text(category.name)
                    }
                }
            }
            if selected != nil {
                Divider()
                Button("No category", role: .destructive) { onChange(nil) }
            }
            if store.categories.isEmpty {
                Text("Add categories from the ••• menu")
            }
        } label: {
            if let category = store.category(selected) {
                CategoryTag(category: category)
            } else if showsEmpty {
                Image(systemName: "tag")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(6)
            }
        }
    }
}

/// Three bars rising left to right, filled one, two or three for low,
/// medium or high; all muted when unset.
struct PriorityIcon: View {
    let priority: Priority?
    var size: CGFloat = 14

    var body: some View {
        let filled = priority?.rank ?? 0
        let width = size * 0.18
        HStack(alignment: .bottom, spacing: size * 0.14) {
            ForEach(1...3, id: \.self) { bar in
                Capsule()
                    .fill(bar <= filled ? (priority?.color ?? .secondary) : Color.secondary.opacity(0.28))
                    .frame(width: width, height: size * (0.34 + 0.33 * CGFloat(bar - 1)))
            }
        }
        .frame(width: size, height: size, alignment: .bottom)
    }
}

/// The priority on a goal; tap to set, change or clear it.
struct PriorityMenu: View {
    let selected: Priority?
    let onChange: (Priority?) -> Void

    var body: some View {
        Menu {
            Section("Priority") {
                ForEach(Priority.allCases, id: \.self) { priority in
                    Button {
                        onChange(priority)
                    } label: {
                        if priority == selected {
                            Label(priority.label, systemImage: "checkmark")
                        } else {
                            Text(priority.label)
                        }
                    }
                }
            }
            if selected != nil {
                Button("No priority", role: .destructive) { onChange(nil) }
            }
        } label: {
            PriorityIcon(priority: selected)
                .opacity(selected == nil ? 0.7 : 1)
                .padding(6)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(selected.map { "Priority: \($0.label)" } ?? "Set a priority")
    }
}

/// Shown once a list has been reordered by hand: puts it back in priority order.
struct SortByPriorityButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                PriorityIcon(priority: .high, size: 11)
                Text("Sort by priority")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
    }
}
