import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Быстрый переход — поиск и создание по одной фразе")
struct QuickQueryTests {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return cal
    }

    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func query(_ text: String) -> QuickQuery {
        QuickQuery(text, now: date(23, 10, 15), calendar: calendar)
    }

    @Test("Срок нужен черновику, одноимённые задачи из других дней остаются в выдаче")
    func bread() {
        let search = query("Купить хлеб завтра.")
        #expect(search.suggestion?.title == "Купить хлеб")
        #expect(search.suggestion?.kind == .reminder)
        #expect(search.suggestion?.dates == [CaptureDate(start: date(24), hasTime: false)])
        #expect(search.terms == ["купить", "хлеб"])
        let documents: [QuickDocument] = [
            .init(kind: .reminder, id: "today", title: "Купить хлеб", date: date(23)),
            .init(kind: .mail, id: "mail", title: "Список покупок", text: "Купить молоко и хлеб", date: date(24)),
            .init(kind: .note, id: "other", title: "Купить молоко", date: date(24)),
            .init(kind: .event, id: "meet", title: "Купить с утра свежий хлеб", date: date(24, 9)),
            .init(kind: .reminder, id: "tomorrow", title: "Купить хлеб", date: date(24, 10))
        ]
        #expect(search.ranked(documents, limit: 8).map(\.id) == ["tomorrow", "meet", "today", "mail"])
        #expect(query("Напомни мне купить хлеб завтра").terms == search.terms)
        let note = query("Создай заметку купить хлеб завтра")
        #expect(note.suggestion?.kind == .note)
        #expect(note.terms == search.terms)
    }

    @Test("Одна дата ограничивает поиск местным днём, включая уже прошедшие даты")
    func dayOnly() {
        let yesterday = query("вчера")
        #expect(yesterday.terms.isEmpty)
        #expect(yesterday.days == [date(22)..<date(23)])
        #expect(yesterday.suggestion?.needsDateChoice == true)
        let documents: [QuickDocument] = [
            .init(kind: .mail, id: "letter", title: "Письмо", date: date(22)),
            .init(kind: .reminder, id: "late", title: "Звонок", date: date(22, 23, 59)),
            .init(kind: .event, id: "early", title: "Созвон", date: date(22, 7)),
            .init(kind: .note, id: "daily", title: "За день", date: date(22)),
            .init(kind: .event, id: "previous", title: "Встреча", date: date(21, 23, 59)),
            .init(kind: .event, id: "next", title: "Переговоры", date: date(23)),
            .init(kind: .note, id: "undated", title: "Вчера")
        ]
        #expect(yesterday.ranked(documents, limit: 20).map(\.id) == ["early", "late", "daily", "letter"])
    }

    @Test("Многодневная встреча входит в каждый день до границы окончания")
    func overnight() {
        let search = query("завтра")
        let item = QuickDocument(kind: .event, id: "1", title: "Отпуск", date: date(22), end: date(25))
        #expect(search.score(item) != nil)
        #expect(search.matchingDay(item) == date(24))
        let earlier = QuickDocument(kind: .event, id: "2", title: "Смена", date: date(23), end: date(24))
        #expect(search.score(earlier) == nil)
        #expect(query("Отпуск завтра").matchingDay(item) == date(24))
    }

    @Test("Указанный час поднимает точные совпадения, варианты срока не превращаются в слова")
    func timeAndAlternatives() {
        let search = query("Созвон завтра в 15:00 или в пятницу в 10:00")
        #expect(search.terms == ["созвон"])
        #expect(search.suggestion?.kind == .event)
        #expect(search.suggestion?.needsDateChoice == true)
        #expect(search.days == [date(24)..<date(25), date(25)..<date(26)])
        let documents: [QuickDocument] = [
            .init(kind: .event, id: "1", title: "Созвон", date: date(24, 14)),
            .init(kind: .event, id: "2", title: "Созвон", date: date(25, 10)),
            .init(kind: .event, id: "3", title: "Созвон", date: date(24, 15))
        ]
        #expect(search.ranked(documents, limit: 2).map(\.id) == ["3", "2"])
        #expect(query("завтра или в пятницу").terms.isEmpty)
        #expect(query("завтра завтра").terms.isEmpty)
    }

    @Test("Слова могут находиться в разных полях, адрес и ссылка не исчезают вместе с датой")
    func address() {
        let message = QuickDocument(kind: .mail, id: "1", title: "Годовой отчёт",
                                    subtitle: "Анна <A+1@example.com>", text: "Заключение готово")
        let address = query("A+1@example.com")
        #expect(address.suggestion?.kind == .mail)
        #expect(address.terms == ["a+1@example.com"])
        #expect(address.score(message) != nil)
        #expect(query("заключ a+1@example.com Отчет").score(message) != nil)
        #expect(query("заключ a+2@example.com Отчет").score(message) == nil)
        #expect(query("Заключение\nАнна").score(message) != nil)
        let link = "https://meet.google.com/abc-defg-hij"
        #expect(query("Завтра \(link)").terms == [link])
    }

    @Test("То же распознавание для английского и китайского, включая короткий запрос")
    func languages() {
        let english = query("Remind me to buy bread tomorrow")
        #expect(english.terms == ["buy", "bread"])
        #expect(english.days == [date(24)..<date(25)])
        let chinese = query("明天下午三点开会")
        #expect(chinese.terms == ["开会"])
        #expect(chinese.suggestion?.dates.first?.start == date(24, 15))
        #expect(query("会").score(.init(kind: .note, id: "1", title: "开会")) != nil)
        #expect(query("Я").terms == ["я"])
        #expect(query("📅 Встреча завтра").terms == ["📅", "встреча"])
    }

    @Test("Совпадения из разных источников объединяются по типу и идентификатору до ограничения выдачи")
    func duplicates() {
        let note = QuickDocument(kind: .note, id: "42", title: "План")
        let letter = QuickDocument(kind: .mail, id: "42", title: "План работ")
        let documents = [letter, note, note, QuickDocument(kind: .mail, id: "43", title: "Обсудить план")]
        #expect(query("план").ranked(documents, limit: 2) == [note, letter])
        #expect(query("план").ranked(documents, limit: 0).isEmpty)
        #expect(query("  \n").ranked(documents, limit: 10).isEmpty)
        #expect(query(String(repeating: "а", count: 32_769)).suggestion == nil)
    }
}
