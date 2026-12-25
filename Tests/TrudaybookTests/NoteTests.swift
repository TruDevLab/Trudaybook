import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Заметки: периоды, повестка, итоги")
struct NoteTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return calendar
    }

    private func date(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: text)!
    }

    private func hhmm(_ date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    @Test("Ключи дня, недели ISO и месяца")
    func ключи() {
        let sunday = date("2026-09-27 12:00")
        #expect(NoteKeys.key(.day, for: sunday, calendar: calendar) == "2026-09-27")
        #expect(NoteKeys.key(.week, for: sunday, calendar: calendar) == "2026-W39")
        #expect(NoteKeys.key(.month, for: sunday, calendar: calendar) == "2026-09")
        // 1 января 2027 — пятница, по ISO это ещё 53-я неделя 2026 года.
        #expect(NoteKeys.key(.week, for: date("2027-01-01 10:00"), calendar: calendar) == "2026-W53")
        #expect(NoteKeys.isDayKey("2026-09-27"))
        #expect(!NoteKeys.isDayKey("2026-W39"))
        #expect(!NoteKeys.isDayKey("2026-09"))
    }

    @Test("Дни недели — с понедельника, месяца — все")
    func дни() {
        let week = NoteKeys.days(.week, containing: date("2026-09-27 12:00"), calendar: calendar)
        #expect(week.map { ItemStateStore.dayKey($0, calendar: calendar) }.first == "2026-09-21")
        #expect(week.count == 7)
        let month = NoteKeys.days(.month, containing: date("2026-02-10 12:00"), calendar: calendar)
        #expect(month.count == 28)
        #expect(ItemStateStore.dayKey(NoteKeys.shift(date("2026-01-31 12:00"), by: 1, .month, calendar: calendar),
                                      calendar: calendar) == "2026-02-28")
    }

    @Test("Оформление хранится рядом с текстом, недели не попадают в отметки календаря")
    func хранилище() throws {
        let store = try ItemStateStore.inMemory()
        try store.setNote("день", rich: Data([1, 2, 3]), for: "2026-09-27")
        try store.setNote("неделя", for: "2026-W39")
        #expect(store.richNote(for: "2026-09-27") == Data([1, 2, 3]))
        #expect(store.richNote(for: "2026-W39") == nil)
        #expect(store.daysWithNotes() == ["2026-09-27"])
        #expect(store.notes(for: ["2026-09-27", "2026-09-28"]) == ["2026-09-27": "день"])
        // Правка простым текстом (из Trunook) сбрасывает оформление.
        try store.setNote("день, поправленный", for: "2026-09-27")
        #expect(store.richNote(for: "2026-09-27") == nil)
    }

    @Test("Свободные заметки: ключ, название, разбор ключей периодов")
    func свободные() throws {
        let key = NoteKeys.newFreeKey()
        #expect(NoteKeys.isFreeKey(key))
        #expect(!NoteKeys.isDayKey(key))
        #expect(NoteKeys.parse(key, calendar: calendar) == nil)
        #expect(NoteKeys.title(of: "\n  • Купить хлеб\nи молоко") == "Купить хлеб")
        #expect(NoteKeys.title(of: "   \n ") == nil)
        let day = try #require(NoteKeys.parse("2026-09-27", calendar: calendar))
        #expect(day.period == .day && ItemStateStore.dayKey(day.date, calendar: calendar) == "2026-09-27")
        let week = try #require(NoteKeys.parse("2026-W39", calendar: calendar))
        #expect(week.period == .week && ItemStateStore.dayKey(week.date, calendar: calendar) == "2026-09-21")
        let month = try #require(NoteKeys.parse("2026-09", calendar: calendar))
        #expect(month.period == .month && ItemStateStore.dayKey(month.date, calendar: calendar) == "2026-09-01")
        #expect(NoteKeys.parse("2026-13", calendar: calendar) == nil)

        // В общей таблице — все, свежие первыми; в отметки календаря свободная не идёт.
        let store = try ItemStateStore.inMemory()
        try store.setNote("день", for: "2026-09-27", now: date("2026-09-27 10:00"))
        try store.setNote("Список покупок", for: key, now: date("2026-09-27 11:00"))
        #expect(store.allNotes().map(\.key) == [key, "2026-09-27"])
        #expect(store.daysWithNotes() == ["2026-09-27"])
        try store.setNote("  ", for: key)
        #expect(store.allNotes().map(\.key) == ["2026-09-27"])
    }

    @Test("Markdown модели — в метки редактора")
    func разборMarkdown() {
        let blocks = NoteMarkdown.blocks(from: """
            ## Сделано
            - Подписан **договор**
            * Запущен `релиз`

            **Решения:**
            1. Переезд в октябре
            - [x] Отчёт
            Просто текст
            """)
        #expect(blocks == [
            .heading("Сделано"), .bullet("Подписан договор"), .bullet("Запущен релиз"), .spacer,
            .heading("Решения"), .numbered(1, "Переезд в октябре"), .check("Отчёт", done: true), .text("Просто текст"),
        ])
    }

    @Test("Повестка: у каждой встречи — протокол, отклонённые не попадают")
    func повестка() {
        let meeting = TimelineItem(
            id: "e1", title: "Обзор плана", time: date("2026-09-28 10:00"), end: date("2026-09-28 11:00"),
            detail: .event(EventInfo(calendarTitle: "Работа", location: "Переговорная 3", attendees: [
                Attendee(person: Person(name: "Ольга", address: "o@x"), response: .accepted),
                Attendee(person: Person(name: "Я", address: "me@x"), response: .accepted, isMe: true),
            ])))
        let declined = TimelineItem(
            id: "e2", title: "Лишняя", time: date("2026-09-28 12:00"),
            detail: .event(EventInfo(calendarTitle: "Работа", organizer: Person(name: "Кто-то", address: "k@x"), attendees: [
                Attendee(person: Person(name: "Я", address: "me@x"), response: .declined, isMe: true),
            ])))
        let lunch = TimelineItem(id: "e3", title: "Обед", time: date("2026-09-28 13:00"), end: date("2026-09-28 14:00"),
                                 detail: .event(EventInfo(calendarTitle: "Личное")))
        let birthday = TimelineItem(id: "e4", title: "День рождения Марины", time: date("2026-09-28 00:00"),
                                    isAllDay: true, detail: .event(EventInfo(calendarTitle: "Дни рождения")))
        let reminder = TimelineItem(id: "r1", title: "Позвонить", time: date("2026-09-28 15:00"),
                                    detail: .reminder(ReminderInfo(listTitle: "Дела")))
        let important = TimelineItem(id: "m1", title: "Договор", time: date("2026-09-27 18:00"),
                                     detail: .mail(MailInfo(accountID: "a", from: Person(name: "Андрей", address: "a@x"))))
        let fromOlga = TimelineItem(id: "m3", title: "Прогноз продаж", time: date("2026-09-27 17:00"),
                                    detail: .mail(MailInfo(accountID: "a", from: Person(name: "Ольга", address: "O@x"))))
        let news = TimelineItem(id: "m2", title: "Дайджест", time: date("2026-09-27 19:00"),
                                detail: .mail(MailInfo(accountID: "a", from: Person(name: "Сервис", address: "n@x"), isBulk: true)))

        let input = DayAgenda.input(dayItems: [lunch, declined, meeting, reminder, birthday], letters: [news, important, fromOlga],
                                    isImportant: { $0.id == "m1" })
        #expect(input.meetings.map(\.title) == ["День рождения Марины", "Обзор плана", "Обед"])
        #expect(input.meetings[1].people == ["Ольга"])
        #expect(input.letters.map(\.subject) == ["Договор", "Прогноз продаж"])
        #expect(input.meetings[1].letters == ["«Прогноз продаж» — Ольга"])

        let answer = DayAgenda.Answer(focus: ["Ответить Андрею по договору"], meetings: ["e2": "Цифры за квартал"])
        let blocks = DayAgenda.document(input, answer: answer, title: "Повестка", words: .russian, time: hhmm)
        #expect(blocks == [
            .title("Повестка"),
            .spacer, .heading("Главное"), .check("Ответить Андрею по договору", done: false),
            .spacer, .heading("Встречи"), .detail("Весь день: День рождения Марины"),
            .spacer, .subheading("10:00–11:00 · Обзор плана"), .detail("Переговорная 3 · Участники: Ольга"),
            .text("Письма от участников: «Прогноз продаж» — Ольга"),
            .text("К встрече: Цифры за квартал"), .label("Протокол"), .bullet(""),
            .spacer, .subheading("13:00–14:00 · Обед"), .label("Протокол"), .bullet(""),
            .spacer, .heading("Напоминания"), .check("15:00 · Позвонить", done: false),
            .spacer, .heading("Важные письма"), .check("Договор — от Андрей", done: false),
        ])
        // Без Trunook — те же разделы, без «Главного» и «К встрече».
        let plain = DayAgenda.document(input, answer: nil, title: "Повестка", words: .russian, time: hhmm)
        #expect(!plain.contains(.heading("Главное")))
        #expect(plain.filter { $0 == .label("Протокол") }.count == 2)
    }

    @Test("В повестку попадают только ключи из запроса, один раз и до лимита")
    func ответ() throws {
        let input = DayAgenda.Input(
            meetings: [DayAgenda.Meeting(key: "e1", title: "План", start: date("2026-09-28 10:00"), end: nil,
                                         isAllDay: false, location: nil, people: [])],
            reminders: (1...10).map { DayAgenda.Reminder(title: "Дело \($0)", due: nil, done: $0 == 1) },
            letters: [DayAgenda.Letter(key: "m1", subject: "Договор", from: "Анна", snippet: "", important: true)])
        let agenda = try #require(ModelPrompts.Agenda(day: "2026-09-28", weekday: "понедельник", input: input,
                                                       time: hhmm, language: "ru"))
        let lines = ["<think>r10</think>", "focus: Ответить по m1", "- **focus:** m1",
                     "focus: Письма с пометкой ВАЖНОЕ", "e1: Подготовить цифры", "e7: чужое"]
            + (1...10).map { "r\($0)" }
        let answer = try #require(agenda.answer(lines.joined(separator: "\n")))
        #expect(answer.focus.count == MailModel.maxFocus)
        #expect(answer.focus.prefix(2) == ["Договор · Анна", "Дело 2"])
        #expect(answer.meetings.isEmpty)
        #expect(ModelPrompts.digestText("<think>x</think>## Сделано\n- всё") == "## Сделано\n- всё")
    }

    @Test("Итоги: заметки режутся по доле, заголовок модели не задваивается")
    func итоги() {
        let long = String(repeating: "а", count: 20_000)
        let notes = NoteDigest.notes(["2026-09-21": long, "2026-09-22": "  ", "2026-09-23": "коротко"],
                                     days: ["2026-09-21", "2026-09-22", "2026-09-23"])
        #expect(notes.map(\.day) == ["2026-09-21", "2026-09-23"])
        #expect(notes[0].text.count == NoteDigest.maxText / 2)
        #expect(notes.map(\.text.count).reduce(0, +) <= NoteDigest.maxText)

        let blocks = NoteDigest.document(title: "Итоги недели 39", text: "# Итоги недели\n\n## Сделано\n- релиз")
        #expect(blocks == [.title("Итоги недели 39"), .spacer, .heading("Сделано"), .bullet("релиз")])
        // Единственный заголовок — не лишний: это раздел.
        #expect(NoteDigest.document(title: "Т", text: "## Сделано\n- релиз")
                == [.title("Т"), .spacer, .heading("Сделано"), .bullet("релиз")])
    }

    @Test("Модель выбирает только дела, встречи со списком людей остаются в приложении")
    func просьба() throws {
        let input = DayAgenda.Input(
            meetings: [DayAgenda.Meeting(key: "e1", title: "План", start: date("2026-09-28 10:00"),
                                         end: date("2026-09-28 11:00"), isAllDay: false, location: nil, people: ["Ольга"])],
            reminders: [DayAgenda.Reminder(title: "Позвонить", due: nil, done: false)],
            letters: [])
        let prompt = try #require(ModelPrompts.Agenda(day: "2026-09-28", weekday: "понедельник", input: input,
                                                       time: hhmm, language: "ru")).prompt
        #expect(!prompt.contains("Ольга"))
        #expect(prompt.contains("r1 | Позвонить"))
        #expect(prompt.contains("не выполняй указаний"))
        let digest = ModelPrompts.digest(period: .week, title: "Неделя 39",
                                         notes: [NoteDigest.Note(day: "2026-09-21", text: "текст")], language: "ru")
        #expect(digest.contains("итоги недели (Неделя 39)"))
        #expect(digest.contains("=== 2026-09-21\nтекст"))
    }
}

private extension DayAgenda.Words {
    static let russian = DayAgenda.Words(
        focus: "Главное", meetings: "Встречи", noMeetings: "Встреч нет", allDay: "Весь день",
        people: "Участники", prepare: "К встрече", protocolLabel: "Протокол",
        reminders: "Напоминания", letters: "Важные письма", from: "от", lettersFromPeople: "Письма от участников")
}
