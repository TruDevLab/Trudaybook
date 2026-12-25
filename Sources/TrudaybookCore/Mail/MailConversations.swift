import Foundation

/// Время и последняя реплика — из всей переписки. Открывать и переносить
/// строку можно только по письму из текущей папки или результатов поиска.
public struct MailConversations: Sendable {
    public private(set) var threads: [MailThread] = []
    /// После переноса последнего совпадения диалог остаётся открытым,
    /// хотя в списке исходной папки для него больше нет строки.
    public private(set) var detached: MailThread?
    private var targets: [String: TimelineItem] = [:]
    private var threadByLetter: [String: Int] = [:]

    public init(matches: [TimelineItem], context: [TimelineItem], byPriority: Bool,
                groupByPerson: Bool = false, ownAddresses: Set<String> = [], retaining id: String? = nil) {
        guard !matches.isEmpty || id != nil else { return }
        let hits = Set(matches.map(\.id))
        // Первыми берём совпадения, чтобы копия из другой папки не подменила
        // письмо, найденное пользователем.
        let candidates = Self.unique(matches + context)
        let grouped = groupByPerson
            ? Self.byCorrespondent(candidates, ownAddresses: ownAddresses)
            : ThreadGrouping.conversations(candidates, time: \.time)
        for thread in grouped {
            guard let target = thread.items.first(where: { hits.contains($0.id) }) else {
                if let id, thread.items.contains(where: { $0.id == id }) { detached = thread }
                continue
            }
            threads.append(thread)
            targets[thread.key] = target
        }
        // Приоритет уже учтён в порядке совпадений, который сохраняет группировка.
        if !byPriority { threads.sort { $0.head.time > $1.head.time } }
        for (index, thread) in threads.enumerated() {
            for item in thread.items { threadByLetter[item.id] = index }
        }
    }

    public func target(of thread: MailThread) -> TimelineItem? { targets[thread.key] }

    /// Цепочка без совпадений доступна для чтения, но у неё нет строки списка.
    public func thread(containing id: String) -> MailThread? {
        if let index = threadByLetter[id] { return threads[index] }
        return detached?.items.contains(where: { $0.id == id }) == true ? detached : nil
    }

    static func unique(_ items: [TimelineItem]) -> [TimelineItem] {
        var seen = Set<String>()
        var messageIDs: [String: Set<String>] = [:]
        return items.filter { item in
            guard let mail = item.mail, seen.insert(item.id).inserted else { return false }
            guard let id = mail.messageID.map(ThreadGrouping.normalize), !id.isEmpty else { return true }
            return messageIDs[mail.accountID, default: []].insert(id).inserted
        }
    }

    /// При открытии чата добавляем старые письма из локальных папок.
    /// Они не меняют ни порядок строк в активной папке, ни цель ответа.
    public struct History: Sendable {
        private let ownAddresses: Set<String>
        private var messages: [String: TimelineItem] = [:]
        private var byPerson: [String: [String]] = [:]
        private var byTopic: [String: [String]] = [:]

        public init(_ items: [TimelineItem], ownAddresses: Set<String>, groupByPerson: Bool = true) {
            self.ownAddresses = ownAddresses
            if !groupByPerson {
                // За пределами папки действуют те же правила принадлежности
                // к цепочке. Массив номеров общий для всех её писем (COW).
                let active = items.filter { $0.mail?.movedAway == false }
                for thread in ThreadGrouping.conversations(active, time: \.time) where thread.count > 1 {
                    let ids = thread.items.map(\.id)
                    for item in thread.items {
                        byTopic[item.id] = ids
                        messages[item.id] = item
                    }
                }
                return
            }
            for item in items {
                guard let info = item.mail, !info.movedAway, messages[item.id] == nil else { continue }
                let keys = keys(for: info)
                guard !keys.isEmpty else { continue }
                messages[item.id] = item
                for key in keys { byPerson[key, default: []].append(item.id) }
            }
        }

        // У группового письма одна строка в списке. В истории свой ответ
        // можно найти в чате с любым из прямых адресатов.
        private func keys(for info: MailInfo) -> Set<String> {
            let primary = correspondent(of: info, ownAddresses: ownAddresses)
            guard let key = personKey(primary, account: info.accountID) else { return [] }
            var keys: Set<String> = [key]
            if info.to.count > 1, info.from.normalizedAddress.map(ownAddresses.contains) == true {
                for person in info.to {
                    guard let address = person.normalizedAddress, !ownAddresses.contains(address),
                          let other = personKey(person, account: info.accountID) else { continue }
                    keys.insert(other)
                }
            }
            return keys
        }

        public func letters(in thread: MailThread, excluding excluded: Set<String>,
                            recentSent: [TimelineItem] = []) -> [TimelineItem] {
            if !byTopic.isEmpty {
                var seen = Set<String>()
                var all = thread.items
                for item in thread.items where !seen.contains(item.id) {
                    guard let ids = byTopic[item.id] else { continue }
                    for id in ids where seen.insert(id).inserted && !excluded.contains(id) {
                        if let letter = messages[id] { all.append(letter) }
                    }
                }
                return unique(all).sorted { $0.time > $1.time }
            }
            let recent = recentSent.filter { item in
                guard let info = item.mail, !info.movedAway, info.to.count > 1 else { return false }
                return keys(for: info).contains(thread.key)
            }
            let cached = (byPerson[thread.key] ?? []).compactMap { messages[$0] }
            guard !recent.isEmpty || !cached.isEmpty else { return thread.items }
            let all = thread.items + (recent + cached).filter { !excluded.contains($0.id) }
            return unique(all).sorted { $0.time > $1.time }
        }

        public mutating func setRead(_ read: Bool, id: String) {
            guard case .mail(var original) = messages[id]?.detail else { return }
            original.isRead = read
            messages[id]?.detail = .mail(original)
        }
    }

    private static func personKey(_ person: Person, account: String) -> String? {
        guard let address = person.normalizedAddress, Person.isValidAddress(address) else { return nil }
        return "person:\(account):\(address)"
    }

    /// Общая рассылка не должна связывать личные переписки всех её участников.
    /// У входящего письма берём автора, у своего — одного основного адресата.
    public static func correspondent(of info: MailInfo, ownAddresses: Set<String>) -> Person {
        guard let sender = info.from.normalizedAddress, ownAddresses.contains(sender) else { return info.from }
        var unknown: Person?
        for list in [info.to, info.cc] {
            for person in list {
                guard let address = person.normalizedAddress, Person.isValidAddress(address) else {
                    if unknown == nil { unknown = person }
                    continue
                }
                if !ownAddresses.contains(address) { return person }
            }
        }
        // Без явного адресата (например, только скрытая копия) нельзя
        // причислять письмо к заметкам, отправленным самому себе.
        return unknown ?? info.to.first ?? info.cc.first ?? Person(name: nil, address: nil)
    }

    private static func byCorrespondent(_ items: [TimelineItem], ownAddresses: Set<String>) -> [MailThread] {
        var groups: [String: [TimelineItem]] = [:]
        var order: [String] = []
        for item in items {
            guard let info = item.mail else { continue }
            let person = correspondent(of: info, ownAddresses: ownAddresses)
            // Даже совпадающие имена без адресов могут принадлежать разным людям.
            let key = personKey(person, account: info.accountID) ?? "letter:\(item.id)"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(item)
        }
        return order.map { key in
            MailThread(key: key, items: (groups[key] ?? []).sorted { $0.time > $1.time })
        }
    }
}
