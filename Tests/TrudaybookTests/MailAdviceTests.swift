import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Оценка черновика без явных вопросов")
struct MailAdviceTests {
    @Test("Вариант с оговоркой можно выбрать, решение остаётся у автора")
    func tentative() {
        let reply = "спасибо мы исправим ошибку за спринт"
        let polished = DraftReview.polished(reply)
        #expect(polished == "Спасибо! Мы исправим ошибку за спринт.")
        #expect(MailAdvice.tentative(polished ?? reply) == "Спасибо! Мы планируем исправить ошибку за спринт.")
        #expect(MailAdvice.tentative("Сделаем макет до пятницы.") == "Планируем сделать макет до пятницы.")
        #expect(MailAdvice.tentative("Мы не пришлём документы к пятнице.") == nil)
        #expect(MailAdvice.tentative("Планируем отправить договор 12 апреля.") == nil)
        #expect(MailAdvice.tentative("Отправим документ?") == nil)
        #expect(MailAdvice.tentative("Закроем вопрос.\nПодготовим письмо.") == nil)
    }

    @Test("Слишком длинное сообщение попадает в запрос с началом и концом без старой переписки")
    func context() throws {
        let source = "Первая тема.\n" + String(repeating: "Команда продолжает работу.\n", count: 600)
            + "Уточним время в четверг.\nОт: Другой отправитель\nРаньше было назначено на среду."
        let prompt = MailAdvice.prompt(source: MailReview.latestMessage(source), draft: "Спасибо, подожду.")
        #expect(prompt.map(\.role) == [.system, .user])
        let data = try #require(JSONSerialization.jsonObject(with: Data(prompt[1].content.utf8)) as? [String: String])
        let text = try #require(data["source"])
        #expect(text.count <= MailAdvice.maxSource)
        #expect(text.contains("Первая тема.") && text.contains("Уточним время в четверг."))
        #expect(!text.contains("среду"))
        #expect(data["draft"] == "Спасибо, подожду.")
    }

    @Test("Слова для подсказки должны быть в черновике, оценка темы требует входящего письма")
    func grounded() {
        let source = "Подготовили смету."
        let draft = "Проверьте это."
        let advice = #"{"topic":"related","concern":"unclearRequest","phrase":"Проверьте это"}"#
        let match = MailAdvice.assessment(advice, source: source, draft: draft)
        #expect(match?.topic == .related && match?.phrase == "Проверьте это")
        #expect(MailAdvice.assessment(advice, source: "", draft: draft) == nil)
        let swapped = MailAdvice.assessment(advice, source: draft, draft: source)
        #expect(swapped?.topic == .related && swapped?.phrase == nil && swapped?.concern == MailAdvice.Concern.none)
        let different = #"{"topic":"unrelated","concern":"none","phrase":""}"#
        #expect(MailAdvice.assessment(different, source: source, draft: draft)?.topic == .unrelated)
        let unrelated = #"{"topic":"unrelated","concern":"vagueTask","phrase":"сочинённый пример"}"#
        let warning = MailAdvice.assessment(unrelated, source: source, draft: draft)
        #expect(warning?.topic == .unrelated && warning?.phrase == nil)
        let standalone = #"{"topic":"standalone","concern":"none","phrase":""}"#
        #expect(MailAdvice.assessment(standalone, source: "", draft: draft)?.topic == .standalone)
        #expect(MailAdvice.assessment(standalone, source: source, draft: draft) == nil)
        #expect(JSONSerialization.isValidJSONObject(MailAdvice.format(reply: false)))
        #expect(JSONSerialization.isValidJSONObject(MailAdvice.format(reply: true)))
    }

    @Test("Мусор и выдуманные цитаты не означают, что проверка прошла")
    func invalid() {
        for raw in ["", "{}", "Все отлично", #"{"topic":"standalone","concern":"none","phrase":"из модели"}"#,
                    #"{"topic":"related","concern":"other","phrase":"сегодня"}"#] {
            #expect(MailAdvice.assessment(raw, source: "Дело за вами.", draft: "Сделаем сегодня.") == nil)
        }
        let time = #"{"topic":"related","concern":"vagueTime","phrase":"завтра"}"#
        let stray = #"{"topic":"related","concern":"none","phrase":"выдуманное пояснение"}"#
        let topic = MailAdvice.assessment(stray, source: "Дело за вами.", draft: "Сделаем сегодня.")
        #expect(topic?.topic == .related && topic?.phrase == nil)
        #expect(MailAdvice.assessment(stray.replacingOccurrences(of: "related", with: "standalone"),
                                      source: "", draft: "Сделаем сегодня.") == nil)
        let answer = MailAdvice.assessment(time, source: "Дело за вами.", draft: "Сделаем сегодня.")
        #expect(answer?.topic == .related && answer?.phrase == nil)
        #expect(MailAdvice.assessment(time.replacingOccurrences(of: "related", with: "standalone"),
                                      source: "", draft: "Сделаем сегодня.") == nil)
    }
}
