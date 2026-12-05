import Foundation

enum APIError: LocalizedError {
    case notFound
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .notFound: return "That item no longer exists."
        case .invalid(let message): return message
        }
    }
}

/// Everything the app keeps, saved as one JSON file on the device.
private struct Database: Codable {
    var startDay: String
    var categories: [GoalCategory] = []
    var template: [TemplateItem] = []
    var goals: [DailyGoal] = []
    var gratitude: [GratitudeItem] = []
    /// Days the morning template has been copied into (each day once).
    var populatedDays: Set<String> = []
    /// Lists ordered by hand ("template" or a day): they sort by position alone.
    var customOrders: Set<String> = []
}

/// What a month looks like to the app (the shape GoalsResponse decodes).
private struct MonthPayload: Encodable {
    let month: String
    let categories: [GoalCategory]
    let template: [TemplateItem]
    let goals: [DailyGoal]
    let populatedDays: [String]
    let customOrders: [String]
    let gratitude: [GratitudeItem]
}

/// The app's storage. It answers the same small set of requests a server
/// would (`get` and `send` with a path, method and JSON body), but keeps all
/// data on the device, so the app works with no account and no network.
///
/// Rules it applies:
/// - Each day from the first launch on gets the morning template once; goals
///   deleted from a day stay deleted.
/// - A new template goal joins today and every upcoming day already filled.
///   Editing or deleting one updates today's and upcoming copies that aren't
///   done or missed; past days and completed or missed goals keep theirs.
/// - A goal is done or missed, never both: marking one clears the other, and
///   moving a goal to another day clears missed.
/// - Lists sort by priority until reordered by hand.
actor APIClient {
    static let shared = APIClient()

    private let url: URL
    private var db: Database
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()
    private let decoder = JSONDecoder()

    init(fileName: String = "goals.json") {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent(fileName)
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(Database.self, from: data) {
            db = saved
        } else {
            db = Database(startDay: Days.today)
        }
    }

    /// The first day the app was used: days before it are never filled.
    var startDay: String { db.startDay }

    // MARK: Requests

    func get<T: Decodable>(_ path: String, as type: T.Type) throws -> T {
        try decoder.decode(T.self, from: try handle(path, method: "GET", body: nil))
    }

    func send<T: Decodable>(_ path: String, method: String, body: [String: Any]? = nil, as type: T.Type) throws -> T {
        try decoder.decode(T.self, from: try handle(path, method: method, body: body))
    }

    func send(_ path: String, method: String, body: [String: Any]? = nil) throws {
        _ = try handle(path, method: method, body: body)
    }

    private func handle(_ path: String, method: String, body: [String: Any]?) throws -> Data {
        let components = URLComponents(string: path)
        let parts = (components?.path ?? path).split(separator: "/").map(String.init)
        let query = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        let body = body ?? [:]
        guard parts.first == "goals" else { throw APIError.notFound }
        let rest = Array(parts.dropFirst())

        let result: Encodable?
        switch (method, rest.first, rest.count) {
        case ("GET", nil, _):
            result = try month(query["month"] ?? Days.month(of: Days.today))
        case ("POST", nil, _):
            result = try addGoal(body)
        case ("PATCH", let id?, 1):
            result = try updateGoal(id, body)
        case ("DELETE", let id?, 1) where !["order"].contains(id):
            db.goals.removeAll { $0.id == id }
            result = nil
        case ("POST", "populate", _):
            applyTemplate(on: try parseDay(body["day"]))
            result = nil
        case (_, "gratitude", _):
            result = try gratitude(method, rest.dropFirst().first, body)
        case (_, "template", _):
            result = try template(method, rest.dropFirst().first, body)
        case (_, "categories", _):
            result = try categories(method, rest.dropFirst().first, body)
        case ("PUT", "order", _):
            try reorder(parseList(body["list"]), ids: body["ids"] as? [String] ?? [])
            result = nil
        case ("DELETE", "order", _):
            db.customOrders.remove(try parseList(body["list"]))
            result = nil
        default:
            throw APIError.notFound
        }

        if method != "GET" { save() }
        guard let result else { return Data("{}".utf8) }
        return try encoder.encode(result)
    }

    private func save() {
        guard let data = try? encoder.encode(db) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    // MARK: Months and days

    private func month(_ month: String) throws -> MonthPayload {
        let days = Days.days(inMonth: month)
        guard let first = days.first, let last = days.last else { throw APIError.invalid("Invalid month.") }
        var filled = false
        for day in days where day >= db.startDay && !db.populatedDays.contains(day) {
            applyTemplate(on: day)
            filled = true
        }
        if filled { save() }
        let inMonth = { (day: String) in day >= first && day <= last }
        return MonthPayload(
            month: month,
            categories: db.categories.sorted { $0.position < $1.position },
            template: db.template.sorted { $0.position < $1.position },
            goals: db.goals.filter { inMonth($0.day) }.sorted { ($0.day, $0.position) < ($1.day, $1.position) },
            populatedDays: db.populatedDays.filter(inMonth).sorted(),
            customOrders: db.customOrders.filter { $0 == templateList || inMonth($0) }.sorted(),
            gratitude: db.gratitude.filter { inMonth($0.day) }.sorted { ($0.day, $0.position) < ($1.day, $1.position) }
        )
    }

    /// Copies the template goals a day doesn't have yet, and marks it filled.
    private func applyTemplate(on day: String) {
        let have = Set(db.goals.filter { $0.day == day }.compactMap(\.templateItemId))
        var position = nextGoalPosition(on: day)
        for item in db.template.sorted(by: { $0.position < $1.position }) where !have.contains(item.id) {
            db.goals.append(DailyGoal(id: newID(), day: day, title: item.title, description: item.description,
                                      categoryId: item.categoryId, priority: item.priority, completedAt: nil,
                                      position: position, templateItemId: item.id))
            position += 1
        }
        db.populatedDays.insert(day)
    }

    private func nextGoalPosition(on day: String) -> Int {
        (db.goals.filter { $0.day == day }.map(\.position).max() ?? -1) + 1
    }

    // MARK: Goals

    private func addGoal(_ body: [String: Any]) throws -> DailyGoal {
        let day = try parseDay(body["day"])
        let goal = DailyGoal(id: newID(), day: day, title: try parseTitle(body["title"]),
                             description: try parseDescription(body["description"]),
                             categoryId: try parseCategoryId(body["categoryId"]), priority: try parsePriority(body["priority"]),
                             completedAt: nil, position: nextGoalPosition(on: day), templateItemId: nil)
        db.goals.append(goal)
        return goal
    }

    private func updateGoal(_ id: String, _ body: [String: Any]) throws -> DailyGoal {
        guard let i = db.goals.firstIndex(where: { $0.id == id }) else { throw APIError.notFound }
        var goal = db.goals[i]
        let completed = body["completed"] as? Bool
        let missed = body["missed"] as? Bool
        if completed == true && missed == true { throw APIError.invalid("A goal can\u{2019}t be done and missed.") }
        // Done and missed rule each other out: setting one clears the other.
        if let completed {
            goal.completedAt = completed ? ISO8601DateFormatter().string(from: Date()) : nil
            if completed { goal.missedAt = nil }
        }
        if let missed {
            goal.missedAt = missed ? ISO8601DateFormatter().string(from: Date()) : nil
            if missed { goal.completedAt = nil }
        }
        if body["title"] != nil { goal.title = try parseTitle(body["title"]) }
        if body.keys.contains("description") { goal.description = try parseDescription(body["description"]) }
        if body.keys.contains("categoryId") { goal.categoryId = try parseCategoryId(body["categoryId"]) }
        if body.keys.contains("priority") { goal.priority = try parsePriority(body["priority"]) }
        if body["day"] != nil {
            // Moved to another day: it goes to the end, stops following the
            // template and is no longer missed.
            let day = try parseDay(body["day"])
            goal = DailyGoal(id: goal.id, day: day, title: goal.title, description: goal.description,
                             categoryId: goal.categoryId, priority: goal.priority, completedAt: goal.completedAt,
                             position: nextGoalPosition(on: day), templateItemId: nil)
        }
        db.goals[i] = goal
        return goal
    }

    // MARK: Morning template

    private func template(_ method: String, _ id: String?, _ body: [String: Any]) throws -> TemplateItem? {
        let today = Days.today
        switch (method, id) {
        case ("POST", nil):
            let item = TemplateItem(id: newID(), title: try parseTitle(body["title"]),
                                    description: try parseDescription(body["description"]),
                                    categoryId: try parseCategoryId(body["categoryId"]), priority: try parsePriority(body["priority"]),
                                    position: (db.template.map(\.position).max() ?? -1) + 1)
            db.template.append(item)
            // Joins today and every upcoming day that's already filled.
            for day in db.populatedDays where day >= today
                && !db.goals.contains(where: { $0.day == day && $0.templateItemId == item.id }) {
                db.goals.append(DailyGoal(id: newID(), day: day, title: item.title, description: item.description,
                                          categoryId: item.categoryId, priority: item.priority, completedAt: nil,
                                          position: nextGoalPosition(on: day), templateItemId: item.id))
            }
            return item
        case ("PATCH", let id?):
            guard let i = db.template.firstIndex(where: { $0.id == id }) else { throw APIError.notFound }
            if body["title"] != nil { db.template[i].title = try parseTitle(body["title"]) }
            if body.keys.contains("description") { db.template[i].description = try parseDescription(body["description"]) }
            if body.keys.contains("categoryId") { db.template[i].categoryId = try parseCategoryId(body["categoryId"]) }
            if body.keys.contains("priority") { db.template[i].priority = try parsePriority(body["priority"]) }
            let item = db.template[i]
            // Today's and upcoming copies that aren't done or missed follow the template.
            for g in db.goals.indices where db.goals[g].templateItemId == id && db.goals[g].day >= today
                && !db.goals[g].isDone && !db.goals[g].isMissed {
                db.goals[g].title = item.title
                db.goals[g].description = item.description
                db.goals[g].categoryId = item.categoryId
                db.goals[g].priority = item.priority
            }
            return item
        case ("DELETE", let id?):
            db.goals.removeAll { $0.templateItemId == id && $0.day >= today && !$0.isDone && !$0.isMissed }
            for g in db.goals.indices where db.goals[g].templateItemId == id { db.goals[g].templateItemId = nil }
            db.template.removeAll { $0.id == id }
            return nil
        default:
            throw APIError.notFound
        }
    }

    // MARK: Order

    private func reorder(_ list: String, ids: [String]) {
        let positions = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        if list == templateList {
            for i in db.template.indices {
                db.template[i].position = positions[db.template[i].id] ?? ids.count + db.template[i].position
            }
        } else {
            for i in db.goals.indices where db.goals[i].day == list {
                db.goals[i].position = positions[db.goals[i].id] ?? ids.count + db.goals[i].position
            }
        }
        db.customOrders.insert(list)
    }

    // MARK: Gratitude

    private func gratitude(_ method: String, _ id: String?, _ body: [String: Any]) throws -> GratitudeItem? {
        switch (method, id) {
        case ("POST", nil):
            let day = try parseDay(body["day"])
            let item = GratitudeItem(id: newID(), day: day, text: try parseText(body["text"]),
                                     position: (db.gratitude.filter { $0.day == day }.map(\.position).max() ?? -1) + 1)
            db.gratitude.append(item)
            return item
        case ("PATCH", let id?):
            guard let i = db.gratitude.firstIndex(where: { $0.id == id }) else { throw APIError.notFound }
            db.gratitude[i].text = try parseText(body["text"])
            return db.gratitude[i]
        case ("DELETE", let id?):
            db.gratitude.removeAll { $0.id == id }
            return nil
        default:
            throw APIError.notFound
        }
    }

    // MARK: Categories

    private func categories(_ method: String, _ id: String?, _ body: [String: Any]) throws -> GoalCategory? {
        switch (method, id) {
        case ("POST", nil):
            let name = try parseTitle(body["name"], limit: 40)
            if db.categories.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                throw APIError.invalid("There's already a category with that name.")
            }
            let category = GoalCategory(id: newID(), name: name, color: try parseColor(body["color"]),
                                        position: (db.categories.map(\.position).max() ?? -1) + 1)
            db.categories.append(category)
            return category
        case ("PATCH", let id?):
            guard let i = db.categories.firstIndex(where: { $0.id == id }) else { throw APIError.notFound }
            if body["name"] != nil { db.categories[i].name = try parseTitle(body["name"], limit: 40) }
            if body["color"] != nil { db.categories[i].color = try parseColor(body["color"]) }
            return db.categories[i]
        case ("DELETE", let id?):
            // Goals keep their text and lose the tag.
            db.categories.removeAll { $0.id == id }
            for g in db.goals.indices where db.goals[g].categoryId == id { db.goals[g].categoryId = nil }
            for t in db.template.indices where db.template[t].categoryId == id { db.template[t].categoryId = nil }
            return nil
        default:
            throw APIError.notFound
        }
    }

    // MARK: Input

    private func newID() -> String { UUID().uuidString.lowercased() }

    private func parseDay(_ value: Any?) throws -> String {
        guard let day = value as? String, Days.formatter.date(from: day) != nil, day.count == 10 else {
            throw APIError.invalid("Invalid day.")
        }
        return day
    }

    private func parseList(_ value: Any?) throws -> String {
        guard let list = value as? String else { throw APIError.invalid("Invalid list.") }
        if list == templateList { return list }
        return try parseDay(list)
    }

    private func clean(_ value: Any?, limit: Int) -> String {
        let text = (value as? String ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(text.prefix(limit))
    }

    private func parseTitle(_ value: Any?, limit: Int = 200) throws -> String {
        let title = clean(value, limit: limit)
        guard !title.isEmpty else { throw APIError.invalid("Write something first.") }
        return title
    }

    private func parseText(_ value: Any?) throws -> String { try parseTitle(value, limit: 300) }

    /// Up to 2,000 characters, keeping line breaks; trims the ends and
    /// collapses runs of blank lines. Empty or null means no description.
    private func parseDescription(_ value: Any?) throws -> String? {
        guard let value, !(value is NSNull) else { return nil }
        guard let text = value as? String else { throw APIError.invalid("Invalid description.") }
        var clean = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { (line: String) -> String in
                var line = line
                while let last = line.last, last.isWhitespace { line.removeLast() }
                return line
            }
            .joined(separator: "\n")
        while clean.contains("\n\n\n") { clean = clean.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        clean = String(clean.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        return clean.isEmpty ? nil : clean
    }

    private func parseCategoryId(_ value: Any?) throws -> String? {
        guard let id = value as? String else { return nil }
        guard db.categories.contains(where: { $0.id == id }) else { throw APIError.invalid("That category no longer exists.") }
        return id
    }

    private func parsePriority(_ value: Any?) throws -> Priority? {
        guard let raw = value as? String else { return nil }
        guard let priority = Priority(rawValue: raw) else { throw APIError.invalid("Invalid priority.") }
        return priority
    }

    private func parseColor(_ value: Any?) throws -> String {
        guard let color = value as? String, CategoryPalette.keys.contains(color) else {
            throw APIError.invalid("Invalid color.")
        }
        return color
    }
}

/// JSON null for clearing a value.
func jsonValue(_ value: String?) -> Any { value ?? NSNull() }
