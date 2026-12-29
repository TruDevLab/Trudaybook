import Foundation

/// Содержимое GGUF недоверенное. Шаблон из метаданных служит признаком
/// формата диалога, его код никогда не выполняется и не попадает в запрос.
struct ModelProfile {
    static let windows = [4096, 8192, 16_384]
    let name: String
    let architecture: String
    let context: Int

    private enum Format {
        case chatML, qwenEmptyThink, llama3, gemma, gemma4

        var delimiters: (start: String, end: String) {
            switch self {
            case .chatML, .qwenEmptyThink: ("<|im_start|>", "<|im_end|>")
            case .llama3: ("<|start_header_id|>", "<|eot_id|>")
            case .gemma: ("<start_of_turn>", "<end_of_turn>")
            case .gemma4: ("<|turn>", "<turn|>")
            }
        }

        init(architecture: String, template: String) throws {
            switch architecture {
            case "qwen2", "qwen2moe", "qwen3", "qwen3moe", "qwen3next", "qwen35", "qwen35moe":
                // У Instruct-2507 нет блока рассуждений. Модели только
                // с рассуждениями непригодны для наших ответов по грамматике.
                if template.contains("enable_thinking") {
                    guard template.contains("<think>"), template.contains("</think>") else {
                        throw InferenceFailure.invalid
                    }
                    self = .qwenEmptyThink
                } else {
                    guard !template.contains("<think>"), !template.contains("</think>") else {
                        throw InferenceFailure.invalid
                    }
                    self = .chatML
                }
            case "llama": self = .llama3
            case "gemma", "gemma2", "gemma3", "gemma3n": self = .gemma
            case "gemma4": self = .gemma4
            default: throw InferenceFailure.invalid
            }
            guard template.contains(delimiters.start), template.contains(delimiters.end),
                  self != .llama3 || template.contains("<|end_header_id|>") else {
                throw InferenceFailure.invalid
            }
        }
    }

    private let format: Format
    private let bos: llama_token?
    private let reserved: Set<llama_token>

    init(model: OpaquePointer) throws {
        func metadata(_ key: String, limit: Int = 1024) throws -> String? {
            var bytes = [CChar](repeating: 0, count: limit + 1)
            let size = llama_model_meta_val_str(model, key, &bytes, bytes.count)
            if size < 0 { return nil }
            guard size <= limit, let value = String(validatingUTF8: bytes) else {
                throw InferenceFailure.invalid
            }
            return value
        }
        guard let vocab = llama_model_get_vocab(model),
              (1...524_288).contains(llama_vocab_n_tokens(vocab)),
              llama_model_has_decoder(model), !llama_model_has_encoder(model),
              let window = Self.windows.last(where: { $0 <= llama_model_n_ctx_train(model) }),
              (try metadata("general.type") ?? "model") == "model",
              (try metadata("split.count") ?? "1") == "1",
              let architecture = try metadata("general.architecture"),
              (try metadata("\(architecture).pooling_type") ?? "0") == "0",
              (try metadata("\(architecture).attention.causal") ?? "true") == "true",
              let template = try metadata("tokenizer.chat_template", limit: 128 * 1024) else {
            throw InferenceFailure.invalid
        }
        let format = try Format(architecture: architecture, template: template)
        func marker(_ text: String) throws -> llama_token {
            var token: llama_token = -1
            guard llama_tokenize(vocab, text, Int32(text.utf8.count), &token, 1, false, true) == 1,
                  token >= 0, token < llama_vocab_n_tokens(vocab),
                  let value = llama_vocab_get_text(vocab, token), strcmp(value, text) == 0 else {
                throw InferenceFailure.invalid
            }
            return token
        }
        let start = try marker(format.delimiters.start)
        let end = try marker(format.delimiters.end)
        guard llama_vocab_is_eog(vocab, end), !llama_vocab_is_eog(vocab, start) else {
            throw InferenceFailure.invalid
        }
        var reserved: Set<llama_token> = [start, end]
        if format == .llama3 { reserved.insert(try marker("<|end_header_id|>")) }
        if format == .llama3 || format == .gemma || format == .gemma4 {
            let bos = llama_vocab_bos(vocab)
            guard bos >= 0, bos < llama_vocab_n_tokens(vocab), !reserved.contains(bos) else {
                throw InferenceFailure.invalid
            }
            self.bos = bos
            reserved.insert(bos)
        } else {
            bos = nil
        }
        self.reserved = reserved
        self.format = format
        self.architecture = architecture
        context = window
        // Даже управляющие символы направления письма не должны менять
        // вид соседних подписей в настройках.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " .-+_()"))
        let rawName = try metadata("general.name") ?? ""
        let clean = String(rawName.unicodeScalars.filter { allowed.contains($0) })
            .trimmingCharacters(in: .whitespaces)
        name = clean.isEmpty ? architecture : String(clean.prefix(80))
    }

    func prompt(_ request: InferenceRequest, vocab: OpaquePointer, cancelled: () -> Bool) throws -> [llama_token] {
        var tokens = bos.map { [$0] } ?? []
        let budget = context - request.maxTokens
        func append(_ text: String, special: Bool) throws {
            let length = text.utf8.count
            guard length <= 512 * 1024 else { throw InferenceFailure.context }
            let capacity = min(length + 16, budget - tokens.count)
            guard capacity > 0 else { throw InferenceFailure.context }
            var encoded = [llama_token](repeating: 0, count: capacity)
            let count = llama_tokenize(vocab, text, Int32(length), &encoded, Int32(capacity), false, special)
            guard count >= 0 else { throw InferenceFailure.context }
            let slice = encoded.prefix(Int(count))
            // Словарь сторонней модели может объявить разделитель роли
            // обычным пользовательским токеном даже при parse_special=false.
            guard special || reserved.isDisjoint(with: slice) else { throw InferenceFailure.invalid }
            tokens.append(contentsOf: slice)
        }
        func begin(_ role: String) throws {
            let header: String
            switch format {
            case .chatML, .qwenEmptyThink: header = "\(role)\n"
            case .llama3: header = "\(role)<|end_header_id|>\n\n"
            case .gemma, .gemma4: header = (role == "assistant" ? "model" : role) + "\n"
            }
            try append(format.delimiters.start + header, special: true)
        }
        var messages = request.messages[...]
        var system: String?
        // У Gemma до четвёртого поколения нет отдельной системной роли.
        if format == .gemma, messages.first?.role == "system" {
            system = messages.removeFirst().text
            guard messages.first?.role == "user" else { throw InferenceFailure.invalid }
        }
        for message in messages {
            if cancelled() { throw InferenceFailure.cancelled }
            guard ["system", "user", "assistant"].contains(message.role),
                  format != .gemma || message.role != "system" else { throw InferenceFailure.invalid }
            try begin(message.role)
            if let rule = system {
                try append(rule + "\n\n", special: false)
                system = nil
            }
            try append(message.text, special: false)
            try append(format.delimiters.end + (format == .llama3 ? "" : "\n"), special: true)
        }
        try begin("assistant")
        if format == .qwenEmptyThink { try append("<think>\n\n</think>\n\n", special: true) }
        return tokens
    }
}
