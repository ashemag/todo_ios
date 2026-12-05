import SwiftUI
import UIKit

struct Empty: Decodable {}

@MainActor
final class GoalsStore: ObservableObject {
    @Published var month: String = Days.month(of: Days.today)
    @Published var selectedDay: String = Days.today
    @Published var data: GoalsResponse?
    @Published var errorMessage: String?
    @Published var loading = false
    /// The first day the app was used; the template fills days from here on.
    @Published var startDay = Days.today

    private let api = APIClient.shared
    private var tempCounter = 0

    var categories: [GoalCategory] { data?.categories ?? [] }
    var template: [TemplateItem] { data?.template ?? [] }

    func isCustomOrder(_ list: String) -> Bool { data?.customOrders.contains(list) ?? false }

    /// The morning template as shown.
    var orderedTemplate: [TemplateItem] { orderItems(template, custom: isCustomOrder(templateList)) }

    func category(_ id: String?) -> GoalCategory? {
        guard let id else { return nil }
        return categories.first { $0.id == id }
    }

    /// A day as shown: completed goals first (collapsed), then open ones,
    /// each group by priority, or by hand once the day has been reordered.
    /// Missed goals are left out (see missedGoals).
    func goals(on day: String) -> [DailyGoal] {
        let ordered = orderItems((data?.goals ?? []).filter { $0.day == day && !$0.isMissed }, custom: isCustomOrder(day))
        return ordered.filter(\.isDone) + ordered.filter { !$0.isDone }
    }

    /// A day's missed goals, kept in their own collapsed group.
    func missedGoals(on day: String) -> [DailyGoal] {
        orderItems((data?.goals ?? []).filter { $0.day == day && $0.isMissed }, custom: isCustomOrder(day))
    }

    func progress(on day: String) -> (done: Int, total: Int) {
        let list = goals(on: day)
        return (list.filter(\.isDone).count, list.count)
    }

    // MARK: Loading

    func load() async {
        loading = data == nil
        defer { loading = false }
        do {
            startDay = await api.startDay
            let next = try await api.get("/goals/?month=\(month)", as: GoalsResponse.self)
            if next.month == month { data = next }
        } catch {
            handle(error)
        }
    }

    func showMonth(_ offset: Int) {
        month = Days.shift(month: month, by: offset)
        let today = Days.today
        selectedDay = Days.month(of: today) == month ? today : "\(month)-01"
        data = nil
        Task { await load() }
    }

    // MARK: Reopening

    /// The day the app was last in front, and when it went to the background.
    private var lastActiveDay = Days.today
    private var backgroundedAt: Date?

    func didEnterBackground() { backgroundedAt = Date() }

    /// Coming back on a new day, or after 10 minutes away, opens on today;
    /// a quick switch to another app keeps the day you were looking at.
    func didBecomeActive() {
        let away = backgroundedAt.map { Date().timeIntervalSince($0) } ?? 0
        backgroundedAt = nil
        let monthBefore = month
        if Days.today != lastActiveDay || away >= 10 * 60 { goToToday() }
        lastActiveDay = Days.today
        // goToToday loads when it changes the month; otherwise refresh here
        // to pick up a new day's template goals.
        if month == monthBefore { Task { await load() } }
    }

    func goToToday() {
        let today = Days.today
        if Days.month(of: today) != month {
            month = Days.month(of: today)
            data = nil
            Task { await load() }
        }
        selectedDay = today
    }

    private func handle(_ error: Error) {
        errorMessage = error.localizedDescription
    }

    /// Apply a change now; reload from storage if it doesn't save.
    private func run(_ apply: (inout GoalsResponse) -> Void, _ call: @escaping () async throws -> Void) {
        errorMessage = nil
        if var copy = data {
            apply(&copy)
            data = copy
        }
        Task {
            do { try await call() } catch {
                handle(error)
                await load()
            }
        }
    }

    private func tempID() -> String {
        tempCounter += 1
        return "temp-\(tempCounter)"
    }

    // MARK: Goals

