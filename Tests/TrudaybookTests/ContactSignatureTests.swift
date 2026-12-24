import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Контактная подпись в чате")
struct ContactSignatureTests {
    private let author = "Лунная Софья Марсовна"
    private let card = """
        Софья Лунная
        Помощник директора
        ООО «Лунный маяк»
        Тел. : +7 (000) 000-00-00, доб. 123
        """

    @Test("Оставляем благодарность, ФИО в заголовке переставлено", arguments: [
        "\u{fffc}", "\u{fffc}0\u{fffc}", "[cid:mark@moon.test]", "[https://images.moon.test/logo.png]"
    ])
    func contactBlock(_ image: String) throws {
        let body = "🌙 План полёта готов.\nСпасибо.\n\n"
        let text = body + card + "\n\(image)\n<https://moon.test/>"
        let index = try #require(ConversationSignature.contactStart(in: text, sender: author))
        #expect(text[..<index] == body)
        #expect(text[index...].hasPrefix("Софья Лунная"))
    }

    @Test("Явная подпись после благодарности без имени автора")
    func noSenderName() {
        let text = "Благодарю!\r\n\r\n" + card
        #expect(ConversationSignature.contactStart(in: text, sender: nil) != nil)
        #expect(ConversationSignature.contactStart(in: text, sender: "user@moon.test") != nil)
    }

    @Test("При совпадении имени подходят и должность с почтой без благодарности")
    func emailContact() throws {
        let body = "План утвердили.\n"
        let text = body + "Софья Лунная\nВедущий инженер\nE-mail: pilot@moon.test"
        let index = try #require(ConversationSignature.contactStart(in: text, sender: author))
        #expect(text[..<index] == body)
    }

    @Test("Не скрываем контакты коллег, продолжение письма, имя без контактов или список телефонов")
    func ordinaryText() {
        let texts = [
            "Спасибо.\n\n" + card.replacingOccurrences(of: "Софья Лунная", with: "Мария Солнечная"),
            "План на завтра:\n" + card,
            "Спасибо.\n" + card + "\nПодтвердите время встречи.",
            "Спасибо.\nСофья Лунная\nВедущий инженер",
            "Список телефонов:\n+7 (000) 000-00-00\n+7 (000) 000-00-01",
            "Спасибо.\nСофья Лунная\nМенеджер\nОжидаем ответ до среды.",
            card
        ]
        for text in texts {
            #expect(ConversationSignature.contactStart(in: text, sender: author) == nil)
        }
        #expect(ConversationSignature.contactStart(in: "Контакт для связи\n" + card, sender: nil) == nil)
    }
}
