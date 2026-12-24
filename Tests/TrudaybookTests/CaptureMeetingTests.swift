import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Встречи из выделения")
struct CaptureMeetingTests {
    private let start = Date(timeIntervalSince1970: 1_790_152_200)
    private let shared = CalendarSourceInfo(id: "shared", title: "Общий", color: nil, kind: .events,
                                            group: "Exchange", supportsAttendees: true)
    private let personal = CalendarSourceInfo(id: "private", title: "Личный", color: nil, kind: .events, group: "iCloud")
    private var draft: EventDraft {
        EventDraft(title: "План", start: start, end: start.addingTimeInterval(1800), calendarID: shared.id)
    }

    private func route(_ draft: EventDraft, available: Bool = true, autoJoin: Bool = false,
                       consent: Bool? = nil) throws -> CaptureMeeting {
        try CaptureMeeting.route(draft, calendars: [shared, personal], editorAvailable: available,
                                 autoJoin: autoJoin, linkConsent: consent)
    }

    @Test func quickEntryDoesNotNeedAnEditor() throws {
        let detailed = try CaptureMeeting.route(draft, calendars: [shared], editorAvailable: true,
                                                autoJoin: false, linkConsent: nil, openEditor: true)
        #expect(detailed == .editor(CaptureLinkConsent(draft, autoJoin: false)))
        var proposed = draft
        proposed.notes = "Письмо от anna@example.com"
        #expect(try route(proposed, available: false) == .save)
        proposed.title = "  \n"
        #expect(throws: CalendarError.self) { try route(proposed) }
        proposed = draft
        proposed.end = proposed.start
        #expect(throws: CalendarError.self) { try route(proposed) }
        proposed = draft
        proposed.calendarID = nil
        #expect(throws: CalendarError.self) { try route(proposed) }
    }

    @Test func guestsRequireWritableExchangeAndFreeEditor() throws {
        var proposed = draft
        proposed.optionalAttendees = [Person(name: nil, address: "anna@example.com")]
        #expect(try route(proposed) == .editor(CaptureLinkConsent(proposed, autoJoin: false)))
        #expect(throws: CalendarError.self) { try route(proposed, available: false) }
        proposed.calendarID = personal.id
        #expect(throws: CalendarError.self) { try route(proposed) }
    }

    @Test func quotedLinksRequireCurrentConsent() throws {
        var proposed = draft
        proposed.notes = "Текст\nhttps://telemost.yandex.ru/j/1234567"
        #expect(throws: CalendarError.self) { try route(proposed) }
        #expect(throws: CalendarError.self) { try route(proposed, autoJoin: true, consent: false) }
        #expect(throws: CalendarError.self) { try route(proposed, available: false, consent: false) }
        let accepted = CaptureLinkConsent(proposed, autoJoin: false)
        #expect(try route(proposed, consent: false) == .editor(accepted))
        #expect(accepted != CaptureLinkConsent(proposed, autoJoin: true))
        // Совпадения темы и начала недостаточно. Вторая ссылка меняет согласие.
        proposed.location = "https://zoom.us.example.com/j/123456"
        #expect(CaptureLinkConsent.links(in: proposed).count == 2)
        #expect(accepted != CaptureLinkConsent(proposed, autoJoin: false))
        #expect(throws: CalendarError.self) { try route(proposed) }
    }

    @Test func corporateDomainAndUnsafeQuotedLink() throws {
        var proposed = draft
        let legitimate = "https://company.webex.com/meet/room"
        proposed.notes = legitimate
        #expect(MeetingLink.extract(url: nil, location: nil, notes: legitimate)?.provider == .webex)
        #expect(try route(proposed, autoJoin: true, consent: true) == .editor(CaptureLinkConsent(proposed, autoJoin: true)))
        #expect(MeetingLink.extract(url: nil, location: nil, notes: "https://zoom.us.example.org/j/123") == nil)
        for unsafe in ["http://zoom.us/j/123", "https://zoom.us:8080/j/456", "https://user@zoom.us/j/123"] {
            proposed.notes = legitimate + "\n" + unsafe
            #expect(throws: CalendarError.self) { try route(proposed, autoJoin: true, consent: true) }
        }
    }

    @MainActor @Test func noFallbackForMissingOrWrongTarget() async throws {
        let demo = DemoCalendar(clock: { self.start })
        let calendar = CombinedCalendar([demo])
        let sources = demo.calendars()
        let list = try #require(sources.last { $0.kind == .reminders })
        let readOnly = try #require(sources.first { !$0.isWritable })
        let writable = try #require(sources.first { $0.kind == .events && $0.isWritable })
        var count = 0
        calendar.onChange = { count += 1 }
        for id in ["deleted", "demo-missing", readOnly.id, list.id] {
            var meeting = draft
            meeting.calendarID = id
            await #expect(throws: CalendarError.self) { try await calendar.create(meeting) }
        }
        for id in ["deleted", "demo-missing", writable.id] {
            await #expect(throws: CalendarError.self) {
                try await calendar.createReminder(ReminderDraft(title: "Дело", due: start, listID: id))
            }
        }
        #expect(count == 0)
        try await calendar.createReminder(ReminderDraft(title: "Дело", due: start, hasTime: false,
                                                       notes: "Подробности", listID: list.id))
        #expect(count == 1)
        let day = Calendar.current.startOfDay(for: start)
        let items = await calendar.items(from: day, to: day.addingTimeInterval(86_400))
        let item = try #require(items.first { $0.title == "Дело" })
        #expect(item.reminder?.listTitle == list.title)
        #expect(item.reminder?.hasTime == false)
        #expect(item.reminder?.notes == "Подробности")
    }
}
