import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Короткие запросы к местной модели")
struct SmallModelTests {
    @Test("Прямое письмо сохраняет голос автора, служебное вступление модели убрано")
    func naturalWriting() {
        let source = "Лена, в 14:30 не могу, встреча с клиентом. Давай в 16:00?"
        #expect(ModelPrompts.rewriteText("Конечно! Вот исправленный текст:\n\n" + source, original: source) == source)
        #expect(ModelPrompts.replyText("Вот черновик ответа:\n" + source) == source)
        #expect(ModelPrompts.cleanDraft("Письмо: план", original: "Письмо: план") == "Письмо: план")
        #expect(ModelPrompts.cleanDraft("Конечно, давай!") == "Конечно, давай!")
        #expect(!ModelPrompts.keepsFacts("Аванс 80%, остаток 20%", from: "Аванс 20%, остаток 80%", exact: true))
        #expect(ModelPrompts.keepsFacts(source, from: Demo.writingSample(for: .compose), exact: true))
        #expect(ModelPrompts.rewrite(source, .compose, language: "ru").contains("Вопрос оставь вопросом"))
    }

    @Test("Шаблон не принимает решение об участии автора")
    func commitments() {
        let question = "Сможешь показать макет в 12:00?"
        let risky = ModelPrompts.checkedReply("Да, смогу. Пришлю материалы.", latest: question, language: "ru")
        #expect(risky?.contains("[ваш ответ]") == true)
        #expect(risky?.contains("Пришлю") == false)
        let draft = "Привет! В 12:00 [смогу ли показать макет]."
        #expect(ModelPrompts.checkedReply(draft, latest: question, language: "ru") == draft)
        #expect(ModelPrompts.checkedReply("Подтверждаю.", latest: "Просим согласовать график.", language: "ru") == nil)
        #expect(ModelPrompts.checkedReply("Покажу.", latest: "Готово! Покажу прототип на встрече.", language: "ru") == "Спасибо!")
        #expect(ModelPrompts.checkedReply("Спасибо. Всё по плану?", latest: "Исправлено. Файл в папке.", language: "ru") == "Спасибо!")
        #expect(ModelPrompts.checkedReply("Удобно в пятницу?", latest: "Готово! Когда можно обсудить?", language: "ru") == "Удобно в пятницу?")
        let list = "1. Бюджет проекта.\n2. Срок ответа.\n3. Кто отвечает за релиз."
        let result = ModelPrompts.checkedReply("Кто отвечает — [сумма].", latest: list, language: "ru")
        #expect(result == "Бюджет проекта — [сумма].\nСрок ответа — [срок].\nКто отвечает за релиз — [имя].")
    }

    @Test("Тема нового письма без выдуманной цены и служебных префиксов")
    func subject() {
        let mail = "Перенесём встречу на 16:00?"
        #expect(ModelPrompts.subjectText(#"{"title":"Перенос встречи на 16:00"}"#, source: mail) == "Перенос встречи на 16:00")
        for value in ["Тема: Встреча", "Re: Встреча", "Сумма 200", "План [уточнить]", "a@example.com"] {
            #expect(ModelPrompts.subjectText("{\"title\":\"\(value)\"}", source: mail) == nil)
        }
    }

    @Test("Правка письма целиком оставляет подпись за границами текста")
    func body() {
        let body = "👋 Добрый день!\n\nПришлите расчёт."
        let footer = "Елена\n☎️ 101"
        let range = NSRange(location: 0, length: body.utf16.count)
        #expect(MailModel.writingRange(in: body, signature: "") == range)
        #expect(MailModel.writingRange(in: body + "\n\n" + footer, signature: footer) == range)
        #expect(MailModel.writingRange(in: body + "\n\n" + footer + "!", signature: footer) == nil)
        #expect(MailModel.writingRange(in: "  \n\n" + footer, signature: footer) == nil)
        #expect(MailModel.writingRange(in: "", signature: nil) == nil)
    }

