import SwiftUI

/// A day's gratitude list, folded under its goals. Open or closed is
/// remembered across days and launches.
struct GratitudeSection: View {
    @EnvironmentObject private var store: GoalsStore
    let day: String
    @AppStorage("gratitudeOpen") private var open = false

    var body: some View {
        let items = store.gratitude(on: day)
        Button {
            withAnimation(.snappy) { open.toggle() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: items.isEmpty ? "heart" : "heart.fill")
                    .font(.title3)
                    .foregroundStyle(Color.pink)
                    .frame(width: 24)
                Text("Gratitude")
                    .fontWeight(.medium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !items.isEmpty {
                    Text("\(items.count)")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(open ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "Shown" : "Hidden")
        .padding(.top, 18)
        .listRowSeparator(.hidden)

        if open {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                GratitudeRow(item: item, number: index + 1)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { store.deleteGratitude(item) } label: { Label("Delete", systemImage: "trash") }
                    }
                    .listRowSeparator(.hidden)
            }
            AddGratitudeRow(day: day, number: items.count + 1)
                .listRowSeparator(.hidden)
        }
    }
}

private struct GratitudeNumber: View {
    let number: Int
    var muted = false

    var body: some View {
        Text("\(number).")
            .monospacedDigit()
            .foregroundStyle(muted ? HierarchicalShapeStyle.tertiary : HierarchicalShapeStyle.secondary)
            .frame(minWidth: 24, alignment: .trailing)
    }
}

struct GratitudeRow: View {
    @EnvironmentObject private var store: GoalsStore
    let item: GratitudeItem
    let number: Int
    @State private var editing = false
    @State private var draft = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            GratitudeNumber(number: number)
            Text(item.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    draft = item.text
                    editing = true
                }
        }
        .padding(.vertical, 2)
        .alert("Edit", isPresented: $editing) {
            TextField("I\u{2019}m grateful for\u{2026}", text: $draft)
            Button("Save") {
                let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty && text != item.text { store.editGratitude(item, to: text) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct AddGratitudeRow: View {
    @EnvironmentObject private var store: GoalsStore
    let day: String
    let number: Int
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            GratitudeNumber(number: number, muted: true)
            EntryField(placeholder: "I\u{2019}m grateful for\u{2026}", text: $text, focused: $focused, onReturn: add)
        }
        .padding(.vertical, 2)
    }

    /// Return adds the line and keeps the keyboard up for the next one;
    /// Return on an empty line puts the keyboard away.
    private func add(_ value: String) {
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        guard !clean.isEmpty else {
            focused = false
            return
        }
        store.addGratitude(clean, on: day)
    }
}
