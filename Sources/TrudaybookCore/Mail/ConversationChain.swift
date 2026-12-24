import Foundation

/// В чате собеседника рядом могут лежать несколько независимых тем.
/// В цепочке одного письма, наоборот, могут участвовать и другие люди.
public enum ConversationChain {
    public static func letters(around anchor: TimelineItem, among candidates: [TimelineItem]) -> [TimelineItem] {
        guard let account = anchor.mail?.accountID else { return [] }
        // Текущая копия остаётся целью ответа, даже если на сервере есть
        // копия того же сообщения в другой папке.
        let others = candidates.filter { $0.mail?.accountID == account && $0.mail?.movedAway == false }
        let unique = MailConversations.unique([anchor] + others)
        return ThreadGrouping.conversations(unique, time: \.time).first?.items ?? [anchor]
    }

    /// Отвечать можно на давнюю реплику, за которой уже есть другие ответы.
    /// Опираемся на явный заголовок, а не на соседство или одинаковую тему.
    public static func parents(in letters: [TimelineItem]) -> [String: TimelineItem] {
        var index: [String: [String: TimelineItem]] = [:]
        for item in letters {
            guard let mail = item.mail, let id = mail.messageID.map(ThreadGrouping.normalize), !id.isEmpty else { continue }
            index[mail.accountID, default: [:]][id] = item
        }
        var result: [String: TimelineItem] = [:]
        for item in letters {
            guard let mail = item.mail, let id = mail.inReplyTo.map(ThreadGrouping.normalize),
                  let parent = index[mail.accountID]?[id], parent.id != item.id else { continue }
            result[item.id] = parent
        }
        return result
    }
}
