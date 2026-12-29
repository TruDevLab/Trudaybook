import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Уведомления о встречах")
struct MeetingAlertScheduleTests {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func event(offset: TimeInterval = 0, end: TimeInterval = 1800, allDay: Bool = false,
                       cancelled: Bool = false, declined: Bool = false) -> TimelineItem {
        let attendee = Attendee(person: Person(name: nil, address: "me@example.test"), response: .declined, isMe: true)
        let info = EventInfo(calendarTitle: "Работа", attendees: declined ? [attendee] : [], isCancelled: cancelled)
        let time = start.addingTimeInterval(offset)
        return TimelineItem(id: "event:one", title: "Встреча", time: time, end: time.addingTimeInterval(end),
                            isAllDay: allDay, detail: .event(info))
    }

    @Test("Время раннего сигнала и начала настраиваются отдельно", arguments: [5, 10, 15])
    func advance(minutes: Int) throws {
        let lead = try #require(MeetingAlertSchedule.Lead(rawValue: minutes))
        let meeting = event()
        var schedule = MeetingAlertSchedule()
        let early = start.addingTimeInterval(-TimeInterval(minutes * 60))
        let notice = try #require(schedule.next(for: meeting, now: early, lead: lead, atStart: true))
        #expect(notice.phase == .advance)
        #expect(notice.due == early)
        schedule.delivered(notice, now: early)
        #expect(schedule.next(for: meeting, now: early, lead: lead, atStart: true)?.due == start)
        #expect(schedule.next(for: meeting, now: early, lead: lead, atStart: false) == nil)
        #expect(MeetingAlertSchedule().next(for: meeting, now: early, lead: .none, atStart: true)?.due == start)
    }

    @Test("Отложенное раннее уведомление возвращается до начала, а затем приходит сигнал начала")
    func snoozeBeforeStart() throws {
        let meeting = event()
        let early = start.addingTimeInterval(-600)
        let until = early.addingTimeInterval(300)
        var schedule = MeetingAlertSchedule()
        let first = try #require(schedule.next(for: meeting, now: early, lead: .ten, atStart: true))
        schedule.delivered(first, now: early)
        schedule.snooze(first, until: until)

        schedule = MeetingAlertSchedule(saved: try #require(schedule.saved()))
        let repeatNotice = try #require(schedule.next(for: meeting, now: until, lead: .ten, atStart: true))
        #expect(repeatNotice.isSnoozed)
        #expect(repeatNotice.due == until)
        schedule.delivered(repeatNotice, now: until)
        #expect(schedule.next(for: meeting, now: start, lead: .ten, atStart: true)?.phase == .start)
    }

    @Test("Отложенное за начало уведомление объединяет два сигнала")
    func snoozeAcrossStart() throws {
        let meeting = event()
        let early = start.addingTimeInterval(-300)
        let until = start.addingTimeInterval(300)
        var schedule = MeetingAlertSchedule()
        let first = try #require(schedule.next(for: meeting, now: early, lead: .five, atStart: true))
        schedule.delivered(first, now: early)
        schedule.snooze(first, until: until)
        #expect(schedule.next(for: meeting, now: start, lead: .five, atStart: true)?.due == until)
        let repeatNotice = try #require(schedule.next(for: meeting, now: until, lead: .five, atStart: true))
        schedule.delivered(repeatNotice, now: until)
        #expect(schedule.next(for: meeting, now: until, lead: .five, atStart: true) == nil)
    }

    @Test("Показ и отложенное начало сохраняются, а перенос получает отдельное расписание")
    func startedAndRetimed() throws {
        let meeting = event()
        var schedule = MeetingAlertSchedule()
        let first = try #require(schedule.next(for: meeting, now: start, lead: .ten, atStart: true))
        schedule.delivered(first, now: start)
        #expect(MeetingAlertSchedule(saved: schedule.saved()).next(for: meeting, now: start, lead: .ten, atStart: true) == nil)
        let until = start.addingTimeInterval(600)
        schedule.snooze(first, until: until)
        let reopened = MeetingAlertSchedule(saved: schedule.saved())
        #expect(reopened.next(for: meeting, now: until, lead: .ten, atStart: true)?.isSnoozed == true)
        #expect(reopened.next(for: meeting, now: until, lead: .ten, atStart: false) == nil)
        let moved = event(offset: 1200)
        #expect(reopened.next(for: moved, now: until, lead: .ten, atStart: true)?.phase == .advance)
        #expect(reopened.next(for: moved, now: until, lead: .ten, atStart: true)?.isSnoozed == false)
    }

    @Test("Устаревший сигнал не всплывает после сна, короткая встреча истекает раньше")
    func expired() throws {
        let schedule = MeetingAlertSchedule()
        let late = start.addingTimeInterval(121)
        #expect(schedule.next(for: event(), now: late, lead: .ten, atStart: true) == nil)
        let five = start.addingTimeInterval(-300)
        #expect(schedule.next(for: event(), now: five, lead: .ten, atStart: true)?.phase == .start)
        let short = event(end: 60)
        let notice = try #require(schedule.next(for: short, now: start, lead: .none, atStart: true))
        #expect(!notice.canSnooze(until: start.addingTimeInterval(300)))
        #expect(schedule.next(for: short, now: start.addingTimeInterval(61), lead: .none, atStart: true) == nil)
    }

    @Test("Только встречи со временем, которые не отменены и не отклонены")
    func eligible() {
        let schedule = MeetingAlertSchedule()
        for meeting in [event(allDay: true), event(cancelled: true), event(declined: true)] {
            #expect(schedule.next(for: meeting, now: start, lead: .ten, atStart: true) == nil)
        }
        #expect(schedule.next(for: event(), now: start, lead: .ten, atStart: true)?.phase == .start)
    }
}
