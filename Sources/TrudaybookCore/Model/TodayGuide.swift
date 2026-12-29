import Foundation

/// Предложение подключения занимает первый день целиком. Даже если его
/// закрыли или закончили настройку, на том же месте не появляется совет.
public struct TodayGuide: Codable, Equatable {
    public enum Setup { case mail, phone, both }
    public enum Tip: String, CaseIterable {
        case search, ai, shortcuts, mcp, appearance, capture, calendar, notes
    }

    public var tipsEnabled = true
    private var firstDay: Date?
    private var offersSetup: Bool
    private var lastTipDate: Date?
    private var lastTipID: String?

    /// У действующих пользователей при обновлении день знакомства уже прошёл.
    public init(newUser: Bool = false) {
        offersSetup = newUser
    }

    public func setup(now: Date, calendar: Calendar, hasMail: Bool, hasPhone: Bool) -> Setup? {
        guard offersSetup, let firstDay, calendar.isDate(firstDay, inSameDayAs: now) else { return nil }
        switch (hasMail, hasPhone) {
        case (false, false): return .both
        case (false, true): return .mail
        case (true, false): return .phone
        case (true, true): return nil
        }
    }

    public mutating func dismissSetup() { offersSetup = false }

    /// Листаем по дням использования. После перерыва человек увидит
    /// следующий совет, а перевод часов назад не даст второй за тот же день.
    public mutating func visit(now: Date, calendar: Calendar, firstTip: Tip = .search) -> Tip? {
        if offersSetup && firstDay == nil { firstDay = now }
        guard tipsEnabled else { return nil }
        let today = calendar.startOfDay(for: now)
        if let firstDay, firstDay >= today { return nil }
        if let lastTipDate, lastTipDate >= today { return nil }
        let tips = Tip.allCases
        let last = tips.firstIndex(where: { $0.rawValue == lastTipID })
        let tip = last.map { tips[($0 + 1) % tips.count] } ?? firstTip
        lastTipDate = now
        lastTipID = tip.rawValue
        return tip
    }
}
