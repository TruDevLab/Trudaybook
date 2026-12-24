import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Создать из выделения — независимость полей и согласие")
struct CaptureDraftTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return calendar
    }
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 10, minute: 15))!
    }
    private func draft(_ text: String) -> CaptureDraft {
        let suggestion = CaptureParser.parse(text: text, now: now, calendar: calendar)
        return CaptureDraft(suggestion: suggestion, now: now, calendar: calendar, minutes: 50,
                            listID: "дом", calendarID: "работа", accountID: "ящик")
    }

    @Test("Правки вкладок и адресаты письма независимы от встречи")
    func independentFields() {
        let text = Demo.captureSample("interval")
        var item = draft(text)
        #expect(item.kind == .event)
        #expect(item.meeting.attendees.isEmpty && item.mail.to.isEmpty)
        #expect(item.reminder.listID == "дом" && item.mail.accountID == "ящик" && item.meeting.calendarID == "работа")
        #expect(item.reminder.due == item.meeting.start && item.reminder.hasTime)
        #expect(item.meeting.duration == 45 * 60)
        item.title = "Оценка"
        item.kind = .mail
        item.title = "Смета для обсуждения"
        item.people.append(Person(name: nil, address: "anna@example.com"))
        item.kind = .reminder
        #expect(item.title == "Обсудить смету")
        item.kind = .event
        #expect(item.people.isEmpty)
        #expect(item.title == "Оценка")
        item.moveMeeting(to: now)
        #expect(item.meeting.duration == 45 * 60)
        #expect(item.reminder.due != item.meeting.start)
        item.kind = .mail
        #expect(item.title == "Смета для обсуждения" && item.people.count == 1)
        #expect(item.mail.text == text)
    }

    @Test("В заметке остаётся весь исходник, в том числе адрес, пустые строки и неоднозначные сроки")
    func noteFields() {
        let address = "  anna@example.com\r\n"
        var item = draft(address)
        #expect(item.kind == .mail && item.mail.text.isEmpty)
        item.kind = .note
        #expect(item.noteText.utf8.elementsEqual(address.utf8))
        #expect(!item.title.isEmpty && item.openNote)
        item.title = "Контакт"
        item.noteText = "Анна\n" + address
        item.kind = .mail
        #expect(item.title.isEmpty && item.mail.text.isEmpty)
        item.kind = .event
        item.people.append(Person(name: "Анна", address: "anna@example.com"))
        item.kind = .note
        #expect(item.people.isEmpty)
        #expect(item.title == "Контакт" && item.noteText == "Анна\n" + address)

        let text = Demo.captureSample("ambiguous")
        var other = draft(text)
        other.kind = .note
        other.select(CaptureDate(start: now, hasTime: true), calendar: calendar)
        #expect(other.reminderNeedsChoice && other.meetingNeedsChoice)
        #expect(other.noteText == text)
    }

    @Test("Ссылка и исходная цитата требуют независимого выбора")
    func optIn() throws {
        let text = Demo.captureSample("link")
        var item = draft(text)
        let id = "ящик & тема?#123"
        #expect(item.preparedReminder(source: text, mailID: id).notes.isEmpty)
        #expect(item.preparedMeeting(source: text).notes.isEmpty)
        #expect(item.linkConsent == nil && item.meeting.location.isEmpty)
        item.includeMailLink = true
        let url = try #require(URLComponents(string: item.preparedReminder(source: text, mailID: id).notes))
        #expect(url.scheme == "trudaybook" && url.host == "item")
        #expect(url.queryItems == [URLQueryItem(name: "id", value: id)])
        item.includeReminderText = true
        #expect(item.preparedReminder(source: text, mailID: nil).notes == text)
        item.includeMeetingText = true
        let prepared = item.preparedMeeting(source: text)
        #expect(prepared.notes == text)
        #expect(CaptureLinkConsent.links(in: prepared).count == 1)
    }

    @Test("Нет времени — у напоминания только день, у встречи требуется подтверждение")
    func noTime() {
        var item = draft("Сверить расходы")
        #expect(item.reminder.due == calendar.startOfDay(for: now))
        #expect(!item.reminder.hasTime && !item.reminderNeedsChoice && item.meetingNeedsChoice)
        #expect(item.meeting.duration == 50 * 60)
        item.setReminderTime(true, now: now, calendar: calendar)
        #expect((item.reminder.due ?? now) > now)
        let time = item.reminder.due
        item.setReminderTime(false, now: now, calendar: calendar)
        item.setReminderTime(true, now: now, calendar: calendar)
        #expect(item.reminder.due == time)
    }

    @Test("Смена режима времени не выбирает между двумя сроками")
    func ambiguous() throws {
        let text = Demo.captureSample("ambiguous")
        var item = draft(text)
        item.kind = .reminder
        item.setReminderTime(false, now: now, calendar: calendar)
        #expect(item.reminderNeedsChoice && item.meetingNeedsChoice)
        let choice = try #require(CaptureParser.parse(text: text, now: now, calendar: calendar).dates.last)
        item.select(choice, calendar: calendar)
        #expect(!item.reminderNeedsChoice && item.meetingNeedsChoice)
        #expect(item.reminder.due == choice.start)
        item.kind = .event
        item.select(choice, calendar: calendar)
        #expect(!item.meetingNeedsChoice && item.meeting.start == choice.start)
        #expect(item.meeting.duration == 50 * 60)
    }

    @Test("В запросе только выделение, без истории и вложений")
    func prompt() {
        let text = "Согласовать договор"
        let messages = ModelPrompts.capture(text, kind: .event, language: "ru")
        #expect(messages.count == 2 && messages.first?.role == .system)
        #expect(messages.last == Ollama.Message(.user, text))
    }

    @Test("Модель предлагает только название и текст, без действий, реквизитов и новых ссылок")
    func writing() throws {
        let source = "Согласовать договор"
        func proposal(_ output: String, kind: CaptureKind = .mail) -> CaptureWriting? {
            CaptureWriting.parse(output, kind: kind, source: source)
        }
        let answer = try #require(proposal(#"{"title":"Договор","body":"Прошу согласовать договор."}"#))
        #expect(answer.title == "Договор" && answer.body == "Прошу согласовать договор.")
        #expect(proposal(#"{"title":"Принести договор"}"#, kind: .reminder)?.title == "Принести договор")
        #expect(proposal(#"{"title":"Счета / сметы"}"#, kind: .note)?.title == "Счета сметы")
        #expect(proposal(#"{"title":"Счета","body":"Итог"}"#, kind: .note) == nil)
        #expect(proposal(#"{"title":"Договор","body":"текст","to":"any@example.com"}"#) == nil)
        #expect(proposal(#"{"title":"Договор","date":"2026"}"#, kind: .event) == nil)
        #expect(proposal(#"{"title":"Договор","body":"См. https://example.com/"}"#) == nil)
        #expect(proposal(#"{"title":"Договор","body":"<action>send</action>"}"#) == nil)
        #expect(proposal(#"{"title":"Первая\nВторая","body":"текст"}"#) == nil)
        #expect(proposal("Обычный ответ") == nil)
    }
}
