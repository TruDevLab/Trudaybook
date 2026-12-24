import Foundation

/// Согласие относится к этим ссылкам и к показанному режиму автоподключения.
/// Если в редакторе сменили ссылку или в настройках поменяли режим, его нужно
/// запросить заново. Почтовый адрес сам по себе ссылкой на созвон не считается.
public struct CaptureLinkConsent: Equatable, Sendable {
    public let links: [String]
    public let autoJoin: Bool

    public init(_ draft: EventDraft, autoJoin: Bool) {
        links = Self.links(in: draft)
        self.autoJoin = autoJoin
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    public static func links(in draft: EventDraft) -> [String] {
        [draft.location, draft.notes].flatMap { text -> [String] in
            guard !text.isEmpty else { return [] }
            // Если детектор недоступен, при непустом описании идём через редактор.
            guard let detector else { return [text] }
            return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
                guard let url = match.url, let scheme = url.scheme?.lowercased(),
                      scheme == "https" || scheme == "http" else { return nil }
                return url.absoluteString
            }
        }
    }

    /// Цитата может содержать ссылки, которые не предлагались в панели.
    /// В календаре они снова распознаются уже как обычные приглашения.
    var hasUnsafeAutoJoin: Bool {
        autoJoin && links.contains { text in
            guard let url = URL(string: text) else { return true }
            guard let meeting = MeetingLink.extract(url: url, location: nil, notes: nil),
                  meeting.provider != .other else { return false }
            return !MeetingLink.isTrustedMeetingLink(url)
        }
    }
}

public enum CaptureMeeting: Equatable, Sendable {
    case save
    case editor(CaptureLinkConsent)

    public static func route(_ draft: EventDraft, calendars: [CalendarSourceInfo], editorAvailable: Bool,
                             autoJoin: Bool, linkConsent: Bool?, openEditor: Bool = false) throws -> Self {
        guard !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CalendarError.notAllowed(String(localized: "Укажите название встречи."))
        }
        guard draft.end > draft.start else {
            throw CalendarError.notAllowed(String(localized: "Встреча должна закончиться позже, чем начнётся."))
        }
        guard let calendar = calendars.first(where: { $0.id == draft.calendarID && $0.kind == .events && $0.isWritable })
        else { throw CalendarError.unavailableDestination(.events) }
        let guests = !draft.attendees.isEmpty || !draft.optionalAttendees.isEmpty
        guard !guests || calendar.supportsAttendees else {
            throw CalendarError.notAllowed(String(localized: "Для встречи с участниками выберите календарь Exchange."))
        }
        let consent = CaptureLinkConsent(draft, autoJoin: autoJoin)
        guard openEditor || guests || !consent.links.isEmpty else { return .save }
        guard editorAvailable else {
            throw CalendarError.notAllowed(String(localized: "Закончите работу в открытом редакторе встречи или напоминания."))
        }
        guard !consent.hasUnsafeAutoJoin else {
            throw CalendarError.notAllowed(String(localized: "Ссылка не подходит для автоподключения. Удалите её или исключите исходный текст из описания."))
        }
        guard consent.links.isEmpty || linkConsent == autoJoin else {
            throw CalendarError.notAllowed(String(localized: "Подтвердите режим автоподключения или удалите ссылку."))
        }
        return .editor(consent)
    }
}
