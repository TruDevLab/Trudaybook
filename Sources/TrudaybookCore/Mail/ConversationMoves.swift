import Foundation

/// При переносе UID меняется, иногда раньше, чем приходит обновление списка
/// папки. До следующего открытия ящика сохраняем только заголовки этих писем.
public struct ConversationMoves: Sendable {
    private var letters: [String: TimelineItem] = [:]
    private var pending: [String: MailFolder] = [:]
    private var unconfirmedIDs: [String: MailFolder] = [:]
    private var identities: [String: String] = [:]
    private var retiredIDs: Set<String> = []

    public init() {}

    public var context: [TimelineItem] { Array(letters.values) }
    public func item(_ id: String) -> TimelineItem? { letters[id] }
    public func identity(_ id: String) -> String { identities[id] ?? id }
    public func destination(_ id: String) -> MailFolder? { pending[id] ?? unconfirmedIDs[id] }
    public var pendingIDs: Dictionary<String, MailFolder>.Keys { pending.keys }
    public func isPending(_ id: String) -> Bool { pending[id] != nil }
    public func needsSync(_ id: String) -> Bool { unconfirmedIDs[id] != nil }

    /// Подтверждение может оставаться открытым, пока другой перенос
    /// меняет UID письма или его папку в тестовом ящике.
    public func canMove(_ item: TimelineItem) -> Bool {
        guard let info = item.mail, !info.movedAway, MailItemID.account(of: item.id) == info.accountID,
              !retiredIDs.contains(item.id), destination(item.id) == nil else { return false }
        guard let current = letters[item.id]?.mail else { return true }
        return current.mailboxID == info.mailboxID && current.messageID == info.messageID
    }

    /// Состав цепочки определён до выбора папок. Отправленные показываем
    /// в подтверждении отдельной группой, чтобы их можно было оставить.
    public func archiveCandidates(_ chain: [TimelineItem], origin: (TimelineItem) -> MailFolder?) -> [TimelineItem] {
        guard let account = chain.first?.mail?.accountID, chain.allSatisfy({
            $0.mail?.accountID == account && MailItemID.account(of: $0.id) == account
        }) else { return [] }
        var seen = Set<String>()
        return chain.filter { item in
            guard canMove(item), let folder = origin(item),
                  [.inbox, .sent, .other].contains(folder.role) else { return false }
            return seen.insert(item.id).inserted
        }
    }

    public mutating func begin(_ items: [TimelineItem], to folder: MailFolder) {
        for item in items { begin(item, to: folder) }
    }

    public mutating func begin(_ item: TimelineItem, to folder: MailFolder) {
        pending[item.id] = folder
        letters[item.id] = item
    }

    public mutating func cancel(_ ids: [String]) {
        for id in ids where isPending(id) { cancel(id) }
    }

    public mutating func cancel(_ id: String) {
        pending[id] = nil
        if identities[id] == nil { letters[id] = nil }
    }

    public mutating func finish(_ id: String, moved: TimelineItem?) {
        guard let folder = pending.removeValue(forKey: id) else { return }
        guard let moved else {
            // Старый номер можно использовать для чтения кэша, но повторять
            // перенос или менять флаги по нему уже нельзя.
            unconfirmedIDs[id] = folder
            return
        }
        let stable = identity(id)
        if id != moved.id { retiredIDs.insert(id) }
        letters[id] = nil
        identities[id] = nil
        letters[moved.id] = moved
        identities[moved.id] = stable
    }

    public mutating func setRead(_ read: Bool, id: String) {
        guard case .mail(var info) = letters[id]?.detail else { return }
        info.isRead = read
        letters[id]?.detail = .mail(info)
    }
}
