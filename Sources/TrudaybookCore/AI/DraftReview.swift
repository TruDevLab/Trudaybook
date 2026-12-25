import Foundation

/// Сопоставляем только явные формулировки. Даже если срок не был
/// согласован в переписке, подтвердить его в ответе может сам автор.
public enum DraftReview {
    public struct Deadline: Equatable, Sendable {
        public let source: String
        public let promise: String
    }

    public static func unconfirmedDeadline(source: String, draft: String) -> Deadline? {
        // Оговорка может стоять в отдельном предложении. Длинный ответ
        // на несколько тем без понимания контекста сравнивать ненадёжно.
        guard !draft.isEmpty, draft.utf16.count <= 600, !matches(reservation, draft),
              let promise = quote(in: draft, find: { pair(delivery, time, in: $0) }),
              !matches(confirmed, source),
              let evidence = quote(in: source, find: { sentence in
                  guard !sentence.hasSuffix("?"), !sentence.hasSuffix("？") else { return nil }
                  return span(uncertain, in: sentence) ?? pair(estimate, time, in: sentence)
              }) else { return nil }
        return Deadline(source: evidence, promise: promise)
    }

    /// Цитату можно найти в исходном тексте без восстановления пробелов,
    /// вырезанных оговорок или подставленных слов.
    private static func quote(in text: String, find: @escaping (String) -> Range<String.Index>?) -> String? {
        for line in text.split(whereSeparator: \.isNewline) {
            let value = line.trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty, !value.hasPrefix(">"), !value.hasPrefix("＞") else { continue }
            var result: String?
            value.enumerateSubstrings(in: value.startIndex..., options: .bySentences) { part, _, _, stop in
                guard let sentence = part?.trimmingCharacters(in: .whitespacesAndNewlines),
                      let evidence = find(sentence), sentence[evidence].utf16.count <= 180 else { return }
                if sentence.utf16.count <= 180 {
                    result = sentence
                } else {
                    // Длинное вступление (например, ссылка на задачу) не
                    // должно вытеснить слова о сроке в конце предложения.
                    let tail = sentence[evidence.lowerBound...]
                    let part = tail.prefix(180)
                    let end = part.endIndex == tail.endIndex ? tail.endIndex :
                        max(evidence.upperBound, part.lastIndex(where: \.isWhitespace) ?? evidence.upperBound)
                    result = String(tail[..<end])
                }
                stop = true
            }
            if let result { return result }
        }
        return nil
    }

    /// У короткой реплики восстанавливаем только границы предложений и
    /// заглавные буквы. Слова, числа и порядок слов остаются у автора.
    public static func polished(_ draft: String) -> String? {
        guard !draft.isEmpty, draft.utf16.count <= 160,
              draft == draft.trimmingCharacters(in: .whitespacesAndNewlines),
              matches(plain, draft), !matches(ambiguous, draft) else { return nil }
        var body = draft, prefix = ""
        if let match = thanks.firstMatch(in: draft, range: NSRange(draft.startIndex..., in: draft)),
           let span = Range(match.range, in: draft), let greeting = Range(match.range(at: 1), in: draft) {
            let words = String(draft[greeting])
            prefix = capitalized(words) + (words.hasPrefix("谢谢") ? "！" : "! ")
            body = String(draft[span.upperBound...])
        }
        guard matches(statement, body) else { return nil }
        let period = matches(chinese, body) ? "。" : "."
        let ending = body.last.map { ".!。！".contains($0) } == true ? "" : period
        let result = prefix + capitalized(body) + ending
        return result == draft ? nil : result
    }

