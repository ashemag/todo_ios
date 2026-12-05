import SwiftUI

struct GoalCategory: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var color: String
    var position: Int
}

/// Highest first: the order lists sort in.
enum Priority: String, Codable, CaseIterable, Hashable {
    case high, medium, low

    var rank: Int {
        switch self {
        case .high: return 3
        case .medium: return 2
        case .low: return 1
        }
    }

    var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// Red, amber and sky.
    var color: Color {
        switch self {
        case .high: return Color(red: 0.94, green: 0.27, blue: 0.27)
        case .medium: return Color(red: 0.96, green: 0.62, blue: 0.04)
        case .low: return Color(red: 0.05, green: 0.65, blue: 0.91)
        }
    }
}

func priorityRank(_ priority: Priority?) -> Int { priority?.rank ?? 0 }

/// Anything a list can order: goals and template goals.
protocol Orderable {
    var priority: Priority? { get }
    var position: Int { get }
}

/// A list in display order: high, medium, low, none, then position;
/// position alone once the list has been reordered by hand.
func orderItems<T: Orderable>(_ items: [T], custom: Bool) -> [T] {
    items.enumerated().sorted { a, b in
        if !custom {
            let ra = priorityRank(a.element.priority), rb = priorityRank(b.element.priority)
            if ra != rb { return ra > rb }
        }
        if a.element.position != b.element.position { return a.element.position < b.element.position }
        return a.offset < b.offset
    }.map(\.element)
}

/// The key for the template in custom orders; days use their date.
let templateList = "template"

struct TemplateItem: Codable, Identifiable, Hashable, Orderable {
    let id: String
    var title: String
    /// Optional details; lists show the first line.
    var description: String? = nil
    var categoryId: String?
    var priority: Priority?
    var position: Int
}

struct DailyGoal: Codable, Identifiable, Hashable, Orderable {
    let id: String
    /// yyyy-MM-dd
    let day: String
    var title: String
    /// Optional details; lists show the first line.
    var description: String? = nil
    var categoryId: String?
    /// Unset until you pick one.
    var priority: Priority?
    var completedAt: String?
    /// Set when marked missed: the goal leaves the day's list and its progress.
    var missedAt: String? = nil
    var position: Int
    var templateItemId: String?

    var isDone: Bool { completedAt != nil }
    var isMissed: Bool { missedAt != nil }
}

/// The first line of a description for a list row, with "…" when there's more.
func descriptionPreview(_ text: String?) -> String? {
    let lines = (text ?? "")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
    guard let first = lines.first else { return nil }
    return lines.count > 1 ? first + " …" : first
}

/// One line of a day's gratitude list.
struct GratitudeItem: Codable, Identifiable, Hashable {
    let id: String
    /// yyyy-MM-dd
    let day: String
    var text: String
    var position: Int
}

struct GoalsResponse: Codable {
    let month: String
    var categories: [GoalCategory]
    var template: [TemplateItem]
    var goals: [DailyGoal]
    var populatedDays: [String]
    /// Lists reordered by hand ("template" or yyyy-MM-dd): they sort by
    /// position alone; every other list sorts by priority first.
    var customOrders: [String]
    /// Each day's gratitude list, in the order written.
    var gratitude: [GratitudeItem]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        month = try c.decode(String.self, forKey: .month)
        categories = try c.decode([GoalCategory].self, forKey: .categories)
        template = try c.decode([TemplateItem].self, forKey: .template)
        goals = try c.decode([DailyGoal].self, forKey: .goals)
        populatedDays = try c.decodeIfPresent([String].self, forKey: .populatedDays) ?? []
        customOrders = try c.decodeIfPresent([String].self, forKey: .customOrders) ?? []
        gratitude = try c.decodeIfPresent([GratitudeItem].self, forKey: .gratitude) ?? []
    }
}

/// The nine category colors.
enum CategoryPalette {
    static let keys = ["zinc", "red", "orange", "amber", "green", "teal", "blue", "violet", "pink"]

    static func color(_ key: String) -> Color {
        switch key {
        case "red": return Color(red: 0.94, green: 0.27, blue: 0.27)
        case "orange": return Color(red: 0.98, green: 0.45, blue: 0.09)
        case "amber": return Color(red: 0.96, green: 0.62, blue: 0.04)
        case "green": return Color(red: 0.06, green: 0.73, blue: 0.51)
        case "teal": return Color(red: 0.08, green: 0.72, blue: 0.65)
        case "blue": return Color(red: 0.23, green: 0.51, blue: 0.96)
        case "violet": return Color(red: 0.55, green: 0.36, blue: 0.96)
        case "pink": return Color(red: 0.93, green: 0.28, blue: 0.60)
        default: return Color(red: 0.63, green: 0.63, blue: 0.67)
        }
    }

    static func label(_ key: String) -> String {
        switch key {
        case "zinc": return "Gray"
        default: return key.prefix(1).uppercased() + key.dropFirst()
        }
    }
}

/// Days as yyyy-MM-dd in the phone's own calendar.
enum Days {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static var today: String { formatter.string(from: Date()) }

    static func date(_ day: String) -> Date { formatter.date(from: day) ?? Date() }

    static func month(of day: String) -> String { String(day.prefix(7)) }

    static func days(inMonth month: String) -> [String] {
        let calendar = Calendar(identifier: .gregorian)
        guard let first = formatter.date(from: "\(month)-01"),
              let range = calendar.range(of: .day, in: .month, for: first) else { return [] }
        return range.map { String(format: "%@-%02d", month, $0) }
    }

    static func shift(month: String, by offset: Int) -> String {
        let calendar = Calendar(identifier: .gregorian)
        guard let first = formatter.date(from: "\(month)-01"),
              let moved = calendar.date(byAdding: .month, value: offset, to: first) else { return month }
        return String(formatter.string(from: moved).prefix(7))
    }

    static func shift(day: String, by offset: Int) -> String {
        let calendar = Calendar(identifier: .gregorian)
        guard let moved = calendar.date(byAdding: .day, value: offset, to: date(day)) else { return day }
        return formatter.string(from: moved)
    }

    /// "Today", "Tomorrow", or a short weekday and date.
    static func relativeName(_ day: String) -> String {
        if day == today { return "Today" }
        if day == shift(day: today, by: 1) { return "Tomorrow" }
        return date(day).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    static func title(_ day: String) -> String {
        date(day).formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    static func monthTitle(_ month: String) -> String {
        date("\(month)-01").formatted(.dateTime.month(.wide).year())
    }

    static func weekdayLetter(_ day: String) -> String {
        String(date(day).formatted(.dateTime.weekday(.narrow)))
    }
}
