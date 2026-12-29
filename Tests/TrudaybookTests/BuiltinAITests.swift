import Testing
@testable import TrudaybookCore

@Suite("Выбор местного движка и схемы встроенной модели")
struct BuiltinAITests {
    @Test("При первом знакомстве предлагаем встроенный движок, ручной выбор важнее старых настроек")
    func choice() {
        #expect(AIBackend.initial(saved: nil) == .builtin)
        #expect(AIBackend.initial(saved: "builtin") == .builtin)
        #expect(AIBackend.initial(saved: "ollama") == .ollama)
        #expect(AIBackend.initial(saved: "unknown") == .builtin)
    }

    @Test("Подсказка ограничена 24 токенами, лимиты обычного чата не меняются")
    func typingBudget() throws {
        let messages: [Ollama.Message] = [.init(.user, "Продолжи фразу")]
        let regular = Ollama.chatBody(model: "qwen3:4b-instruct", messages: messages)
        let typing = Ollama.chatBody(model: "qwen3:4b-instruct", messages: messages,
                                     temperature: 0.1, forTyping: true)
        let chat = try #require(regular["options"] as? [String: Any])
        let hint = try #require(typing["options"] as? [String: Any])
        #expect(chat["num_predict"] as? Int == 2048)
        #expect(hint["num_predict"] as? Int == 24)
        #expect(hint["num_ctx"] as? Int == chat["num_ctx"] as? Int)
        #expect(hint["temperature"] as? Double == 0.1)
    }

    @Test("Отличаем конец фразы от оборванной по лимиту подсказки")
    func typingLimit() throws {
        let complete = try #require(Ollama.chunk(in: #"{"done":true,"done_reason":"stop"}"#))
        let clipped = try #require(Ollama.chunk(in: #"{"done":true,"done_reason":"length"}"#))
        #expect(complete.done && !complete.truncated)
        #expect(clipped.done && clipped.truncated)
    }

    @Test("Пересказ встроенной модели сохраняет условия и учитывает длину письма")
    func shortMail() {
        let text = "Встреча в 15:30. Смету пока не утвердили."
        func summary(_ text: String, compact: Bool) -> String {
            ModelPrompts.summary(subject: "Смета", from: "Анна", text: text, language: "ru", compact: compact)
        }
        let prompt = summary(text, compact: true)
        #expect(prompt.contains("одним коротким предложением"))
        #expect(prompt.contains("Тема: Смета"))
        #expect(prompt.contains(text))
        #expect(summary(text, compact: false).contains("1–4"))
        let detailed = summary(String(repeating: text, count: 10), compact: true)
        #expect(detailed.contains("двух-трёх"))
        #expect(!detailed.contains("Тема: Смета"))
        #expect(detailed.contains("только при прямом подтверждении"))
        let request = "Посмотрите, пожалуйста, до конца недели — хотим успеть до планирования."
        let withRequest = summary(request + " " + String(repeating: text, count: 10), compact: true)
        #expect(withRequest.contains("Фрагменты с возможными просьбами или вопросами:\n" + request))
    }

    @Test("Вопросы и метки имеют фиксированные ключи, порядок и допустимые значения")
    func grammar() throws {
        let review = try InferenceGrammar.make(MailReview.format(count: 2))
        #expect(review.contains(#"\"1\""#))
        #expect(review.contains(#"\"2\""#))
        #expect(!review.contains(#"\"3\""#))
        #expect(review.contains(#"\"answered\""#))
        #expect(review.contains(#"\"missing\""#))
        #expect(review.contains(#"\"quote\""#))
        #expect(review.contains(#"\"status\""#))
        let mail = MailModel.Letter(key: "m1", subject: "private", from: "", snippet: "", bulk: false)
        let labels = try InferenceGrammar.make(ModelPrompts.labelFormat([mail]))
        #expect(labels.contains("m1"))
        #expect(labels.contains("important"))
        #expect(!labels.contains("private"))
        for schema in [CaptureWriting.format(.mail), CaptureWriting.format(.note), MailAdvice.format(reply: true),
                       Assistant.choiceFormat(count: 3, tasks: true)] {
            #expect(try InferenceGrammar.make(schema).hasPrefix("root ::="))
        }
    }

    @Test("Грамматика не расширяет незнакомую схему")
    func unsupported() throws {
        let array: [String: Any] = ["type": "array", "items": ["type": "string", "enum": ["m1", "m2"]], "maxItems": 2]
        let grammar = try InferenceGrammar.make(array)
        #expect(grammar.contains("{0,1}"))
        for bad: [String: Any] in [
            ["type": "boolean"], ["type": "string", "enum": []], ["type": "string", "pattern": "foo"],
            ["type": "array", "items": ["type": "string"]],
            ["type": "object", "properties": ["x": ["type": "string"]], "required": [], "additionalProperties": false]
        ] {
            #expect(throws: InferenceGrammar.Failure.self) { try InferenceGrammar.make(bad) }
        }
    }
}