    private static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    private static func pattern(_ source: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: source, options: [.allowCommentsAndWhitespace, .caseInsensitive])
    }

    private static func matches(_ expression: NSRegularExpression, _ text: String) -> Bool {
        expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func span(_ expression: NSRegularExpression, in text: String) -> Range<String.Index>? {
        guard let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return Range(match.range, in: text)
    }

    private static func pair(_ first: NSRegularExpression, _ second: NSRegularExpression,
                             in text: String) -> Range<String.Index>? {
        guard let a = span(first, in: text), let b = span(second, in: text) else { return nil }
        return min(a.lowerBound, b.lowerBound)..<max(a.upperBound, b.upperBound)
    }

    private static let uncertain = pattern(#"""
        \b(?:
            (?:срок(?:и|а|ов)?|дат[аыу]|дедлайн[аы]?)\b
                (?:\h+(?:пока|ещ[её]|точно|дать|назвать|указать|обозначить|сказать|подтвердить|запуска|сдачи|
                    релиза|исправления|устранения|выполнения|реализации|завершения|разработки|поставки)){0,4}
                \h+(?:нет|уточня\p{L}*|неизвест\p{L}*|неяс\p{L}*|под\h+вопросом|не\h+(?:мог\p{L}*|мож\p{L}*|готов\p{L}*|подтверж\p{L}*|согласован\p{L}*|определ\p{L}*|установлен\p{L}*|утвержд\p{L}*|извест\p{L}*|яс\p{L}*)) |
            (?:не\h+(?:мог\p{L}*|мож\p{L}*|готов\p{L}*)\h+(?:дать|назвать|указать|обозначить|сказать|подтвердить)|нет)
                \h+(?:точн\p{L}*\h+)?(?:срок(?:а|и|ов)?|дат[ыау]) |
            (?:deadline|timeline|date|schedule)\h+(?:(?:is|has|been|still|yet|not|isn['’]t|hasn['’]t)\h+){0,4}
                (?:unconfirmed|unknown|uncertain|tentative|provisional|pending|tbd) |
            (?:deadline|timeline|date|schedule)\h+(?:is\h+not|isn['’]t|not|has\h+not|hasn['’]t)
                \h+(?:(?:yet|been)\h+){0,2}(?:set|fixed|confirmed|agreed|final) |
            (?:no|without)\h+(?:(?:firm|exact|confirmed|delivery|final|fixed)\h+){0,2}(?:deadline|timeline|date) |
            (?:cannot|can['’]t)\h+(?:yet\h+)?(?:confirm|give|set)\h+(?:a\h+|the\h+)?(?:deadline|timeline|date)
        )\b |
        (?:期限|日期|时间|工期|排期).{0,6}(?:未定|未确认|待定|尚未确定|还没确定|暂定|无法确定) |
        (?:尚未|无法|还没|不能)(?:确定|确认).{0,6}(?:日期|时间|期限|工期)
        """#)
    private static let estimate = pattern(#"""
        \b(?:ориентир(?:уемся|овочно)?|предварительн\p{L}*|примерно|предположительно|
            tentative(?:ly)?|estimate[ds]?|roughly|provisional(?:ly)?|aiming\h+for)\b | 预计 | 暂定 | 大约
        """#)
    private static let confirmed = pattern(#"""
        \b(?:срок[и]?|дата|дедлайн)\h+(?:уже\h+)?(?:согласован|подтвержд[её]н|утвержд[её]н|зафиксирован)[аы]?\b |
        \b(?:deadline|date|timeline)\h+(?:is\h+|has\h+been\h+)(?:confirmed|fixed|agreed|final)\b |
        (?:日期|时间|工期)已(?:经)?(?:确认|确定)
        """#)
    private static let reservation = pattern(#"""
        [?？«»“”"「」\[\]] |
        \b(?:не|нет|ли|пока|если|при\h+условии|без\h+гарантий|ориентир\p{L}*|примерно|предварительн\p{L}*|
            возможно|может|вероятно|предположительно|наверное|скорее\h+всего|по\h+возможности|
            наде\p{L}*|стара\p{L}*|постара\p{L}*|попробу\p{L}*|попыта\p{L}*|рассчитыва\p{L}*|
            дума(?:ю|ем)|планир\p{L}*|уточн\p{L}*|после\h+подтверждения|(?:лишь|только)\h+оценка|
            if|unless|not|no|never|cannot|\w+n['’]t|may|might|could|probably|hopefully|perhaps|maybe|
            tentatively|tentative|aim|aiming|try|hope|plan\h+to|estimate[ds]?|roughly|around|subject\h+to)\b |
        预计 | 计划 | 希望 | 争取 | 尽量 | 暂定 | 如果 | 可能 | 大概 | 大约 | 不 | 未 | 无法 | 没 | 吗
        """#)
    private static let delivery = pattern(#"""
        \b(?:сдела(?:ю|ем)|выполн(?:ю|им)|законч(?:у|им)|заверш(?:у|им)|подготов(?:лю|им)|
            исправ(?:лю|им)|сда(?:м|дим)|закро(?:ю|ем)|реш(?:у|им)|запу(?:щу|стим)|будет\h+готов[ао]?|
            почин(?:ю|им)|выпу(?:щу|стим)|(?:пришл(?:ю|[её]м)|отправ(?:лю|им))\h+(?:файл|проект|макет|результат|версию)|
            (?:we|i)(?:['’]ll|\h+will)\h+(?:finish|deliver|complete|release|ship|fix|do)|
            will\h+be\h+(?:ready|done|completed|delivered))\b |
        我(?:们)?(?:会|将|保证|一定).{0,30}(?:完成|交付|做完|上线|修复)
        """#)
    private static let time = pattern(#"""
        \b(?:сегодня|завтра|послезавтра|
            (?:до|к|за|в|через|на|ко)\h+(?:(?:конц[аеу]|начал[аеу]|течение|эт\p{L}*|следующ\p{L}*|
                одн\p{L}*|дв[еау]|тр[иё]\p{L}*|четыре|пять|шесть|семь|\d{1,3}|рабоч\p{L}*)\h+){0,4}
                (?:спринт\p{L}*|недел\p{L}*|день|дн[яеюи]й?|месяц\p{L}*|час\p{L}*|понедельник\p{L}*|
                    вторник\p{L}*|сред[уеы]|четверг\p{L}*|пятниц\p{L}*|суббот\p{L}*|воскресень\p{L}*) |
            (?:к|до)\h+\d{1,2}(?:[.:]\d\d|\h+(?:часов|января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря)) |
            (?:конец|конца|начало)\h+(?:следующ\p{L}*\h+)?(?:спринта|недели|месяца) |
            today|tomorrow|(?:by|within|in|on|next|this)\h+(?:(?:the|end|of|this|next|an?|one|two|three|\d+|business)\h+){0,5}
                (?:sprints?|weeks?|days?|months?|hours?|monday|tuesday|wednesday|thursday|friday|saturday|sunday)
        )\b |
        明天 | 今天 | 下周 | 本周 | 周[一二三四五六日] | (?:下个|本次|[一二三两0-9]+个)迭代 | [一二三两0-9]+(?:天|周|月|日)内
        """#)

    private static let plain = pattern(#"""
        ^(?:(?:спасибо|thanks|thank\h+you|谢谢[您你]?)[!！]?\h*)?
        [\p{L}\d\h’']+[.!。！]?$
        """#)
    private static let thanks = pattern(#"^(спасибо|thanks|thank\h+you|谢谢[您你]?)(?:[!！]\h*|\h+|(?=\p{Han}))"#)
    private static let statement = pattern(#"""
        ^(?:(?:(?:мы|я)\h+)?(?:сдела(?:ю|ем)|подготов(?:лю|им)|выполн(?:ю|им)|законч(?:у|им)|
            заверш(?:у|им)|провер(?:ю|им)|исправ(?:лю|им)|уточн(?:ю|им)|пришл(?:ю|[её]м)|отправ(?:лю|им)|
            закро(?:ю|ем)|реш(?:у|им)|почин(?:ю|им)|выпу(?:щу|стим))\b|
            (?:we|i)(?:['’]ll|\h+will)\h+(?:finish|deliver|complete|check|prepare|send|fix|do)\b |
            我(?:们)?(?:会|将).{0,30}(?:完成|交付|检查|发送|修复))
        """#)
    private static let ambiguous = pattern(#"\b(?:ли|если|когда|почему|зачем|кто|где|whether|when|why|if)\b|吗|呢|是否"#)
    private static let chinese = pattern(#"^\p{Han}"#)
}
