import Foundation

/// Снимок для одного открытия палитры. Нормализация на каждом нажатии
/// клавиши заметно дороже самого поиска по большому почтовому ящику.
public struct QuickDocument: Equatable, Sendable {
    public enum Kind: String, Sendable { case event, reminder, mail, note }
    public let kind: Kind
    public let id: String
    public let title: String
    public let subtitle: String
    public let text: String
    public let date: Date?
    public let end: Date?

    fileprivate let foldedTitle: String
    fileprivate let foldedSubtitle: String
    fileprivate let foldedText: String

    public init(kind: Kind, id: String, title: String, subtitle: String = "", text: String = "",
                date: Date? = nil, end: Date? = nil) {
        self.kind = kind
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.text = text
        self.date = date
        self.end = end
        foldedTitle = MailSearchQuery.fold(title)
        foldedSubtitle = MailSearchQuery.fold(subtitle)
        foldedText = MailSearchQuery.fold(text)
    }
}

public struct QuickQuery: Sendable {
    public let terms: [String]
    public let suggestion: CaptureSuggestion?
    public let days: [Range<Date>]
    private let phrase: String
    private let reference: Date
    private let times: [Range<Date>]

    public init(_ text: String, now: Date, calendar: Calendar) {
        guard text.utf8.count <= 64 * 1024, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            suggestion = nil
            days = []
            times = []
            terms = []
            phrase = ""
            reference = now
            return
        }

        let parsed = CaptureParser.analyze(text: text, now: now, calendar: calendar)
        suggestion = parsed.suggestion
        reference = parsed.suggestion.dates.first?.start ?? now
        var seenDays = Set<Date>()
        days = parsed.suggestion.dates.compactMap { date in
            guard let interval = calendar.dateInterval(of: .day, for: date.start),
                  seenDays.insert(interval.start).inserted else { return nil }
            return interval.start..<interval.end
        }
        times = parsed.suggestion.dates.compactMap { date in
            guard date.hasTime, let interval = calendar.dateInterval(of: .minute, for: date.start) else { return nil }
            return interval.start..<interval.end
        }

        // Заголовок черновика не подходит для поиска по адресу, ссылке
        // или второй строке. Оставляем весь ввод, кроме найденных сроков.
        let residue = CaptureParser.removing(parsed.dateOmissions, from: text, separator: " ")
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,!?。！？、，:：—–-;；«»“”()[]{}<>"))
        let raw = residue.trimmingCharacters(in: edges)
        let content = CaptureParser.droppingCommand(raw)
        var seen = Set<String>()
        terms = MailSearchQuery.tokens(content.isEmpty ? raw : content).compactMap { token in
            let term = MailSearchQuery.fold(token.trimmingCharacters(in: edges))
            return !term.isEmpty && seen.insert(term).inserted ? term : nil
        }
        phrase = terms.joined(separator: " ")
    }

    /// Отпуск или ночное дежурство попадает в каждый затронутый день.
    /// При открытии нужен именно запрошенный день, даже в середине отпуска.
    public func matchingDay(_ document: QuickDocument) -> Date? {
        guard let start = document.date else { return nil }
        return days.first { day in
            day.contains(start) || (start < day.lowerBound && (document.end ?? start) > day.lowerBound)
        }?.lowerBound
    }

    /// Дата вместе с текстом повышает совпадения нужного дня, но сохраняет
    /// одноимённые дела других дней. Одна дата ограничивает выдачу этим днём.
    public func score(_ document: QuickDocument) -> Int? {
        var bonus = 0
        if !days.isEmpty, let date = document.date, matchingDay(document) != nil {
            bonus = times.contains { $0.contains(date) } ? 50 : 40
        }
        guard !terms.isEmpty else {
            guard bonus > 0 else { return nil }
            switch document.kind {
            case .event, .reminder: return 20 + bonus
            case .note: return 10 + bonus
            case .mail: return bonus
            }
        }

        var title = 0, subtitle = 0
        for term in terms {
            if document.foldedTitle.range(of: term, options: .literal) != nil {
                title += 1
            } else if document.foldedSubtitle.range(of: term, options: .literal) != nil {
                subtitle += 1
            } else if document.foldedText.range(of: term, options: .literal) == nil {
                return nil
            }
        }
        // Все слова в названии нужного дня важнее точного названия
        // с другого дня, а простое упоминание в тексте — ниже обоих.
        guard title == terms.count else {
            return bonus + 15 + (60 * title + 30 * subtitle) / terms.count
        }
        if document.foldedTitle == phrase { return bonus + 120 }
        if document.foldedTitle.hasPrefix(phrase) { return bonus + 105 }
        if terms.count == 1 || document.foldedTitle.range(of: phrase, options: .literal) != nil { return bonus + 95 }
        return bonus + 85
    }

    public func ranked(_ documents: [QuickDocument], limit: Int) -> [QuickDocument] {
        guard limit > 0, !terms.isEmpty || !days.isEmpty else { return [] }
        var matches: [(index: Int, score: Int, distance: TimeInterval)] = []
        for index in documents.indices {
            if Task.isCancelled { return [] }
            let document = documents[index]
            guard let score = score(document) else { continue }
            let distance = document.date.map { abs($0.timeIntervalSince(reference)) } ?? .infinity
            matches.append((index, score, distance))
        }
        matches.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.distance < $1.distance
        }
        var seen: [QuickDocument.Kind: Set<String>] = [:]
        var results: [QuickDocument] = []
        for match in matches {
            let document = documents[match.index]
            if seen[document.kind, default: []].insert(document.id).inserted {
                results.append(document)
                if results.count == limit { break }
            }
        }
        return results
    }
}
