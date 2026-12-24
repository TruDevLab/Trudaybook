import Foundation

public enum CaptureKind: String, CaseIterable, Sendable {
    case reminder, event, mail, note
}

public struct CaptureDate: Hashable, Sendable {
    public var start: Date
    public var end: Date?
    public var hasTime: Bool

    public init(start: Date, end: Date? = nil, hasTime: Bool) {
        self.start = start
        self.end = end
        self.hasTime = hasTime
    }
}

public struct CaptureSuggestion: Sendable {
    public var kind: CaptureKind
    public var title: String
    public var dates: [CaptureDate]
    public var needsDateChoice: Bool
    public var addresses: [String]
    public var links: [URL]
    public var mailBody: String
    /// Даже выделенный отдельно адрес в заметке остаётся текстом.
    public let noteBody: String

    /// Индексы совпадений в исходном выделении, в единицах UTF-16, как в NSTextView.
    public var dateRanges: [NSRange] = []
    public var addressRanges: [NSRange] = []
    public var linkRanges: [NSRange] = []
}

/// Разбор одного выделения. Только предположения о полях, без обращения
/// к контактам, календарю пользователя или сетевым службам.
public enum CaptureParser {
    private static let detector = try? NSDataDetector(types:
        NSTextCheckingResult.CheckingType.link.rawValue | NSTextCheckingResult.CheckingType.date.rawValue)
    private static let noteCommand = #"^\s*(?:(?:пожалуйста,?\s+|please\s+)?(?:(?:создай(?:те)?|запиши(?:те)?|напиши(?:те)?)\s+заметку\b|заметка\b|(?:create|make|take|write)\s+(?:a\s+)?note\b|note(?=\s*:))|请?(?:创建|新建|写)(?:一条|一篇)?笔记|笔记(?=[：:]))[\s,:：—-]*"#

    public static func parse(text: String, now: Date, calendar: Calendar = .current,
                             locale: Locale = .current) -> CaptureSuggestion {
        analyze(text: text, now: now, calendar: calendar, locale: locale).suggestion
    }