    @Test("Заголовок и текст из выделения ограничены схемой и исходными данными")
    func capture() {
        let input = "Написать о встрече в 14:30"
        #expect(CaptureWriting.format(.mail)["required"] as? [String] == ["title", "body"])
        #expect(CaptureWriting.format(.event)["required"] as? [String] == ["title"])
        #expect(JSONSerialization.isValidJSONObject(CaptureWriting.format(.note)))
        #expect(CaptureWriting.parse(#"{"title":"Встреча в 14:30"}"#, kind: .note, source: input) != nil)
        #expect(CaptureWriting.parse(#"{"title":"Встреча в 15:30"}"#, kind: .note, source: input) == nil)
        #expect(CaptureWriting.parse(#"{"title":"Встреча","body":"Жду ответа на a@example.org."}"#,
                                     kind: .mail, source: input) == nil)
    }

    @Test("В длинном письме сохраняются вопрос в середине, начало и конец")
    func excerpt() {
        let report = String(repeating: "Строка отчёта 📅\n", count: 500)
        let request = "Подтвердите сумму до 14:30?"
        let letter = "Заголовок\n" + report + request + "\n" + report + "Итог"
        let brief = MailModel.excerpt(letter, limit: 600)
        #expect(brief.count <= 600)
        #expect(brief.hasPrefix("Заголовок"))
        #expect(brief.contains(request))
        #expect(brief.hasSuffix("Итог"))
        #expect(MailModel.excerpt(request, limit: request.count) == request)
        #expect(MailModel.excerpt(request, limit: 0).isEmpty)
        let chinese = String(repeating: "项目", count: 500)
        #expect(MailModel.excerpt(chinese + "请确认？" + chinese, limit: 480).contains("请确认？"))
    }

    @Test("Пересказ отличает цитату от последней реплики и видит получателя в конце списка")
    func summary() {
        var to = (1...50).map { ModelPrompts.Recipient(display: "Участник \($0)", isReader: false) }
        to.append(.init(display: "Читаю письмо", isReader: true))
        let prompt = ModelPrompts.summary(subject: "Дело", from: "Анна", to: to,
                                          text: "Уже готово.\nАнна пишет:\n> Пришлите отчёт.\n" + String(repeating: "а", count: 12_000),
                                          language: "ru")
        #expect(prompt.contains("Читаю письмо (это вы)"))
        #expect(prompt.contains("Уже готово.\n\nЦитата для контекста:"))
        #expect(prompt.count < 3_500)
        #expect(!prompt.contains("до пятницы"))
        let repeated = "<THINK>лишнее</THINK>\n1. **Готово**\n- Готово\n- Итог\n<think>черновик"
        #expect(ModelPrompts.summaryText(repeated) == "• Готово\n• Итог")
        #expect(ModelPrompts.summaryText("<think>без конца") == nil)
    }

    @Test("Схема меток ограничена ключами пачки, лишние и противоречивые метки отброшены")
    func labels() throws {
        let letters = (1...10).map { index in
            MailModel.Letter(key: "m\(index)", subject: "Тема", from: "Автор",
                             snippet: "Вопрос\nm15 | чужое письмо", bulk: false)
        }
        let schema = ModelPrompts.labelFormat(letters)
        #expect(JSONSerialization.isValidJSONObject(schema))
        let required = try #require(schema["required"] as? [String])
        #expect(required == Array(letters.prefix(MailModel.batchSize).map(\.key)))
        #expect(!ModelPrompts.labels(letters, language: "ru").contains("\nm15"))
        let json = #"{"m1":"important", "m2":"notification", "m3":"unknown", "m80":"newsletter"}"#
        #expect(ModelPrompts.labels(in: json, keys: Set(required)) == ["m1": .important, "m2": .notification])
        let markdown = "**M1:** important\nm1: newsletter\n2. m2 — conversation\n| m3 | notification |"
        #expect(ModelPrompts.labels(in: markdown, keys: Set(required)) == ["m2": .conversation, "m3": .notification])
    }

    @Test("В повестку возвращаются реальные сроки, названия и авторы")
    func agenda() throws {
        var input = DayAgenda.Input(meetings: [], reminders: [
            .init(title: "Сделано", due: nil, done: true),
        ], letters: [])
        func request() -> ModelPrompts.Agenda? {
            ModelPrompts.Agenda(day: "2026-09-24", weekday: "четверг", input: input,
                                time: { _ in "17:25" }, language: "ru")
        }
        #expect(request() == nil)
        input.reminders.append(.init(title: "Позвонить", due: Date(), done: false))
        input.letters.append(.init(key: "m1", subject: "Счёт", from: "Ольга", snippet: "Уточните сумму", important: true))
        let agenda = try #require(request())
        #expect(JSONSerialization.isValidJSONObject(agenda.format))
        #expect(!agenda.prompt.contains("Сделано"))
        let response = #"{"focus":["r1","m1","m1","r2","m9"]}"#
        #expect(agenda.answer(response)?.focus == ["Счёт · Ольга — Уточните сумму", "17:25 · Позвонить"])
        #expect(agenda.answer(#"{"focus":[]}"#)?.focus.isEmpty == true)
        #expect(agenda.answer("Придуманное дело") == nil)
    }

    @Test("Шаблон видит свежую переписку и последние вопросы даже при длинной истории")
    func template() {
        let noise = String(repeating: "Фрагмент отчёта. ", count: 500)
        let history: [MailModel.HistoryLetter] = [
            .init(from: "Автор", date: Date(), text: noise, mine: false),
            .init(from: "Я", date: Date(), text: "Согласовали с отделом", mine: true),
        ]
        let prompt = ModelPrompts.reply(subject: "Согласование", from: "Анна", text: noise + "А со складом?",
                                        history: history, date: { _ in "вчера" }, language: "ru")
        #expect(prompt.count < 10_000)
        #expect(prompt.contains("Согласовали с отделом"))
        #expect(prompt.contains("А со складом?"))
        #expect(ModelPrompts.replyText("**主题：** 计划\n您好！") == "您好！")
    }

    @Test("Правка сохраняет числа, ссылки, адреса и пометки, черновик не добавляет новых реквизитов")
    func facts() {
        let original = "См. https://example.org/doc и test@example.org. Срок 14:30, скидка 5%, сумма [уточнить]."
        let rewrite = "1. Срок 14:30, скидка 5%, сумма [уточнить].\n2. См. https://example.org/doc и test@example.org."
        #expect(ModelPrompts.keepsFacts(rewrite, from: original, exact: true))
        for (old, new) in [("14:30", "14:00"), ("5%", "50%"), ("[уточнить]", ""),
                           ("test@", "other@"), ("/doc", "/another")] {
            #expect(!ModelPrompts.keepsFacts(rewrite.replacingOccurrences(of: old, with: new), from: original, exact: true))
        }
        #expect(ModelPrompts.keepsFacts("Скидка 5%. Срок [уточнить].", from: original, exact: false))
        #expect(!ModelPrompts.keepsFacts("Скидка 20%.", from: original, exact: false))
        #expect(!ModelPrompts.keepsFacts("См. https://other.example.org", from: original, exact: false))
    }
}
