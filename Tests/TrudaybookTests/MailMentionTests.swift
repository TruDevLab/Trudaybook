import Testing
@testable import TrudaybookCore

@Suite("Обращения через @ в письмах")
struct MailMentionTests {
    @Test(arguments: [
        ("@Алексей Морозов, посмотри план", true),
        ("Обновление для @alexey.morozov.", true),
        ("Вопрос к (@alexey.morozov@example.test)", true),
        ("Напишите на alexey.morozov@example.test", false),
        ("Откройте https://example.test/@alexey.morozov", false),
        ("Привет, @alexey.morozov2", false),
        ("План готов.\n\n> @Алексей Морозов, посмотри", false),
    ])
    func plain(_ text: String, _ expected: Bool) {
        #expect(MailMention.matches(.init(text: text), addresses: ["alexey.morozov@example.test"],
                                    names: ["Алексей Морозов"]) == expected)
    }

    @Test func htmlUsesVisibleMention() {
        let html = MailBody(html: #"<p><a href="mailto:alexey.morozov@example.test">&#64;Алексей&nbsp;Морозов</a></p>"#,
                            text: "Алексей Морозов, здравствуйте!")
        #expect(MailMention.matches(html, addresses: ["alexey.morozov@example.test"], names: ["Алексей Морозов"]))
        let short = MailBody(html: #"<p><a href="mailto:alexey.morozov@example.test">@Алексей</a></p>"#)
        #expect(MailMention.matches(short, addresses: ["alexey.morozov@example.test"], names: []))
        #expect(!MailMention.matches(short, addresses: ["other@example.test"], names: []))
        let quote = MailBody(html: #"<blockquote><p>@Алексей Морозов</p></blockquote><p>Добрый день.</p>"#)
        #expect(!MailMention.matches(quote, addresses: [], names: ["Алексей Морозов"]))
    }
}
