import Foundation

/// Письмо, на которое отвечают, и предыдущие реплики его цепочки.
/// В чате по людям рядом могут оказаться совсем другие темы.
public enum MailCompletionHistory {
    public static func texts(for anchor: TimelineItem, original: String?, among known: [TimelineItem],
                             provider: any MailProvider,
                             include: @Sendable (TimelineItem) -> Bool) async -> [String] {
        guard let info = anchor.mail, !info.movedAway, !Task.isCancelled else { return [] }
        var candidates = [anchor]
        if info.inReplyTo != nil || !info.references.isEmpty {
            // Сначала берём открытую переписку. Дешифровать заголовки всех
            // папок ради каждого ответа на уже показанное письмо дорого.
            candidates += ancestors(of: anchor, among: known, include: include)
            if candidates.count == 1, !Task.isCancelled {
                let local = await provider.localMessages()
                guard !Task.isCancelled else { return [] }
                candidates += ancestors(of: anchor, among: local + known, include: include)
            }
        }
        var texts: [String] = []
        for item in candidates.prefix(5) {
            guard !Task.isCancelled else { return [] }
            var value = item.id == anchor.id ? original ?? "" : ""
            if value.isEmpty {
                value = await provider.cachedExcerpt(of: item.id) ?? item.mail?.snippet ?? ""
            }
            let text = ReplyHistory.stripQuoted(String(value.prefix(4000)))
            if !text.isEmpty, !texts.contains(text) { texts.append(text) }
            if texts.count == 3 { break }
        }
        return texts
    }

    /// Общая тема и те же участники не гарантируют, что речь идёт об
    /// одном и том же. Даже в открытой цепочке бывают параллельные ответы.
    private static func ancestors(of anchor: TimelineItem, among items: [TimelineItem],
                                  include: @Sendable (TimelineItem) -> Bool) -> [TimelineItem] {
        guard let info = anchor.mail else { return [] }
        var index: [String: TimelineItem] = [:]
        for item in items {
            guard !Task.isCancelled else { return [] }
            guard item.time < anchor.time, let mail = item.mail, mail.accountID == info.accountID,
                  !mail.movedAway, let id = mail.messageID.map(ThreadGrouping.normalize), !id.isEmpty,
                  index[id] == nil, include(item) else { continue }
            index[id] = item
        }
        var result: [TimelineItem] = []
        var visited = Set([info.messageID].compactMap { $0 }.map(ThreadGrouping.normalize))
        var pending = info.references + [info.inReplyTo].compactMap { $0 }
        while result.count < 4, let reference = pending.popLast() {
            let id = ThreadGrouping.normalize(reference)
            guard visited.insert(id).inserted, let item = index[id], let mail = item.mail else { continue }
            result.append(item)
            pending += mail.references
            if let parent = mail.inReplyTo { pending.append(parent) }
        }
        return result
    }
}
