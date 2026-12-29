import Foundation

public enum AIBackend: String, Sendable {
    case builtin, ollama

    /// До появления переключателя ключи aiModel и aiChatModel хранили
    /// только имена моделей Ollama. Они остаются внутри её настроек.
    public static func initial(saved: String?) -> AIBackend {
        saved.flatMap(AIBackend.init(rawValue:)) ?? .builtin
    }
}

/// В готовой библиотеке llama.cpp нет конвертера JSON Schema. Поддерживаем
/// ровно те формы, которые генерирует ядро. Непонятную схему не ослабляем.
public enum InferenceGrammar {
    public enum Failure: Error { case unsupported }

    public static func make(_ schema: [String: Any]) throws -> String {
        let root = try rule(schema, depth: 0)
        return "root ::= " + root + "\n" + #"""
        ws ::= [ \t\n\r]{0,3}
        str ::= "\"" ([^"\\\x00-\x1F] | "\\" (["\\/bfnrt] | "u" [a-fA-F0-9]{4}))* "\""
        """#
    }

    /// JSON-строка внутри литерала грамматики требует двух уровней экранирования.
    private static func literal(_ text: String) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let quoted = String(decoding: try encoder.encode(text), as: UTF8.self)
        return String(decoding: try encoder.encode(quoted), as: UTF8.self)
    }

    private static func rule(_ schema: [String: Any], depth: Int) throws -> String {
        guard depth < 5 else { throw Failure.unsupported }
        switch schema["type"] as? String {
        case "string":
            if schema.count == 1 { return "str" }
            guard schema.count == 2, let values = schema["enum"] as? [String],
                  !values.isEmpty else { throw Failure.unsupported }
            return "(" + (try values.map(literal)).joined(separator: " | ") + ")"
        case "object":
            guard schema.count == 4, schema["additionalProperties"] as? Bool == false,
                  let fields = schema["properties"] as? [String: [String: Any]],
                  let names = schema["required"] as? [String], Set(names) == Set(fields.keys),
                  names.count == fields.count else { throw Failure.unsupported }
            if names.isEmpty { return #""{" ws "}""# }
            let entries = try names.map { name in
                try literal(name) + #" ws ":" ws "# + rule(fields[name]!, depth: depth + 1)
            }
            return #""{" ws "# + entries.joined(separator: #" ws "," ws "#) + #" ws "}""#
        case "array":
            guard schema.count == 3, let items = schema["items"] as? [String: Any],
                  let max = schema["maxItems"] as? Int, (0...32).contains(max) else {
                throw Failure.unsupported
            }
            if max == 0 { return #""[" ws "]""# }
            let item = try rule(items, depth: depth + 1)
            let tail = max == 1 ? "" : #" (ws "," ws "# + item + "){0,\(max - 1)}"
            return #""[" ws ("# + item + tail + #" ws)? "]""#
        default:
            throw Failure.unsupported
        }
    }
}
