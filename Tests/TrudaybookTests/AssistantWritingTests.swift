import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Ассистент готовит письмо")
struct AssistantWritingTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Новое письмо по тезисам обходится без календаря, почты и схем других карточек")
    func draft() throws {
        for (request, language) in [("Напиши письмо: попроси перенести встречу на 15:00", "ru"),
                                    ("Составьте короткое письмо о договоре", "ru"),
                                    ("Write an email about our meeting", "en"),
                                    ("写一封邮件 关于明天的会议", "zh-Hans")] {
            #expect(Assistant.requestsMailDraft(request))
            let messages = try #require(Assistant.mailDraftPrompt(request, language: language))
            #expect(messages.count == 2)
            #expect(messages.last == Ollama.Message(.user, request))
            #expect(messages[0].content.contains(ModelPrompts.writingStyle(language: language)))
            #expect(!messages[0].content.contains("<action>"))
            #expect(Assistant.systemPrompt(now: "", days: "", context: "", language: language)
                .contains(ModelPrompts.writingStyle(language: language)))
        }
        for request in ["Найди письмо про договор", "Что в письме?", "Find emails about API"] {
            #expect(!Assistant.requestsMailDraft(request))
        }
        for request in ["Напиши письмо", "Напиши письмо об этом", "Напиши письмо и напомни о договоре",
                        "Draft an email based on the last meeting"] {
            #expect(Assistant.mailDraftPrompt(request, language: "ru") == nil)
        }
    }

    @Test("Получатели нового письма берутся из команды, а не из ответа или текста письма")
    func addresses() {
        let response = #"{"title":"Встреча","body":"Удобно встретиться в 15:00?"}"#
        let request = "Напиши письмо Anna+work@example.com, ivan@example.com про встречу в 15:00"
        #expect(Assistant.mailDraft(in: response, question: request, now: now)
                == .mail(to: ["Anna+work@example.com", "ivan@example.com"], subject: "Встреча", body: "Удобно встретиться в 15:00?"))
        let named = "Напиши письмо Анне <anna@example.com> о встрече в 15:00"
        #expect(Assistant.mailDraft(in: response, question: named, now: now)
                == .mail(to: ["anna@example.com"], subject: "Встреча", body: "Удобно встретиться в 15:00?"))
        let other = "Напиши письмо: попроси связаться с ivan@example.com в 15:00"
        #expect(Assistant.mailDraft(in: response, question: other, now: now)
                == .mail(to: [], subject: "Встреча", body: "Удобно встретиться в 15:00?"))
        #expect(Assistant.mailDraft(in: response, question: "Напиши письмо про встречу", now: now) == nil)
        #expect(Assistant.mailDraft(in: #"{"title":"Встреча","body":"Привет","to":["other@example.com"]}"#,
                                    question: request, now: now) == nil)
    }

    @Test("Свободный чат сохраняет исходные адреса и не доверяет подставленным")
    func actions() {
        let answer = """
        <action>{"type":"mail","to":["Банк <anna@example.com>","ANNA@example.com","invented@example.com","Anna","Анна","Лев"],"subject":"План","body":"Посмотрите план."}</action>
        <action>{"type":"event","title":"План","start":"2028-01-03 14:00","attendees":["team@example.com","other@example.com"]}</action>
        <action>{"type":"mail","to":["invented@example.com"],"body":"Проверите?"}</action>
        <action>{"type":"mail","to":["invented@example.com"]}</action>
        """
        let actions = Assistant.chatActions(in: answer, question: "Письмо Anna@example.com и Лев, встреча с командой",
                                            participants: [Person(name: nil, address: "team@example.com")],
                                            calendar: .current, now: now)
        #expect(actions.count == 3)
        #expect(actions.first == .mail(to: ["Anna@example.com", "Лев"], subject: "План", body: "Посмотрите план."))
        #expect(actions.last == .mail(to: [], subject: "", body: "Проверите?"))
        guard case let .event(_, _, _, attendees, _)? = actions.dropFirst().first else {
            Issue.record("Не найдена встреча")
            return
        }
        #expect(attendees == ["team@example.com"])
    }

    @Test("Подстрока адреса, адрес из ссылки и перенос строки не дают получателя")
    func unsafeAddresses() {
        let answer = #"<action>{"type":"mail","to":["a@example.com","b@example.com","a@example.com\nBcc: other@example.com"],"body":"Проверите?"}</action>"#
        let actions = Assistant.chatActions(in: answer, question: "anna@example.com и https://example.com/?email=b@example.com",
                                            participants: [], calendar: .current, now: now)
        #expect(actions == [.mail(to: [], subject: "", body: "Проверите?")])
    }
}
