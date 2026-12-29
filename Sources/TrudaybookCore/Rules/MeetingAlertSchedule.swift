import Foundation

/// Расписание уведомлений для отдельных вхождений встреч.
public struct MeetingAlertSchedule {
    public enum Lead: Int, CaseIterable, Codable {
        case none = 0, five = 5, ten = 10, fifteen = 15
    }

    public enum Phase: Int, Codable {
        case advance, start
    }

    public struct Occurrence: Hashable, Codable {
        let id: String
        let start: Date

        public init(_ meeting: TimelineItem) {
            id = meeting.id
            start = meeting.time
        }
    }

    public struct Notice {
        public let meeting: TimelineItem
        public let phase: Phase
        public let isSnoozed: Bool
        public let due: Date
        public let expires: Date

        public func canSnooze(until date: Date) -> Bool { date < MeetingAlertSchedule.end(of: meeting) }
    }

    private struct Snooze: Codable {
        let until: Date
        let phase: Phase
    }

    private struct Progress: Codable {
        var advance = false
        var start = false
        var snooze: Snooze?
    }

    public static let grace: TimeInterval = 120
    public static let snoozeMinutes = [5, 10, 15]
    private var history: [Occurrence: Progress] = [:]

    public init(saved: Data? = nil) {
        if let saved, let decoded = try? JSONDecoder().decode([Occurrence: Progress].self, from: saved) {
            history = decoded
        }
    }

    public func saved() -> Data? { try? JSONEncoder().encode(history) }

    public mutating func prune(now: Date) {
        let cutoff = now.addingTimeInterval(-2 * 86_400)
        history = history.filter { $0.key.start >= cutoff }
    }

    public static func isEligible(_ meeting: TimelineItem) -> Bool {
        guard !meeting.isAllDayBand, let info = meeting.event else { return false }
        return !info.isCancelled && info.myResponse != .declined
    }

    public func next(for meeting: TimelineItem, now: Date, lead: Lead, atStart: Bool) -> Notice? {
        guard Self.isEligible(meeting), Self.end(of: meeting) > now else { return nil }
        let progress = history[Occurrence(meeting)] ?? Progress()
        if let snooze = progress.snooze, snooze.phase == .start ? atStart : lead != .none {
            if let notice = notice(for: meeting, phase: snooze.phase, due: snooze.until, now: now, snoozed: true) {
                return notice
            }
        }
        if lead != .none, !progress.advance, now < meeting.time {
            let due = meeting.time.addingTimeInterval(-TimeInterval(lead.rawValue * 60))
            if let notice = notice(for: meeting, phase: .advance, due: due, now: now) { return notice }
        }
        if atStart, !progress.start {
            return notice(for: meeting, phase: .start, due: meeting.time, now: now)
        }
        return nil
    }

    public mutating func delivered(_ notice: Notice, now: Date) {
        let key = Occurrence(notice.meeting)
        var progress = history[key] ?? Progress()
        progress.advance = true
        if notice.phase == .start || now >= notice.meeting.time { progress.start = true }
        // Пока уведомление отложено, повтор заменяет ближайший показ этой же встречи.
        if notice.isSnoozed || notice.phase == .start { progress.snooze = nil }
        history[key] = progress
    }

    public mutating func snooze(_ notice: Notice, until: Date) {
        guard notice.canSnooze(until: until) else { return }
        history[Occurrence(notice.meeting), default: Progress()].snooze = Snooze(until: until, phase: notice.phase)
    }

    private func notice(for meeting: TimelineItem, phase: Phase, due: Date, now: Date, snoozed: Bool = false) -> Notice? {
        let limit = phase == .advance && !snoozed ? meeting.time : Self.end(of: meeting)
        let expires = min(limit, due.addingTimeInterval(Self.grace))
        guard now < expires else { return nil }
        return Notice(meeting: meeting, phase: phase, isSnoozed: snoozed, due: due, expires: expires)
    }

    private static func end(of meeting: TimelineItem) -> Date {
        if let end = meeting.end, end > meeting.time { return end }
        return meeting.time.addingTimeInterval(grace)
    }
}
