import AppKit

/// Проверки, для которых не нужен ответ модели. Выделение в редакторе
/// ищет исходный фрагмент, поэтому не меняем регистр и пробелы в результатах.
public enum MailChecks {
    public enum Issue: Equatable, Sendable {
        case missingRecipients, missingSubject, emptyBody, missingAttachment
        case placeholder(String), longSentence(String), longParagraph(String), vagueLink(String)
        case missingLink(String), simpler(String, String)
        case smallPrint(NSRange)
    }

    /// Короткую сноску можно набрать мелко. Важнее найти целую фразу,
    /// особенно если при вставке из другой программы сохранился её шрифт.
    public static func smallPrint(in text: NSAttributedString, range: NSRange) -> Issue? {
        var result: Issue?
        text.enumerateAttribute(.font, in: range) { value, span, stop in
            guard let font = value as? NSFont, font.pointSize < 11, span.length >= 20 else { return }
            let fragment = (text.string as NSString).substring(with: span)
            guard fragment.filter({ $0.isLetter || $0.isNumber }).count >= 15 else { return }
            result = .smallPrint(span)
            stop.pointee = true
        }
        return result
    }

    public static func issues(body: String, subject: String, hasRecipients: Bool,
                              hasAttachments: Bool, linkLabels: [String]) -> [Issue] {
        var result: [Issue] = []
        if !hasRecipients { result.append(.missingRecipients) }
        if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { result.append(.missingSubject) }

        var mentionsFile = false, hasBody = false
        var fields: [Issue] = [], readability: [Issue] = [], links: [Issue] = []
        var promisedLink: String?
        var hints: [Issue] = [], suggested = Set<String>()
        let allLabels = linkLabels.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let labels = allLabels.filter { matches(vague, $0) }
        for line in body.split(whereSeparator: \.isNewline) {
            let paragraph = line.trimmingCharacters(in: .whitespaces)
            guard !paragraph.isEmpty, !paragraph.hasPrefix(">") else { continue }
            hasBody = true
            let range = NSRange(paragraph.startIndex..., in: paragraph)
            if fields.count < 5 {
                field.enumerateMatches(in: paragraph, range: range) { match, _, stop in
                    guard let match, let span = Range(match.range, in: paragraph) else { return }
                    let issue = Issue.placeholder(String(paragraph[span]))
                    if !fields.contains(issue) { fields.append(issue) }
                    if fields.count == 5 { stop.pointee = true }
                }
            }
            for label in labels where links.count < 3 && paragraph.contains(label) {
                if !links.contains(.vagueLink(label)) { links.append(.vagueLink(label)) }
            }
            if hints.count < 2 {
                for (expression, replacement) in wording where !suggested.contains(replacement) {
                    guard let match = expression.firstMatch(in: paragraph, range: range),
                          let span = Range(match.range, in: paragraph) else { continue }
                    let phrase = String(paragraph[span])
                    let alternative = phrase.first?.isUppercase == true
                        ? replacement.prefix(1).uppercased() + replacement.dropFirst() : replacement
                    hints.append(.simpler(phrase, alternative))
                    suggested.insert(replacement)
                    if hints.count == 2 { break }
                }
            }

            var sentences = 0, longest: String?
            paragraph.enumerateSubstrings(in: paragraph.startIndex..., options: .bySentences) { part, _, _, _ in
                guard let part else { return }
                let sentence = part.trimmingCharacters(in: .whitespacesAndNewlines)
                if !hasAttachments, !mentionsFile, matches(attachment, sentence), !matches(exception, sentence),
                   !allLabels.contains(where: { $0.count > 1 && sentence.contains($0) }) {
                    mentionsFile = true
                }
                if allLabels.isEmpty, promisedLink == nil,
                   let match = linkPromise.firstMatch(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)),
                   let span = Range(match.range, in: sentence), !matches(linkException, sentence) {
                    promisedLink = String(sentence[span])
                }
                sentences += 1
                if readability.count < 2, tooLong(sentence, words: 40, han: 85),
                   sentence.count > (longest?.count ?? 0) { longest = sentence }
            }
            // Одно замечание на абзац. В длинном тексте в первую очередь
            // стоит показать, где можно отделить одну мысль от другой.
            if readability.count < 2 {
                if sentences >= 3, tooLong(paragraph, words: 100, han: 210) {
                    if !readability.contains(.longParagraph(paragraph)) { readability.append(.longParagraph(paragraph)) }
                } else if let longest, !readability.contains(.longSentence(longest)) {
                    readability.append(.longSentence(longest))
                }
            }
        }
        if !hasBody { result.append(.emptyBody) }
        if mentionsFile { result.append(.missingAttachment) }
        // Сам адрес часто идёт отдельной строкой. Обычный адрес почты не
        // заменяет ссылку, хотя системный детектор возвращает его как mailto.
        if let promisedLink, !matches(url, body),
           addresses?.matches(in: body, range: NSRange(body.startIndex..., in: body))
            .contains(where: { $0.url?.scheme != "mailto" }) != true {
            result.append(.missingLink(promisedLink))
        }
        return result + fields + readability + links + hints
    }

    private static func tooLong(_ text: String, words: Int, han: Int) -> Bool {
        guard text.utf16.count >= min(words * 2 - 1, han) else { return false }
        let plain = url.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
        let range = NSRange(plain.startIndex..., in: plain)
        return word.numberOfMatches(in: plain, range: range) >= words ||
            ideograph.numberOfMatches(in: plain, range: range) >= han
    }

    private static func pattern(_ source: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: source, options: [.allowCommentsAndWhitespace, .caseInsensitive])
    }

    private static func matches(_ expression: NSRegularExpression, _ text: String) -> Bool {
        expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static let url = pattern(#"(?:https?://|www\.)\S+"#)
    private static let word = pattern(#"[\p{Latin}\p{Cyrillic}]+(?:[-’'][\p{Latin}\p{Cyrillic}]+)*"#)
    private static let ideograph = pattern(#"\p{Han}"#)
    private static let addresses = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static let linkPromise = pattern(#"""
        (?<![«"“])\b(?:
            вот\h+(?:прямая\h+)?ссылка | (?:по\h+ссылке|ссылка)\h+ниже | по\h+следующей\h+ссылке |
            here(?:['’]s|\h+is)\h+(?:the|a)\h+link | (?:the\h+)?link\h+below | the\h+following\h+link
        )\b | 链接如下 | 链接在下方 | 这是链接 | (?:以下|下方|下面的)链接
        """#)
    private static let linkException = pattern(#"""
        [?？] | \b(?:
            не | нет | позже | будет | пришлите | пришли | отправьте | добавьте | вставьте | пришлю | прислать |
            not | cannot | \w+n['’]t | later | will | send | provide | paste | insert | add
        )\b | 稍后 | 请提供 | 请发送 | 请添加 | 没有 | 无法 | 不能 | 请勿
        """#)

    // У «оплаты» и «оплатить» разное управление. Вариант «осуществить
    // оплату счёта» потребовал бы менять ещё и падеж следующего слова.
    private static let wording = [
        (pattern(#"(?<![«"“])\bв\h+случае\h+возникновения\h+вопросов\b"#), "если появятся вопросы"),
        (pattern(#"(?<![«"“])\bосуществить\h+оплату(?=$|[.,!?:;]|\h+(?:до|по|в|сегодня|завтра)\b)"#), "оплатить"),
        (pattern(#"(?<![«"“])\bin\h+the\h+event\h+that\b"#), "if"),
        (pattern(#"(?<![«"“])\bat\h+the\h+present\h+time\b"#), "now"),
        (pattern(#"(?<![“「])如有任何疑问"#), "如有疑问"),
        (pattern(#"(?<![“「])请进行确认"#), "请确认"),
    ]

    // Упоминание чужого файла или просьба его прислать не означают,
    // что сам автор что-то приложил. Исключения действуют в пределах фразы.
    private static let attachment = pattern(#"""
        \b(?:
            во?\s+вложени(?:и|ях) | в\s+приложении\s+к\s+(?:этому\s+)?письму |
            (?:во?|к)\s+(?:прикрепл[её]нн|приложенн)\p{L}*\s+файл\p{L}* |
            (?:прикрепля|прикладыва|прилага)(?:ю|ем) | прикрепил[аи]? |
            (?:(?:приложил|вложил)[аи]?|(?:направля|высыла|отправля)(?:ю|ем))\s+
                (?:(?:вам|тебе|наш|новый|этот)\s+){0,2}(?:файл[ы]?|документ[ы]?|презентацию|отч[её]т|фото|скриншот|договор|смету) |
            (?:файлы?|документы?|отч[её]т|договор|смета)\s+(?:прилага[ею]тся|прикрепл[её]н[аы]?|приложен[аы]?) |
            (?:см\.?|смотрите|посмотрите)\s+вложени[ея] |
            (?:i|we)(?:(?:['’]ve|\s+have)?\s+attached|(?:['’]m|['’]re|\s+am|\s+are)\s+attaching|\s+attach) |
            (?:see|find|review|check|open)\s+(?:(?:the|my|our)\s+)?(?:attached|attachments?|enclosed) |
            (?:is|are)\s+(?:attached|enclosed) | attached\s+(?:is|are|please|file|document|report)
        )\b |
        (?:见|查收|查看|参阅|随信|已添加)附件 | 附件(?:中|里|是|为|内) | 附上 | 已附
        """#)

    private static let exception = pattern(#"""
        https?:// | [?？] |
        \b(?:
            по\s+ссылке | ссылк[ауи] | отдельно | отдельным\s+письмом | позже | позднее | прошлом | предыдущем |
            будет | будут | (?:пришл|прикрепл|отправл|вышл|прилож)(?:ю|у|им|ем) |
            (?:направля|высыла|отправля)(?:ю|ем)\s+[^,.;]{0,40}\bзавтра |
            ваш(?:ем|их|е|и|его)\s+(?:письм|файл|вложени)\p{L}* | нет | отсутству\p{L}* | без\s+вложени\p{L}* |
            (?:вы|ты|он|она|они)\s+(?:прикрепил|вложил|приложил)\p{L}* |
            не\s+(?:(?:буд|был|прикреп|прилага|прикладыва|прилож|влож|отправля|направля|высыла|наш[её]л)\p{L}*|вижу|видно) |
            not | never | no | without | later | separately | previous | your\s+(?:attached|attachment|email) |
            link | will\s+(?:be\s+)?attach\p{L}* | cannot | \w+n['’]t
        )\b |
        链接 | 稍后 | 明天 | 另发 | 另行 | (?:没有|未|不|无需|将)(?:在|提供|添加|发送|随信)?(?:附件|附上|附加)
        """#)

    // В том числе поля, которые оставляет шаблон ответа ModelPrompts.reply.
    // Произвольные квадратные скобки часто содержат ссылки и номера задач.
    private static let field = pattern(#"""
        \{\{[^{}\r\n]{1,60}\}\} |
        [\[【]\h*(?:
            (?:уточнить|вставить|заполнить|добавить|указать|insert|enter|add|todo|tbd)(?:[\h:][^\]】\r\n]{0,50})? |
            (?:ваше\h+)?(?:имя|решение|фамилия|дата|время|срок|сумма|название|ссылка|адрес|телефон) |
            (?:your\h+)?(?:decision|deadline|amount|name|date|time|address|company|link|title) |
            to\h+confirm | placeholder | xxx | \.{3} | … | _{2,} |
            姓名 | 名字 | 日期 | 时间 | 金额 | 截止日期 | (?:待|请)(?:确认|补充|填写|输入)[^\]】\r\n]{0,24}
        )\h*[\]】](?!\()
        """#)

    private static let vague = pattern(#"""
        ^(?:
            (?:нажмите\h+|кликните\h+|смотрите\h+|см\.\h+)?(?:здесь|тут|сюда) |
            (?:перейти\h+)?по\h+ссылке | ссылка | подробнее | далее | читать\h+далее | открыть | скачать |
            (?:click\h+|see\h+|go\h+)?here | (?:this\h+)?link | read\h+more | more | details | download | open |
            (?:请)?(?:点击|点)?(?:这里|此处|链接) | 点击 | 查看 | 详情 | 更多 | 下载 | 查看详情
        )[.!。！…]*$
        """#)
}