    func addGoal(_ title: String, categoryId: String?, priority: Priority? = nil, on day: String) {
        let id = tempID()
        let goal = DailyGoal(id: id, day: day, title: title, categoryId: categoryId, priority: priority,
                             completedAt: nil, position: Int.max, templateItemId: nil)
        run({ $0.goals.append(goal) }) { [weak self, api] in
            let saved = try await api.send("/goals/", method: "POST",
                                                 body: ["day": day, "title": title, "categoryId": jsonValue(categoryId),
                                                        "priority": jsonValue(priority?.rawValue)],
                                                 as: DailyGoal.self)
            await MainActor.run {
                guard let self, var copy = self.data else { return }
                copy.goals = copy.goals.map { $0.id == id ? saved : $0 }
                self.data = copy
            }
        }
    }

    func toggle(_ goal: DailyGoal) {
        guard !goal.id.hasPrefix("temp-") else { return }
        let done = !goal.isDone
        if done { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        run({ data in
            if let i = data.goals.firstIndex(where: { $0.id == goal.id }) {
                data.goals[i].completedAt = done ? ISO8601DateFormatter().string(from: Date()) : nil
                if done { data.goals[i].missedAt = nil }
            }
        }) { [api] in
            try await api.send("/goals/\(goal.id)/", method: "PATCH", body: ["completed": done])
        }
    }

    /// Marks a goal missed (it leaves the day's list) or restores it.
    func setMissed(_ goal: DailyGoal, _ missed: Bool) {
        guard !goal.id.hasPrefix("temp-"), missed != goal.isMissed else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        run({ data in
            if let i = data.goals.firstIndex(where: { $0.id == goal.id }) {
                data.goals[i].missedAt = missed ? ISO8601DateFormatter().string(from: Date()) : nil
                if missed { data.goals[i].completedAt = nil }
            }
        }) { [api] in
            try await api.send("/goals/\(goal.id)/", method: "PATCH", body: ["missed": missed])
        }
    }

    func rename(_ goal: DailyGoal, to title: String) {
        guard !goal.id.hasPrefix("temp-") else { return }
        run({ data in
            if let i = data.goals.firstIndex(where: { $0.id == goal.id }) { data.goals[i].title = title }
        }) { [api] in
            try await api.send("/goals/\(goal.id)/", method: "PATCH", body: ["title": title])
        }
    }

    /// Saves an edited title and description (nil clears the description).
    func update(_ goal: DailyGoal, title: String, description: String?) {
        guard !goal.id.hasPrefix("temp-") else { return }
        var body: [String: Any] = [:]
        if title != goal.title { body["title"] = title }
        if description != goal.description { body["description"] = jsonValue(description) }
        guard !body.isEmpty else { return }
        let payload = body
        run({ data in
            if let i = data.goals.firstIndex(where: { $0.id == goal.id }) {
                data.goals[i].title = title
                data.goals[i].description = description
            }
        }) { [api] in
            try await api.send("/goals/\(goal.id)/", method: "PATCH", body: payload)
        }
    }

    func setCategory(_ goal: DailyGoal, _ categoryId: String?) {
        guard !goal.id.hasPrefix("temp-") else { return }
        run({ data in
            if let i = data.goals.firstIndex(where: { $0.id == goal.id }) { data.goals[i].categoryId = categoryId }
        }) { [api] in
            try await api.send("/goals/\(goal.id)/", method: "PATCH", body: ["categoryId": jsonValue(categoryId)])
        }
    }

    func setPriority(_ goal: DailyGoal, _ priority: Priority?) {
        guard !goal.id.hasPrefix("temp-") else { return }
        run({ data in
            if let i = data.goals.firstIndex(where: { $0.id == goal.id }) { data.goals[i].priority = priority }
        }) { [api] in
            try await api.send("/goals/\(goal.id)/", method: "PATCH", body: ["priority": jsonValue(priority?.rawValue)])
        }
    }

    /// Sends a goal to another day; it lands at the end of that day.
    func moveGoal(_ goal: DailyGoal, to day: String) {
        guard !goal.id.hasPrefix("temp-"), day != goal.day else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        run({ data in
            guard let i = data.goals.firstIndex(where: { $0.id == goal.id }) else { return }
            if Days.month(of: day) == data.month {
                let old = data.goals[i]
                data.goals[i] = DailyGoal(id: old.id, day: day, title: old.title, description: old.description,
                                          categoryId: old.categoryId,
                                          priority: old.priority, completedAt: old.completedAt,
                                          position: Int.max, templateItemId: nil)
            } else {
                data.goals.remove(at: i)
            }
        }) { [weak self, api] in
            let saved = try await api.send("/goals/\(goal.id)/", method: "PATCH", body: ["day": day], as: DailyGoal.self)
            await MainActor.run {
                guard let self, var copy = self.data,
                      let i = copy.goals.firstIndex(where: { $0.id == saved.id }) else { return }
                copy.goals[i] = saved
                self.data = copy
            }
        }
    }

    func delete(_ goal: DailyGoal) {
        guard !goal.id.hasPrefix("temp-") else { return }
        run({ $0.goals.removeAll { $0.id == goal.id } }) { [api] in
            try await api.send("/goals/\(goal.id)/", method: "DELETE")
        }
    }

    func missingTemplate(on day: String) -> [TemplateItem] {
        // Missed template goals still count as on the day.
        let have = Set((data?.goals ?? []).filter { $0.day == day }.compactMap(\.templateItemId))
        return template.filter { !have.contains($0.id) }
    }

    // MARK: Gratitude

    func gratitude(on day: String) -> [GratitudeItem] {
        (data?.gratitude ?? []).enumerated()
            .filter { $0.element.day == day }
            .sorted { ($0.element.position, $0.offset) < ($1.element.position, $1.offset) }
            .map(\.element)
    }

    func addGratitude(_ text: String, on day: String) {
        let id = tempID()
        let item = GratitudeItem(id: id, day: day, text: text, position: Int.max)
        run({ $0.gratitude.append(item) }) { [weak self, api] in
            let saved = try await api.send("/goals/gratitude/", method: "POST",
                                            body: ["day": day, "text": text], as: GratitudeItem.self)
            await MainActor.run {
                guard let self, var copy = self.data else { return }
                copy.gratitude = copy.gratitude.map { $0.id == id ? saved : $0 }
                self.data = copy
            }
        }
    }

    func editGratitude(_ item: GratitudeItem, to text: String) {
        guard !item.id.hasPrefix("temp-") else { return }
        run({ data in
            if let i = data.gratitude.firstIndex(where: { $0.id == item.id }) { data.gratitude[i].text = text }
        }) { [api] in
            try await api.send("/goals/gratitude/\(item.id)/", method: "PATCH", body: ["text": text])
        }
    }

    func deleteGratitude(_ item: GratitudeItem) {
        guard !item.id.hasPrefix("temp-") else { return }
        run({ $0.gratitude.removeAll { $0.id == item.id } }) { [api] in
            try await api.send("/goals/gratitude/\(item.id)/", method: "DELETE")
        }
    }

    func applyTemplate(on day: String) {
        run({ _ in }) { [weak self, api] in
            try await api.send("/goals/populate/", method: "POST", body: ["day": day])
            await self?.load()
        }
    }

    // MARK: Template (changes carry to today and upcoming days)

    func addTemplateItem(_ title: String, categoryId: String?, priority: Priority? = nil) {
        let id = tempID()
        let item = TemplateItem(id: id, title: title, categoryId: categoryId, priority: priority, position: Int.max)
        run({ $0.template.append(item) }) { [weak self, api] in
            try await api.send("/goals/template/", method: "POST",
                               body: ["title": title, "categoryId": jsonValue(categoryId),
                                      "priority": jsonValue(priority?.rawValue)])
            await self?.load()
        }
    }

    func updateTemplateItem(
        _ item: TemplateItem,
        title: String? = nil,
        description: String?? = nil,
        categoryId: String?? = nil,
        priority: Priority?? = nil
    ) {
        guard !item.id.hasPrefix("temp-") else { return }
        var body: [String: Any] = [:]
        if let title { body["title"] = title }
        if let description { body["description"] = jsonValue(description) }
        if let categoryId { body["categoryId"] = jsonValue(categoryId) }
        if let priority { body["priority"] = jsonValue(priority?.rawValue) }
        guard !body.isEmpty else { return }
        run({ data in
            if let i = data.template.firstIndex(where: { $0.id == item.id }) {
                if let title { data.template[i].title = title }
                if let description { data.template[i].description = description }
                if let categoryId { data.template[i].categoryId = categoryId }
                if let priority { data.template[i].priority = priority }
            }
        }) { [weak self, api] in
            try await api.send("/goals/template/\(item.id)/", method: "PATCH", body: body)
            await self?.load()
        }
    }

    func deleteTemplateItem(_ item: TemplateItem) {
        guard !item.id.hasPrefix("temp-") else { return }
        run({ $0.template.removeAll { $0.id == item.id } }) { [weak self, api] in
            try await api.send("/goals/template/\(item.id)/", method: "DELETE")
            await self?.load()
        }
    }

    // MARK: Order
    // Lists sort by priority until you drag something; then they keep your
    // order until "Sort by priority". Saves go out one at a time so quick
    // repeated moves land in the order they were made.

    private var orderQueue: Task<Void, Never>?

    private func saveOrder(method: String, body: [String: Any]) async throws {
        let previous = orderQueue
        let api = self.api
        let task = Task<Result<Void, Error>, Never> {
            await previous?.value
            do {
                try await api.send("/goals/order/", method: method, body: body)
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        orderQueue = Task { _ = await task.value }
        try await task.value.get()
    }

    /// Moves rows within one part of a list as shown, then saves the whole list's order.
    /// `ordered` is the full list as shown; `offset` is where the moved part starts in it.
    func move(in list: String, ordered: [String], offset: Int, count: Int, from source: IndexSet, to destination: Int) {
        guard !ordered.contains(where: { $0.hasPrefix("temp-") }) else { return }
        var part = Array(ordered[offset..<(offset + count)])
        part.move(fromOffsets: source, toOffset: destination)
        var ids = ordered
        ids.replaceSubrange(offset..<(offset + count), with: part)
        guard ids != ordered else { return }
        let positions = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        run({ data in
            if !data.customOrders.contains(list) { data.customOrders.append(list) }
            if list == templateList {
                for i in data.template.indices { if let p = positions[data.template[i].id] { data.template[i].position = p } }
            } else {
                for i in data.goals.indices { if let p = positions[data.goals[i].id] { data.goals[i].position = p } }
            }
        }) { [weak self] in
            try await self?.saveOrder(method: "PUT", body: ["list": list, "ids": ids])
        }
    }

    func sortByPriority(_ list: String) {
        run({ $0.customOrders.removeAll { $0 == list } }) { [weak self] in
            try await self?.saveOrder(method: "DELETE", body: ["list": list])
        }
    }

    // MARK: Categories

    func addCategory(_ name: String, color: String) {
        let id = tempID()
        run({ $0.categories.append(GoalCategory(id: id, name: name, color: color, position: Int.max)) }) { [weak self, api] in
            let saved = try await api.send("/goals/categories/", method: "POST",
                                                 body: ["name": name, "color": color], as: GoalCategory.self)
            await MainActor.run {
                guard let self, var copy = self.data else { return }
                copy.categories = copy.categories.map { $0.id == id ? saved : $0 }
                self.data = copy
            }
        }
    }

    func updateCategory(_ category: GoalCategory, name: String? = nil, color: String? = nil) {
        guard !category.id.hasPrefix("temp-") else { return }
        var body: [String: Any] = [:]
        if let name { body["name"] = name }
        if let color { body["color"] = color }
        run({ data in
            if let i = data.categories.firstIndex(where: { $0.id == category.id }) {
                if let name { data.categories[i].name = name }
                if let color { data.categories[i].color = color }
            }
        }) { [api] in
            try await api.send("/goals/categories/\(category.id)/", method: "PATCH", body: body)
        }
    }

    /// Goals keep their text and lose the tag.
    func deleteCategory(_ category: GoalCategory) {
        guard !category.id.hasPrefix("temp-") else { return }
        run({ data in
            data.categories.removeAll { $0.id == category.id }
            for i in data.goals.indices where data.goals[i].categoryId == category.id { data.goals[i].categoryId = nil }
            for i in data.template.indices where data.template[i].categoryId == category.id { data.template[i].categoryId = nil }
        }) { [api] in
            try await api.send("/goals/categories/\(category.id)/", method: "DELETE")
        }
    }
}
