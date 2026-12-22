import Foundation

/// Условия карточки применяются к одной выборке, которую видит и список.
public struct DashboardFilter: Codable, Identifiable, Hashable, Sendable {
    public enum Condition: String, Codable, CaseIterable, Sendable {
        case all, unread, read, direct, onlyMe, important, answer, answered, snoozed, attachments, copy, missedCalls
    }

    public var id = UUID()
    public var name: String
    public var condition: Condition
    public var accountID: String?
    public var folderID: String?
    public var query = ""
    public var senders: [Person]?
    public var extraConditions: [Condition]?
    public var matchAny: Bool?
    public var cardAppearance: Condition?
    public var labelID: String?
    public var priorityID: Int?
    public var days = 7

    public init(name: String, condition: Condition, accountID: String? = nil, folderID: String? = nil,
                query: String = "", days: Int = 7) {
        self.name = name
        self.condition = condition
        self.accountID = accountID
        self.folderID = folderID
        self.query = query
        self.days = days
    }

    public var conditions: [Condition] {
        let selected = ([condition] + (extraConditions ?? [])).filter { $0 != .all }
        return selected.isEmpty ? [.all] : selected
    }
    public var primaryCondition: Condition { conditions.first ?? .all }
    public var isPhone: Bool { condition == .missedCalls }

    /// Пропущенные входящие из журнала за выбранный период. Просмотр
    /// журнала не меняет число: это история, а не индикатор новых звонков.
    public func matchesCall(_ call: CallRecord, displayName: String, now: Date) -> Bool {
        guard isPhone, call.isMissed,
              call.start >= now.addingTimeInterval(-Double(days) * 86_400), call.start <= now else { return false }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || displayName.localizedCaseInsensitiveContains(text) ||
            call.number.localizedCaseInsensitiveContains(text)
    }

    public func matches(_ item: TimelineItem, now: Date, local: LocalState?, isRead: Bool,
                        ownAddresses: Set<String>, label: MailLabel? = nil, priority: Priority = .none) -> Bool {
        guard !isPhone, let info = item.mail, accountID == nil || info.accountID == accountID,
              MailSearchQuery(query).matches(item),
              labelID == nil || label?.rawValue == labelID,
              priorityID == nil || priority.rawValue == priorityID else { return false }
        if let senders, !senders.isEmpty {
            guard let address = info.from.normalizedAddress, senders.contains(where: { $0.normalizedAddress == address }) else { return false }
        }
        func isMine(_ person: Person) -> Bool {
            person.normalizedAddress.map { ownAddresses.contains($0) } ?? false
        }
        let incoming = !isMine(info.from)
        let isDirect = incoming && info.to.contains(where: isMine)
        let isOnlyMe = isDirect && info.to.count == 1 && info.cc.isEmpty
        let isCopy = incoming && info.cc.contains(where: isMine)
        let snoozed = local?.snoozedUntil.map { $0 > now } ?? false
        let inPeriod = item.time >= now.addingTimeInterval(-Double(days) * 86_400)
        if folderID == nil, info.movedAway || local?.archivedAt != nil { return false }
        let checks = conditions.map { condition in
            if condition == .snoozed {
                return snoozed && local?.archivedAt == nil && !info.movedAway
            }
            guard inPeriod || (snoozed && conditions.contains(.snoozed)),
                  !snoozed || conditions.contains(.snoozed) else { return false }
            switch condition {
            case .all: return true
            case .unread: return !isRead
            case .read: return isRead
            case .direct: return isDirect
            case .onlyMe: return isOnlyMe
            case .important: return priority == .high
            case .answer: return isDirect && StatusRules.status(of: item, local: local, now: now) == .open
            case .answered:
                return local?.answeredAt != nil || (info.isAnsweredOnServer && local?.reopenedAt == nil)
            case .snoozed, .missedCalls: return false
            case .attachments: return info.hasAttachments
            case .copy: return isCopy
            }
        }
        return matchAny == true ? checks.contains(true) : checks.allSatisfy { $0 }
    }
}