    /// Для поиска убираем все упоминания сроков, в том числе повторы и
    /// «или» между вариантами. Для подсветки в редакторе нужен только
    /// первый диапазон каждого варианта, а в заголовке спорный срок оставляем.
    static func analyze(text: String, now: Date, calendar: Calendar,
                        locale: Locale = .current) -> (suggestion: CaptureSuggestion, dateOmissions: [NSRange]) {
        let source = text as NSString
        let matches = detector?.matches(in: text, range: NSRange(location: 0, length: source.length)) ?? []
        var result = CaptureSuggestion(kind: .reminder, title: "", dates: [], needsDateChoice: false,
                                       addresses: [], links: [], mailBody: text, noteBody: text)
        var seen = Set<String>(), seenLinks = Set<URL>()
        var omit: [NSRange] = []
        let plain = NSMutableString(string: text)
        for match in matches {
            guard let url = match.url else { continue }
            let raw = source.substring(with: match.range)
            // Дату, адрес или интервал из пути и параметров URL предлагать нельзя.
            plain.replaceCharacters(in: match.range, with: String(repeating: "\u{FFFC}", count: match.range.length))
            if url.scheme == "mailto" {
                let address = raw.lowercased().hasPrefix("mailto:") ? String(raw.dropFirst(7)) : raw
                guard Person.isValidAddress(address), !address.contains("?"),
                      let key = Person(name: nil, address: address).normalizedAddress else { continue }
                if seen.insert(key).inserted {
                    result.addresses.append(address)
                    result.addressRanges.append(match.range)
                }
            } else if raw.lowercased().hasPrefix("https://"), MeetingLink.isTrustedMeetingLink(url),
                      seenLinks.insert(url).inserted {
                result.links.append(url)
                result.linkRanges.append(match.range)
            }
            omit.append(match.range)
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.addressRanges.count == 1, source.substring(with: result.addressRanges[0]) == trimmed {
            result.kind = .mail
            result.mailBody = ""
            return (result, [])
        }
        var grammar = CaptureGrammar(text: plain as String, now: now, calendar: calendar, locale: locale)
        grammar.read(detected: matches)
        result.dates = grammar.dates
        result.dateRanges = grammar.ranges
        result.needsDateChoice = grammar.uncertain || result.dates.count > 1

        let words = plain as String
        if contains(noteCommand, in: words) {
            result.kind = .note
        } else if contains(#"\b(?:напомни(?:те)?|напоминание|remind(?:er)?)\b|提醒"#, in: words) {
            result.kind = .reminder
        } else if !result.addresses.isEmpty && contains(#"\b(?:напиши(?:те)?|отправь(?:те)?|email|write)\b|发给|写给"#, in: words)
                    || contains(#"\b(?:напиши(?:те)?|отправь(?:те)?|составь(?:те)?)\s+письмо\b|\b(?:(?:write|send|draft)\s+(?:an?\s+)?(?:e-?mail|letter)|email me)\b|[写发](?:一封)?邮件"#, in: words) {
            result.kind = .mail
        } else if result.dates.contains(where: { $0.end != nil }) || !result.links.isEmpty
                    || contains(#"\b(?:встреч[ауеи]|созвон(?:иться|имся|а)?|совещани[ея]|meet(?:ing)?|call|conference)\b|会议|开会|见面|视频通话"#, in: words) {
            result.kind = .event
        }
        // Если в выделении разные поручения, их сроки — часть содержания.
        // А варианты одного срока «в пятницу или в понедельник» целиком
        // показаны в выборе даты, дублировать их в названии не нужно.
        if !result.needsDateChoice || (result.dates.count > 1 && grammar.titleOmissions.count == 1) {
            omit += grammar.titleOmissions
        }
        if result.kind == .mail, let address = result.addressRanges.first,
           contains(#"^\s*(?:(?:напиши(?:те)?|отправь(?:те)?|email|write)\b|发给|写给)"#, in: text) {
            let tail = source.substring(from: NSMaxRange(address)).trimmingCharacters(in: .whitespacesAndNewlines)
            if let first = tail.first, contains(#"^(?:по поводу|насч[её]т|про|about|regarding)\b|^关于"#, in: tail) {
                result.title = title(from: first.uppercased() + tail.dropFirst(), omitting: [])
            }
        }
        if result.title.isEmpty { result.title = title(from: text, omitting: omit) }
        return (result, grammar.titleOmissions)
    }

    private static func contains(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func droppingCommand(_ text: String) -> String {
        if let command = text.range(of: noteCommand, options: [.regularExpression, .caseInsensitive]) {
            return String(text[command.upperBound...])
        }
        let prefix = #"^(?:пожалуйста,?\s+|please\s+)?(?:напомни(?:те)?(?:\s+мне)?|напоминание|(?:напиши(?:те)?|отправь(?:те)?|составь(?:те)?)(?:\s+письмо)?|remind(?:er|\s+me)?(?:\s+to)?|(?:write|send|draft)\s+(?:an?\s+)?(?:e-?mail|letter))\b[\s,:—-]*|^请?(?:提醒我?|[写发](?:一封)?邮件)[：，、\s]*"#
        return text.replacingOccurrences(of: prefix, with: "", options: [.regularExpression, .caseInsensitive])
    }

    static func removing(_ ranges: [NSRange], from text: String, separator: String) -> String {
        guard !ranges.isEmpty else { return text }
        let source = text as NSString
        var copy = ""
        var offset = 0
        for range in ranges.sorted(by: { $0.location < $1.location }) {
            if range.location > offset {
                copy += source.substring(with: NSRange(location: offset, length: range.location - offset))
            }
            copy += separator
            offset = max(offset, NSMaxRange(range))
        }
        return copy + source.substring(from: offset)
    }

    private static func title(from text: String, omitting ranges: [NSRange]) -> String {
        let copy = removing(ranges, from: text, separator: "")
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,!?。！？、，:：—–-;；"))
        // Выделение целого письма часто начинается с отдельной строки приветствия.
        // Сохраняем её в цитате и теле, а заголовок берём из следующей фразы.
        let greeting = #"^(?:добрый (?:день|вечер)|доброе утро|здравствуйте|привет|коллеги|hello|hi|good (?:morning|afternoon|evening)|你[们]?好|您好)[.!！。,:，\s]+(?=\S)"#
        // Служебные строки Markdown не годятся в качестве названия задачи.
        let body = copy.hasPrefix("---") ? MarkdownNotes.content(copy).body : copy
        let content = body.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^(?:#{1,6}\h+|[-*+]\h+\[[ xX]\]\h+)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: greeting, with: "", options: [.regularExpression, .caseInsensitive])
        for raw in content.split(whereSeparator: \.isNewline) {
            let line = droppingCommand(String(raw).trimmingCharacters(in: edges))
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #" +([,:;])"#, with: "$1", options: .regularExpression)
                .replacingOccurrences(of: #" (?:с|для|with|to)$"#, with: "", options: .regularExpression)
            let end = line.range(of: #"[。！？]|[.!?](?=\s|$)"#, options: .regularExpression)?.lowerBound ?? line.endIndex
            let phrase = line[..<end].trimmingCharacters(in: edges)
            if !phrase.isEmpty { return String(phrase.prefix(200)) }
        }
        return ""
    }
}

/// У системного детектора своё «сегодня» и свои допущения (полдень,
/// 31 февраля → 3 марта). Берём диапазоны, дату собираем по исходным словам.
private struct CaptureGrammar {
    let text: String
    let now: Date
    let calendar: Calendar
    let locale: Locale
    var dates: [CaptureDate] = []
    var ranges: [NSRange] = []
    var titleOmissions: [NSRange] = []
    var uncertain = false

    enum Token {
        case day(Date), time(Int, Int), relative(Date), duration(Int), invalid
    }
    var tokens: [(range: NSRange, token: Token)] = []
    var used = IndexSet()

    mutating func read(detected: [NSTextCheckingResult]) {
        readDays()
        readTimes()
        tokens.sort { $0.range.location < $1.range.location }
        combine()

        for match in detected where match.resultType == .date && !used.intersects(integersIn: match.range.location..<NSMaxRange(match.range)) {
            let raw = (text as NSString).substring(with: match.range)
            if raw.range(of: #"[\p{L}:]"#, options: .regularExpression) != nil {
                uncertain = true
            }
        }
        if !dates.isEmpty { checkZone() }
    }

    private struct Match {
        let source: NSString
        let hit: NSTextCheckingResult

        subscript(_ index: Int) -> String {
            let range = hit.range(at: index)
            return range.location == NSNotFound ? "" : source.substring(with: range).lowercased()
        }

        var followsNumberLabel: Bool {
            let n = hit.range.location
            let before = source.substring(with: NSRange(location: max(0, n - 25), length: min(n, 25)))
            return before.range(of: #"(?:№|#|сч[её]т(?:а)?|проект|заказ|версия|invoice|project|order|version|编号|发票)\s*[:#№-]?\s*$"#,
                                options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    /// Сначала более специфичные обороты. Полное «24.12.2026» нельзя
    /// второй раз разобрать как два числа, а «15 минут» — как часы.
    private mutating func scan(_ pattern: String, _ token: (Match) -> Token?) {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            assertionFailure("CaptureParser: " + pattern)
            return
        }
        let source = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            guard let span = Range(match.range), !used.intersects(integersIn: span),
                  let value = token(Match(source: source, hit: match)) else { continue }
            used.insert(integersIn: span)
            tokens.append((match.range, value))
        }
    }

    private mutating func readDays() {
        let cal = calendar, date = now
        let today = cal.startOfDay(for: date)
        func day(_ offset: Int) -> Token {
            cal.date(byAdding: .day, value: offset, to: today).map(Token.day) ?? .invalid
        }
        scan(#"\b(?:через|in)\h+(\d{1,3})\h*(д(?:ень|ня|ней)|недел(?:ю|и|ь)|days?|weeks?)\b"#) { match in
            let week = match[2].hasPrefix("н") || match[2].hasPrefix("w")
            return day((Int(match[1]) ?? 0) * (week ? 7 : 1))
        }
        scan(#"(\d{1,3})天后"#) { match in day(Int(match[1]) ?? 0) }
        scan(#"\b(?:сегодня|today)\b|今天"#) { _ in day(0) }
        scan(#"\b(?:послезавтра|(?:the\h+)?day\h+after\h+tomorrow)\b|后天"#) { _ in day(2) }
        scan(#"\b(?:завтра|tomorrow)\b|明天"#) { _ in day(1) }
        scan(#"\b(?:вчера|yesterday)\b|昨天"#) { _ in day(-1) }
        let weekdays = ["воскресенье|sunday", "понедельник|monday", "вторник|tuesday", "сред[ау]|wednesday",
                        "четверг|thursday", "пятниц[ау]|friday", "суббот[ау]|saturday"]
        for (index, word) in weekdays.enumerated() {
            let zh = ["[天日]", "一", "二", "三", "四", "五", "六"][index]
            scan("\\b(?:\(word))\\b|(?:星期|周)\(zh)") { _ in
                day((index + 1 - cal.component(.weekday, from: date) + 7) % 7)
            }
        }
        func absolute(_ year: String, _ month: Int?, _ day: String) -> Token {
            guard let month, let number = Int(day),
                  let value = Self.strictDate(cal, year: Int(year) ?? cal.component(.year, from: date),
                                              month: month, day: number) else { return .invalid }
            return .day(value)
        }
        scan(#"(?<![\d.])(\d{4})[-./](\d{1,2})[-./](\d{1,2})(?!\d)"#) { match in
            match.followsNumberLabel ? nil : absolute(match[1], Int(match[2]), match[3])
        }
        scan(#"(?:(\d{4})年)?(\d{1,2})月(\d{1,2})[日号]?"#) { match in
            absolute(match[1], Int(match[2]), match[3])
        }
        scan(#"(?<![\d./])(\d{1,2})([./])(\d{1,2})(?:\2(\d{4}))?(?!\d|[./]\d)"#) { match in
            guard !match.followsNumberLabel else { return nil }
            if match[2] == "/" {
                guard let a = Int(match[1]), let b = Int(match[3]), a > 12 || b > 12 else { return .invalid }
                if b > 12 { return absolute(match[4], a, match[3]) }
            }
            return absolute(match[4], Int(match[3]), match[1])
        }

        let months = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа",
                      "сентября", "октября", "ноября", "декабря"]
        var lookup: [String: Int] = [:]
        var en = cal
        en.locale = Locale(identifier: "en_US")
        var local = cal
        local.locale = locale
        for names in [months, en.monthSymbols, en.shortMonthSymbols, local.monthSymbols, local.shortMonthSymbols] {
            for (i, name) in names.enumerated() { lookup[name.lowercased()] = i + 1 }
        }
        scan(#"\b(\d{1,2})\h+(\p{L}+\.?)\b(?:,?\h+(\d{4})\b)?"#) { match in
            guard let month = lookup[match[2]] else { return nil }
            return absolute(match[3], month, match[1])
        }
        scan(#"\b(\p{L}+\.?)\h+(\d{1,2})(?:st|nd|rd|th)?\b(?:,?\h+(\d{4})\b)?"#) { match in
            guard let month = lookup[match[1]] else { return nil }
            return absolute(match[3], month, match[2])
        }
    }

    private static func strictDate(_ calendar: Calendar, year: Int, month: Int, day: Int,
                                   hour: Int = 0, minute: Int = 0) -> Date? {
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        guard let date = calendar.date(from: parts),
              calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date) == parts else { return nil }
        return date
    }

    private mutating func readTimes() {
        let clock = now
        func interval(_ count: Int, hours: Bool, relative: Bool) -> Token {
            let minutes = count * (hours ? 60 : 1)
            guard minutes > 0 else { return .invalid }
            return relative ? .relative(clock.addingTimeInterval(TimeInterval(minutes * 60))) : .duration(minutes)
        }
        scan(#"\b(через|на|in|for)\h+(полчаса|half\h+(?:an?\h+)?hour|(?:(\d{1,4}|an?|one)\h*)?(час(?:а|ов)?|минут[уы]?|мин|hours?|hrs?|minutes?|mins?))\b"#) { match in
            let relative = match[1] == "через" || match[1] == "in"
            if match[4].isEmpty { return interval(30, hours: false, relative: relative) }
            return interval(Int(match[3]) ?? 1, hours: match[4].hasPrefix("ч") || match[4].hasPrefix("h"), relative: relative)
        }
        scan(#"(半|一|\d{1,4})(小时|分钟)(后)?"#) { match in
            let half = match[1] == "半"
            return interval(half ? 30 : (Int(match[1]) ?? 1), hours: !half && match[2] == "小时", relative: !match[3].isEmpty)
        }

        func time(_ hour: Int?, _ minute: Int, _ period: String) -> Token {
            guard var hour, (0...23).contains(hour), (0...59).contains(minute) else { return .invalid }
            switch period {
            case "am", "pm":
                guard (1...12).contains(hour) else { return .invalid }
                hour = hour % 12 + (period == "pm" ? 12 : 0)
            case "下午", "晚上", "中午", "дня", "вечера":
                if hour < 12 { hour += 12 }
            default: break
            }
            return .time(hour, minute)
        }
        scan(#"(?<![\d:])(上午|中午|下午|晚上|早上)?(\d{1,2})[:：](\d{2})(?:\h*(am|pm)\b)?(?![\d:])"#) { m in
            time(Int(m[2]), Int(m[3]) ?? -1, m[1] + m[4])
        }
        scan(#"\b(\d{1,2})\h*(am|pm)\b"#) { m in time(Int(m[1]), 0, m[2]) }
        scan(#"(?<=\b(?:в|к|с|до|at|from|until|to)\h{1,4})(\d{1,2})(?!\d|[:./]\d)\b(?:\h+(час(?:а|ов)?|утра|дня|вечера|ночи)\b)?"#) { m in
            time(Int(m[1]), 0, m[2])
        }
        scan(#"(上午|中午|下午|晚上|早上)?(\d{1,2}|十[一二]?|[一二两三四五六七八九])点(?:(半|\d{1,2})分?)?"#) { m in
            let numbers = ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九", "十", "十一", "十二"]
            let hour = Int(m[2]) ?? numbers.firstIndex(of: m[2] == "两" ? "二" : m[2])
            return time(hour, m[3] == "半" ? 30 : (Int(m[3]) ?? 0), m[1])
        }
    }

    private mutating func checkZone() {
        let pattern = #"\b(?:GMT|UTC|MSK|МСК|[PECM][SD]T|CES?T|IST|JST|BST|[A-Za-z]+/[A-Za-z_]+)\b|(?:UTC|GMT|\d:\d{2})\h*(?:\+\d\d:?\d\d|-\d{4}|Z)\b|北京时间|московск\p{L}*\h+врем\p{L}*"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return }
        let zone = calendar.timeZone
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let value = (text as NSString).substring(with: match.range).lowercased()
            let local = value == zone.identifier.lowercased()
                || (["msk", "мск"].contains(value) && zone.identifier == "Europe/Moscow")
                || (value == "北京时间" && zone.identifier == "Asia/Shanghai")
                || (["utc", "gmt"].contains(value) && zone.secondsFromGMT(for: dates[0].start) == 0)
            if local {
                titleOmissions.append(match.range)
            } else {
                uncertain = true
            }
        }
    }

    /// Объединяем только соседние компоненты со связкой («завтра в 15:00»).
    /// Два варианта через «или» не превращаются в начало и конец события.
    private mutating func combine() {
        let source = text as NSString
        let today = calendar.startOfDay(for: now)
        var i = 0
        var recentDay = today
        var seen = Set<CaptureDate>()
        let alternatives = ["или", "либо", "or", "或", "或者"]
        let preposition = try? NSRegularExpression(pattern: #"\b(?:в|во|к|с|до|на|at|from|on|by)\h+$"#,
                                                  options: [.caseInsensitive])
        func gap(_ i: Int) -> String {
            let start = NSMaxRange(tokens[i - 1].range)
            return source.substring(with: NSRange(location: start, length: tokens[i].range.location - start))
                .trimmingCharacters(in: .whitespaces).lowercased()
        }
        func connected(_ i: Int) -> Bool {
            let connector = gap(i).trimmingCharacters(in: CharacterSet(charactersIn: ",， "))
            return ["", "t", "at", "from", "on", "by", "в", "с", "к", "на", "до"].contains(connector)
        }
        func onDay(_ day: Date, _ time: (Int, Int)) -> Date? {
            Self.strictDate(calendar, year: calendar.component(.year, from: day),
                            month: calendar.component(.month, from: day), day: calendar.component(.day, from: day),
                            hour: time.0, minute: time.1)
        }
        while i < tokens.count {
            let first = i
            var date: Date?
            var start: (Int, Int)?
            var end: (Int, Int)?
            var relative: Date?
            switch tokens[i].token {
            case .day(let day): date = day
            case let .time(h, m): start = (h, m)
            case .relative(let value): relative = value
            case .duration: uncertain = true; i += 1; continue
            case .invalid:
                // Из «31 февраля в 18:00» нельзя сделать «сегодня в 18:00».
                uncertain = true
                i += 1
                if i < tokens.count, case .time = tokens[i].token, connected(i) { i += 1 }
                continue
            }
            i += 1
            if date != nil, i < tokens.count, case let .time(h, m) = tokens[i].token, connected(i) {
                start = (h, m)
                i += 1
            }
            if start != nil, i < tokens.count, case let .time(h, m) = tokens[i].token,
               ["-", "–", "—", "до", "по", "to", "until", "到", "至"].contains(gap(i)) {
                // "from 3 to 4 pm" — общий указатель половины дня.
                if let (hour, minute) = start, hour < 12, hour + 12 < h,
                   source.substring(with: tokens[i].range).lowercased().hasSuffix("pm"),
                   !source.substring(with: tokens[i - 1].range).lowercased().hasSuffix("am") {
                    start = (hour + 12, minute)
                }
                end = (h, m)
                i += 1
            }
            if start != nil, date == nil, i < tokens.count, case .day(let day) = tokens[i].token, connected(i) {
                date = day
                i += 1
            }
            if let date { recentDay = date }
            var range = NSUnionRange(tokens[first].range, tokens[i - 1].range)
            let before = NSRange(location: max(0, range.location - 16), length: min(16, range.location))
            if let prep = preposition?.firstMatch(in: text, range: before) { range = NSUnionRange(range, prep.range) }
            var join = ""
            if let last = titleOmissions.last, NSMaxRange(last) < range.location {
                let gapRange = NSRange(location: NSMaxRange(last), length: range.location - NSMaxRange(last))
                join = source.substring(with: gapRange).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }
            let day = date ?? (alternatives.contains(join) || join == "и" || join == "and" ? recentDay : today)
            let hasTime = start != nil || relative != nil
            var instant = relative ?? day
            if let start {
                guard let value = onDay(day, start) else { uncertain = true; continue }
                instant = value
            }
            var until = end.flatMap { onDay(day, $0) }
            if let end, (until ?? instant) <= instant {
                // «下午3点到4点» — обе границы в одной половине дня.
                if ["到", "至"].contains(gap(i - 1)), end.0 < 12, let shifted = onDay(day, (end.0 + 12, end.1)), shifted > instant {
                    until = shifted
                } else {
                    uncertain = true
                    until = nil
                }
            }
            if hasTime, end == nil, i < tokens.count, case .duration(let minutes) = tokens[i].token, connected(i) {
                until = instant.addingTimeInterval(TimeInterval(minutes * 60))
                range = NSUnionRange(range, tokens[i].range)
                i += 1
            }
            if instant < (hasTime ? now : today) { uncertain = true }
            if alternatives.contains(join), let last = titleOmissions.popLast() {
                titleOmissions.append(NSUnionRange(last, range))
            } else {
                titleOmissions.append(range)
            }
            let value = CaptureDate(start: instant, end: until, hasTime: hasTime)
            if seen.insert(value).inserted {
                dates.append(value)
                ranges.append(range)
            }
        }
    }
}
