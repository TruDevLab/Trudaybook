import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Сегодня: очередь действий")
struct TodayQueueTests {
    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(secondsFromGMT: 0)!
        return result
    }
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 10, minute: 15))! }
    private let me = Person(name: "Я", address: "me@example.test")
    private let sender = Person(name: "Коллега", address: "colleague@example.test")

    private func mail(_ id: String, read: Bool = false, answered: Bool = false, moved: Bool = false, outgoing: Bool = false) -> TimelineItem {
        TimelineItem(id: id, title: id, time: now.addingTimeInterval(-3600), detail: .mail(.init(accountID: "test", from: outgoing ? me : sender, to: [me], isRead: read, isAnsweredOnServer: answered, senderPriority: .high, isInvitation: true, movedAway: moved)))
    }
    private func reminder(_ id: String, offset: TimeInterval, allDay: Bool = false, completed: Bool = false) -> TimelineItem {
        TimelineItem(id: id, title: id, time: now.addingTimeInterval(offset), isAllDay: allDay,
                     detail: .reminder(.init(listTitle: "Дела", isCompleted: completed, hasTime: !allDay)))
    }
    private func meeting(_ id: String, offset: TimeInterval, cancelled: Bool = false,
                         response: Attendee.Response = .accepted, uid: String? = nil) -> TimelineItem {
        TimelineItem(id: id, title: id, time: now.addingTimeInterval(offset), end: now.addingTimeInterval(offset + 1800),
                     detail: .event(.init(calendarTitle: "Работа", organizer: sender, attendees: [.init(person: me, response: response, isMe: true)], uid: uid, isCancelled: cancelled)))
    }
    private func queue(agenda: [TimelineItem] = [], mail: [TimelineItem] = [], states: [String: LocalState] = [:],
                       pins: Set<String> = [], marked: Set<String> = [], invitations: [String: Invitation] = [:],
                       cancellations: [Invitation] = [], calls: [CallRecord] = [], handled: Set<UUID> = []) -> [TodayQueue.Entry] {
        TodayQueue.entries(now: now, calendar: calendar, calendarItems: agenda, mail: mail, states: states, pinnedMail: pins,
                           markedMail: marked, invitations: invitations, cancellations: cancellations, ownAddresses: ["me@example.test"], calls: calls, handledCalls: handled)
    }

    @Test func remindersAndOneMeeting() {
        let late = reminder("late", offset: -7200), due = reminder("due", offset: 60)
        let wholeDay = reminder("today", offset: -36000, allDay: true)
        let ongoing = meeting("ongoing", offset: -60)
        let entries = queue(agenda: [late, due, wholeDay, late, reminder("done", offset: -1, completed: true),
                                     reminder("tomorrow", offset: 86400), meeting("cancelled", offset: 10, cancelled: true),
                                     meeting("declined", offset: 20, response: .declined), ongoing, meeting("next", offset: 3600)])
        #expect(entries.map(\.id) == ["ongoing", "late", "due", "today"])
        #expect(entries.map(\.reason) == [.imminentMeeting, .overdueReminder, .scheduledReminder, .allDayReminder])
    }

    @Test func mailOnlyKnownActionsAndResolvedDisappear() {
        let returned = mail("returned", read: true), pin = mail("pin", read: true), manual = mail("manual")
        let entries = queue(mail: [returned, pin, manual, mail("sender-importance"), mail("future"), mail("answered", answered: true),
                                   mail("archived", moved: true), mail("done"), mail("outgoing", outgoing: true)],
                            states: ["returned": .init(snoozedUntil: now), "future": .init(snoozedUntil: now.addingTimeInterval(60)), "done": .init(doneAt: now)],
                            pins: ["pin", "future", "answered", "archived", "done", "outgoing"], marked: ["manual"])
        #expect(entries.map(\.id) == ["returned", "pin", "manual"])
        #expect(entries.map(\.reason) == [.returnedMail, .pinnedMail, .markedMail])
    }

    @Test func invitationOnlyRequestAndCurrentVersion() {
        let start = now.addingTimeInterval(7200)
        let end = start.addingTimeInterval(1800)
        let first = Invitation(method: .request, uid: "uid", sequence: 1, summary: "Встреча", start: start, end: end, organizer: sender, attendees: [me])
        var latest = first; latest.sequence = 2
        var cancelled = latest; cancelled.method = .cancel
        let letters = [mail("old"), mail("new"), mail("cancel")]
        let requests = ["old": first, "new": latest, "cancel": cancelled]
        #expect(queue(mail: letters, invitations: requests).map(\.id) == ["new"])
        #expect(queue(mail: letters, invitations: requests, cancellations: [cancelled]).isEmpty)
        let event = meeting("calendar", offset: 7200, response: .pending, uid: "uid")
        let withCalendar = queue(agenda: [event], mail: letters, invitations: requests)
        #expect(withCalendar.map(\.id) == ["calendar"])
        #expect(withCalendar.first?.reason == .invitation)
        let accepted = meeting("accepted", offset: 7200, response: .accepted, uid: "uid")
        #expect(queue(agenda: [accepted], mail: letters, invitations: requests).map(\.reason) == [.nextMeeting])
    }

    @Test func futureCalendarInvitationsDoNotRepeatToday() {
        let next = meeting("today", offset: 2700, response: .pending)
        let tomorrow = meeting("tomorrow", offset: 86400, response: .pending, uid: "later")
        #expect(queue(agenda: [next, tomorrow]).map(\.id) == ["today"])
        let request = Invitation(method: .request, uid: "later", summary: "Встреча",
                                 start: tomorrow.time, end: tomorrow.end!, organizer: sender, attendees: [me])
        #expect(queue(agenda: [next, tomorrow], mail: [mail("invite")], invitations: ["invite": request]).map(\.id) == ["today", "invite"])
    }

    @Test func callbacksGroupedUntilConversationOrExplicitCompletion() {
        func call(_ number: String, _ offset: Double, _ direction: CallRecord.Direction, _ outcome: CallRecord.Outcome) -> CallRecord {
            .init(number: number, direction: direction, outcome: outcome, start: now.addingTimeInterval(offset))
        }
        let earlier = call("+79001234567", -7200, .incoming, .missed)
        let latest = call("8 900 123-45-67", -3000, .incoming, .missed)
        let failed = call("+79001234567", -1000, .outgoing, .unanswered)
        let answered = call("205", -1000, .outgoing, .answered)
        let missed205 = call("205", -3000, .incoming, .missed)
        let veryOld = call("230", -10 * 86400, .incoming, .missed)
        let calls = [earlier, latest, failed, answered, missed205, veryOld]
        #expect(queue(calls: calls).compactMap(\.call).map(\.id) == [latest.id])
        #expect(queue(calls: calls, handled: [latest.id]).isEmpty)
        let laterConversation = call("+79001234567", -500, .incoming, .answered)
        #expect(queue(calls: calls + [laterConversation]).isEmpty)
        let renewed = call("+79001234567", -100, .incoming, .missed)
        #expect(queue(calls: calls + [laterConversation, renewed], handled: [latest.id]).compactMap(\.call).map(\.id) == [renewed.id])
    }

    @Test func phoneBookBackwardCompatibility() throws {
        let legacy = Data(#"{"contacts":[],"calls":[]}"#.utf8)
        var book = try JSONDecoder().decode(PhoneBook.self, from: legacy)
        #expect(book.handledMissedCallIDs == nil)
        let call = CallRecord(number: "205", direction: .incoming, outcome: .missed, start: now)
        book.record(call)
        book.handledMissedCallIDs = [call.id]
        let decoded = try JSONDecoder().decode(PhoneBook.self, from: JSONEncoder().encode(book))
        #expect(decoded.handledMissedCallIDs == [call.id])
    }
}
