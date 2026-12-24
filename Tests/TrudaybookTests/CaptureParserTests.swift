import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Создать из выделения — предложения для редактора")
struct CaptureParserTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 12, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func parse(_ text: String, now: Date? = nil, locale: String = "ru_RU") -> CaptureSuggestion {
        CaptureParser.parse(text: text, now: now ?? date(23, 10, 15),
                            calendar: calendar, locale: Locale(identifier: locale))
    }

    @Test("При выделении письма приветствие остаётся только в тексте")
    func greeting() {
        let text = "\nДобрый день!\n\nСогласовать договор завтра.\nСпасибо!"
        let result = parse(text)
        #expect(result.title == "Согласовать договор")
        #expect(result.mailBody == text)
    }

    @Test("Выделение в исходном Markdown даёт заголовок без служебных строк")
    func markdown() {
        let note = "---\ntags: [проект, работа]\n---\n# План проекта\n- [ ] Проверить смету"
        let result = parse(note)
        #expect(result.title == "План проекта")
        #expect(result.mailBody == note)
        #expect(parse("- [ ] Проверить смету завтра").title == "Проверить смету")
    }

    @Test("Явная просьба создать заметку важнее упоминания встречи")
    func note() {
        let text = Demo.captureSample("note")
        let result = parse(text)
        #expect(result.kind == .note)
        #expect(result.title == "Идеи для созвона")
        #expect(result.noteBody == text)
        #expect(parse("Создай заметку о встрече в пятницу").kind == .note)
        #expect(parse("Create a note: Meeting tomorrow").kind == .note)
        #expect(parse("新建笔记：明天开会").kind == .note)
        #expect(parse("Напомни прочитать заметку завтра").kind == .reminder)
    }

    @Test("Время и конец из интервала, первый адрес остаётся подсказкой")
    func интервал() throws {
        let text = "Обсудить смету завтра с 14:30 до 15:15. Анна — anna@example.com"
        let result = parse(text)
        #expect(result.kind == .event)
        #expect(result.title == "Обсудить смету")
        #expect(result.dates == [CaptureDate(start: date(24, 14, 30), end: date(24, 15, 15), hasTime: true)])
        #expect(!result.needsDateChoice)
        #expect(result.addresses == ["anna@example.com"])
        #expect(result.mailBody == text)
        let range = try #require(result.dateRanges.first)
        #expect((text as NSString).substring(with: range) == "завтра с 14:30 до 15:15")
    }

    @Test("Напомнить о созвоне, число проекта и строки цитаты сохраняются")
    func напомни() {
        let text = "Напомни мне проверить проект 42 завтра в 11\r\nСозвон с Иваном"
        let result = parse(text)
        #expect(result.kind == .reminder)
        #expect(result.title == "проверить проект 42")
        #expect(result.dates == [CaptureDate(start: date(24, 11), hasTime: true)])
        #expect(result.mailBody.utf8.elementsEqual(text.utf8))
        #expect(parse("Напомни завтра").title.isEmpty)
    }

    @Test("Относительный срок от момента вызова и смена года")
    func относительный() {
        let now = date(31, 23, 45)
        for text in ["Перезвонить через полчаса", "Check in 30 minutes", "半小时后提醒我打电话"] {
            let result = parse(text, now: now)
            #expect(result.dates == [CaptureDate(start: date(1, 0, 15, month: 1, year: 2027), hasTime: true)])
            #expect(!result.needsDateChoice)
        }
        let next = parse("明天交报告", now: now)
        #expect(next.dates == [CaptureDate(start: date(1, month: 1, year: 2027), hasTime: false)])
    }

    @Test("В пятницу, завтра и в конкретную дату без подставленного времени")
    func толькоДень() {
        for text in ["Передать отчёт в пятницу", "Submit report on Friday", "周五交报告", "25 декабря 2026",
                     "2026-12-25", "25.12", "December 25, 2026", "2026年12月25日"] {
            let result = parse(text, locale: "zh_CN")
            #expect(result.dates == [CaptureDate(start: date(25), hasTime: false)], "Текст: \(text)")
            #expect(!result.needsDateChoice, "Текст: \(text)")
        }
        #expect(parse("Передать отчёт в пятницу").title == "Передать отчёт")
    }

    @Test("Разные способы записи начала и длительности")
    func длительность() {
        for text in ["Созвон завтра в 14:30 на 45 минут", "Обсудить завтра 14:30–15:15",
                     "Обсудить завтра 14:30-15:15",
                     "Meet tomorrow at 2:30 pm for 45 minutes", "明天14:30到15:15开会"] {
            let result = parse(text, locale: "en_US")
            #expect(result.kind == .event)
            #expect(result.dates == [CaptureDate(start: date(24, 14, 30), end: date(24, 15, 15), hasTime: true)], "Текст: \(text)")
            #expect(!result.needsDateChoice)
        }
        #expect(parse("Созвон завтра с 14 до 16").dates == [CaptureDate(start: date(24, 14), end: date(24, 16), hasTime: true)])
        #expect(parse("Meet from 3 to 4 pm tomorrow").dates == [CaptureDate(start: date(24, 15), end: date(24, 16), hasTime: true)])
        #expect(parse("В пятницу, в 11:15 МСК — созвон").title == "созвон")
        #expect(parse("明天下午三点到四点开会").dates == [CaptureDate(start: date(24, 15), end: date(24, 16), hasTime: true)])
    }

    @Test("Несколько дат и времени — варианты, а не интервал")
    func выбор() {
        let result = parse("Созвон по проекту в пятницу в 12:00 или в понедельник в 15:00")
        #expect(result.needsDateChoice)
        #expect(result.title == "Созвон по проекту")
        #expect(result.dates == [CaptureDate(start: date(25, 12), hasTime: true), CaptureDate(start: date(28, 15), hasTime: true)])
        let times = parse("Завтра в 15:00 или в 16:00")
        #expect(times.needsDateChoice)
        #expect(times.dates.map(\.start) == [date(24, 15), date(24, 16)])
        #expect(parse("Созвон в пятницу либо в понедельник").title == "Созвон")
        #expect(parse("Meeting on Friday or on Sunday").title == "Meeting")
        #expect(parse("会议周五或周六").title == "会议")
        let distinct = "Проверить отчёт завтра, написать Ане в пятницу"
        #expect(parse(distinct).title == distinct)
    }

    @Test("Выделение в 64 КБ сохраняется целиком, список предложений не разрастается из-за повторов")
    func длинноеВыделение() {
        let fragment = "Созвон завтра в 14:30 с anna@example.com\n"
        let limit = 64 * 1024
        let text = String(repeating: fragment, count: limit / fragment.utf8.count)
            + String(repeating: " ", count: limit % fragment.utf8.count)
        let result = parse(text)
        #expect(result.mailBody.utf8.elementsEqual(text.utf8))
        #expect(result.dates == [CaptureDate(start: date(24, 14, 30), hasTime: true)])
        #expect(result.addresses == ["anna@example.com"])
        #expect(!result.needsDateChoice)
    }

    @Test("Прошедшее остаётся прошедшим, несуществующее не нормализуется")
    func неясно() {
        let past = parse("В 9:30 позвонить")
        #expect(past.dates.first?.start == date(23, 9, 30))
        #expect(past.needsDateChoice)
        for text in ["31 февраля", "2026-02-29", "завтра в 25:70", "завтра в 15:00 PST", "Встреча 03/04", "Завтра 15:00–12:00"] {
            #expect(parse(text).needsDateChoice, "Текст: \(text)")
        }
        #expect(parse("31 февраля").dates.isEmpty)
        #expect(parse("31 февраля в 18:00").dates.isEmpty)
        #expect(parse("01.01.2026").needsDateChoice)
    }

    @Test("Номер счёта, номер проекта и версия не становятся датами")
    func безСрока() {
        for text in ["Проверить счёт 03/04", "Подготовить проект №42", "Версия 1.2.3", "Прочитать файл", ""] {
            let result = parse(text)
            #expect(result.dates.isEmpty)
            #expect(!result.needsDateChoice)
            #expect(result.title == text)
            #expect(result.kind == .reminder)
        }
    }

    @Test("Адрес как единственное выделение, тема по просьбе, сохранение регистра и удаление повторов")
    func письмо() {
        let single = parse("  anna@example.com\n")
        #expect(single.kind == .mail)
        #expect(single.mailBody.isEmpty)
        #expect(single.title.isEmpty)
        #expect(single.addresses == ["anna@example.com"])
        let request = parse("Напиши Ивану ivan@example.com по поводу договора")
        #expect(request.kind == .mail)
        #expect(request.title == "По поводу договора")
        let text = "📬 Напиши письмо Anna@example.com\n<anna@example.com>, i+1@example.com"
        let many = parse(text)
        #expect(many.kind == .mail)
        #expect(many.addresses == ["Anna@example.com", "i+1@example.com"])
        #expect(many.addressRanges.map { (text as NSString).substring(with: $0) } == many.addresses)
        #expect(!Person.isValidAddress("a@example.com\r\nBcc: b@example.com"))
        #expect(!Person.isValidAddress("a@@example.com"))
    }

    @Test("Подсказки ссылок только с HTTPS и проверенным доменом, параметры не становятся адресами")
    func ссылки() {
        let trusted = "https://meet.google.com/abc-defg-hij?email=x@ex.com"
        let zoom = "https://us02web.zoom.us/j/987654321"
        let text = "Завтра в 14:00\n\(trusted)\n\(zoom)\n\(zoom)"
        let result = parse(text)
        #expect(result.links.map(\.absoluteString) == [trusted, zoom])
        #expect(result.linkRanges.map { (text as NSString).substring(with: $0) } == [trusted, zoom])
        #expect(result.addresses.isEmpty)
        #expect(result.dates == [CaptureDate(start: date(24, 14), hasTime: true)])
        for raw in ["http://zoom.us/j/1234", "https://meet.google.com.evil.example/abc",
                    "https://evilzoom.us/j/1234", "https://user@zoom.us/j/1", "https://zoom.us:8080/j/2"] {
            #expect(!MeetingLink.isTrustedMeetingLink(URL(string: raw)!))
            #expect(parse(raw).links.isEmpty)
        }
    }
}
