import Foundation

/// Независимые варианты одного выделения. В частности, человек в строке
/// «Кому» не становится участником встречи при переключении вкладки.
public struct CaptureDraft: Equatable, Sendable {
    public var kind: CaptureKind
    public var reminder: ReminderDraft
    public var meeting: EventDraft
    public var mail: OutgoingMail
    public var noteTitle: String
    public var noteText: String
    public var openNote = true
    public var reminderNeedsChoice: Bool
    public var meetingNeedsChoice: Bool
    public var includeReminderText = false
    public var includeMeetingText = false
    public var includeMailLink = false
    public var linkConsent: Bool?
    private let duration: TimeInterval

    public init(suggestion: CaptureSuggestion, now: Date, calendar: Calendar, minutes: Int,
                listID: String?, calendarID: String?, accountID: String?) {
        kind = suggestion.kind
        let date = suggestion.dates.first
        let start = date?.start ?? now
        let timed = date?.hasTime == true
        let beginning = timed ? start : calendar.startOfDay(for: start)
        let meetingStart = timed ? start : calendar.date(bySettingHour: 10, minute: 0, second: 0, of: beginning) ?? start
        duration = TimeInterval(max(1, minutes) * 60)
        reminder = ReminderDraft(title: suggestion.title, due: beginning, hasTime: timed, listID: listID)
        meeting = EventDraft(title: suggestion.title, start: meetingStart,
                             end: date?.end ?? meetingStart.addingTimeInterval(duration), calendarID: calendarID)
        mail = OutgoingMail(to: [], subject: suggestion.title, text: suggestion.mailBody, accountID: accountID)
        noteTitle = MarkdownNotes.safeTitle(suggestion.title) ?? String(localized: "Новая заметка")
        noteText = suggestion.noteBody
        reminderNeedsChoice = suggestion.needsDateChoice
        meetingNeedsChoice = reminderNeedsChoice || !timed
    }

    public var title: String {
        get {
            switch kind {
            case .reminder: reminder.title
            case .event: meeting.title
            case .mail: mail.subject
            case .note: noteTitle
            }
        }
        set {
            switch kind {
            case .reminder: reminder.title = newValue
            case .event: meeting.title = newValue
            case .mail: mail.subject = newValue
            case .note: noteTitle = newValue
            }
        }
    }

    public var people: [Person] {
        get { kind == .mail ? mail.to : kind == .event ? meeting.attendees : [] }
        set {
            if kind == .mail { mail.to = newValue }
            if kind == .event { meeting.attendees = newValue }
        }
    }

    public mutating func select(_ date: CaptureDate, calendar: Calendar) {
        switch kind {
        case .reminder:
            reminder.due = date.start
            reminder.hasTime = date.hasTime
            reminderNeedsChoice = false
        case .event:
            meeting.start = date.hasTime ? date.start
                : calendar.date(bySettingHour: 10, minute: 0, second: 0, of: date.start) ?? date.start
            meeting.end = date.end ?? meeting.start.addingTimeInterval(duration)
            meetingNeedsChoice = !date.hasTime
        case .mail, .note: break
        }
    }

    /// Переключение часов не разрешает спор между двумя датами. При повторном
    /// включении оставляем уже выбранное время, если оно было задано.
    public mutating func setReminderTime(_ enabled: Bool, now: Date, calendar: Calendar) {
        guard let day = reminder.due else { return }
        reminder.hasTime = enabled
        guard enabled, day == calendar.startOfDay(for: day) else { return }
        let morning = calendar.date(bySettingHour: RescheduleOptions.morningHour, minute: 0, second: 0, of: day) ?? day
        if morning <= now && calendar.isDate(day, inSameDayAs: now) {
            reminder.due = RescheduleOptions.later(from: now, calendar: calendar).first?.date ?? now.addingTimeInterval(3600)
        } else {
            reminder.due = morning
        }
    }

    public mutating func moveMeeting(to start: Date) {
        let span = meeting.duration
        meeting.start = start
        meeting.end = start.addingTimeInterval(span > 0 ? span : duration)
        meetingNeedsChoice = false
    }

    public func preparedMeeting(source: String) -> EventDraft {
        var result = meeting
        if includeMeetingText { result.notes = source }
        return result
    }

    public func preparedReminder(source: String, mailID: String?) -> ReminderDraft {
        var result = reminder
        var parts = includeReminderText ? [source] : []
        if includeMailLink, let mailID {
            var url = URLComponents()
            url.scheme = "trudaybook"
            url.host = "item"
            url.queryItems = [URLQueryItem(name: "id", value: mailID)]
            if let link = url.url { parts.append(link.absoluteString) }
        }
        result.notes = parts.joined(separator: "\n")
        return result
    }
}
