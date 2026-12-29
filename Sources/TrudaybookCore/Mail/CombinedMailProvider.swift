import Foundation

/// Несколько ящиков как один источник почты.
///
/// Таймлайн, «Не разобрано» и поиск общие. Открыть, ответить и переложить
/// в архив письмо можно только в его ящике: ящик берётся из идентификатора
/// письма (`MailItemID`).
///
/// Папки получают приставку ящика: `<ящик>:<папка>`. Когда ящиков больше
/// одного, первыми идут общие «Входящие», «Отправленные» и «Архив» —
/// в них письма всех ящиков вместе.
public final class CombinedMailProvider: MailProvider {
    public struct Box: Sendable {
        public let accountID: String
        /// Адрес ящика — для заголовков и подписей.
        public let name: String
        public let provider: any MailProvider

        public init(accountID: String, name: String, provider: any MailProvider) {
            self.accountID = accountID
            self.name = name
            self.provider = provider
        }
    }

    public enum Failure: LocalizedError, Equatable {
        case unknownAccount

        public var errorDescription: String? {
            String(localized: "Ящик этого письма отключён")
        }
    }

    public let boxes: [Box]
    public let displayName: String
    public let ownAddresses: Set<String>

    /// Общие папки — только эти три: в остальных смешивать ящики незачем.
    static let sharedRoles: [MailFolder.Role] = [.inbox, .sent, .archive]
    static let sharedPrefix = "all:"

    public init(_ boxes: [Box]) {
        self.boxes = boxes
        displayName = boxes.count == 1 ? boxes[0].name : Self.boxesTitle(boxes.count)
        ownAddresses = boxes.reduce(into: []) { $0.formUnion($1.provider.ownAddresses) }
    }

    /// «2 ящика», «5 ящиков».
    public static func boxesTitle(_ count: Int) -> String {
        let tens = count % 100, ones = count % 10
        let word: String
        if (11...14).contains(tens) {
            word = String(localized: "ящиков")
        } else if ones == 1 {
            word = String(localized: "ящик")
        } else if (2...4).contains(ones) {
            word = String(localized: "ящика")
        } else {
            word = String(localized: "ящиков")
        }
        return "\(count) \(word)"
    }

    // MARK: - Письма

    public func messages(from: Date, to: Date) async throws -> [TimelineItem] {
        try await gather(boxes) { try await $0.provider.messages(from: from, to: to) }
    }

    public func dashboardMessages(from: Date, to: Date) async throws -> [TimelineItem] {
        var items: [TimelineItem] = []
        for box in boxes {
            try Task.checkCancellation()
            items += try await box.provider.dashboardMessages(from: from, to: to)
        }
        return items.sorted { $0.time > $1.time }
    }

    public func body(of itemID: String) async throws -> MailBody {
        try await box(ofItem: itemID).provider.body(of: itemID)
    }

    public func peekBody(of itemID: String) async throws -> MailBody {
        try await box(ofItem: itemID).provider.peekBody(of: itemID)
    }

    public func cachedExcerpt(of itemID: String) async -> String? {
        guard let box = try? box(ofItem: itemID) else { return nil }
        return await box.provider.cachedExcerpt(of: itemID)
    }

    public func setRead(_ read: Bool, itemID: String) async throws {
        try await box(ofItem: itemID).provider.setRead(read, itemID: itemID)
    }

    public func markAllRead(inFolder folderID: String) async throws {
        // Сначала проверяем состав общей папки во всех ящиках.
        let targets = try await resolve(folderID, requireAll: true)
        var firstError: Error?
        for target in targets {
            try Task.checkCancellation()
            do { try await target.box.provider.markAllRead(inFolder: target.folder) }
            catch { firstError = firstError ?? error }
        }
        if let firstError { throw firstError }
    }

    public func respond(to itemID: String, invitation: Invitation, response: InvitationResponse, comment: String?) async throws {
        try await box(ofItem: itemID).provider.respond(to: itemID, invitation: invitation, response: response, comment: comment)
    }

    public func archive(_ itemID: String) async throws {
        try await box(ofItem: itemID).provider.archive(itemID)
    }

    public func trash(_ itemID: String) async throws {
        try await box(ofItem: itemID).provider.trash(itemID)
    }

    public func moveToInbox(_ itemID: String, messageID: String?) async throws {
        try await box(ofItem: itemID).provider.moveToInbox(itemID, messageID: messageID)
    }

    public func moveMessage(_ item: TimelineItem, to folderID: String) async throws -> TimelineItem? {
        let box = try box(ofItem: item.id)
        // Общие папки годятся только для просмотра. Получатель операции —
        // конкретная папка того же ящика, откуда взято письмо.
        guard let target = Self.parseFolder(folderID), target.account == box.accountID,
              target.account == item.mail?.accountID, !target.folder.isEmpty else { throw Failure.unknownAccount }
        return try await box.provider.moveMessage(item, to: target.folder)
    }

    public func send(_ mail: OutgoingMail, replyingTo itemID: String?) async throws {
        let box: Box
        if let accountID = mail.accountID {
            guard let chosen = boxes.first(where: { $0.accountID == accountID }) else { throw Failure.unknownAccount }
            box = chosen
        } else if let itemID {
            box = try self.box(ofItem: itemID)
        } else if let first = boxes.first {
            box = first
        } else {
            throw Failure.unknownAccount
        }
        // Пометку «отвечено» ставит ящик, куда пришло письмо. Если ответ
        // уходит с другого ящика, пометить исходное ему нечем.
        let sameBox = itemID.flatMap(MailItemID.account(of:)) == box.accountID
        try await box.provider.send(mail, replyingTo: sameBox ? itemID : nil)
    }

    // MARK: - Черновики

    /// Метка черновика — с ящиком: `ящик\u{1}метка ящика`.
    static func draftHandle(_ accountID: String, _ inner: String) -> String { "\(accountID)\u{1}\(inner)" }

    static func splitDraftHandle(_ handle: String) -> (account: String, inner: String)? {
        guard let separator = handle.firstIndex(of: "\u{1}") else { return nil }
        return (String(handle[..<separator]), String(handle[handle.index(after: separator)...]))
    }

    public func saveDraft(_ mail: OutgoingMail) async throws -> String {
        let accountID = mail.accountID ?? boxes.first?.accountID
        guard let box = boxes.first(where: { $0.accountID == accountID }) else { throw Failure.unknownAccount }
        var inner = mail
        let previous = mail.draftHandle.flatMap(Self.splitDraftHandle)
        inner.draftHandle = previous?.account == box.accountID ? previous?.inner : nil
        let saved = try await box.provider.saveDraft(inner)
        // Сменили ящик «от» — прежняя версия лежит в другом ящике.
        if let previous, previous.account != box.accountID {
            try? await deleteDraft(Self.draftHandle(previous.account, previous.inner))
        }
        return Self.draftHandle(box.accountID, saved)
    }

    public func deleteDraft(_ handle: String) async throws {
        guard let (account, inner) = Self.splitDraftHandle(handle),
              let box = boxes.first(where: { $0.accountID == account }) else { throw Failure.unknownAccount }
        try await box.provider.deleteDraft(inner)
    }

    public func draftHandle(of itemID: String) async -> String? {
        guard let box = try? box(ofItem: itemID), let inner = await box.provider.draftHandle(of: itemID) else { return nil }
        return Self.draftHandle(box.accountID, inner)
    }

    // MARK: - Папки

    public func folders() async throws -> [MailFolder] {
        let many = boxes.count > 1
        // `gather` возвращает папки в порядке ящиков, внутри — как их отдал ящик.
        let byBox = try await gather(boxes) { box in
            let folders = try await box.provider.folders().map { folder in
                var folder = folder
                folder.id = Self.folderID(account: box.accountID, folder: folder.id)
                if many { folder.accountName = box.name }
                return folder
            }
            return [folders]
        }
        let own = byBox.flatMap { $0 }
        guard many else { return own }
        let shared = Self.sharedRoles.compactMap { role -> MailFolder? in
            // Состав общей папки совпадает с resolve: по одной папке роли из каждого ящика.
            let sources = byBox.compactMap { $0.first { $0.role == role } }
            guard !sources.isEmpty else { return nil }
            func sum(_ field: KeyPath<MailFolder, Int?>) -> Int? {
                let values = sources.compactMap { $0[keyPath: field] }
                return byBox.count == boxes.count && values.count == sources.count ? values.reduce(0, +) : nil
            }
            return MailFolder(id: Self.sharedPrefix + role.rawValue, name: Self.sharedTitle(role), role: role,
                              unreadCount: sum(\.unreadCount), totalCount: sum(\.totalCount))
        }
        return shared + own
    }

    public func messages(inFolder folderID: String, limit: Int) async throws -> [TimelineItem] {
        let targets = try await resolve(folderID)
        let items = try await gather(targets) { try await $0.box.provider.messages(inFolder: $0.folder, limit: limit) }
        return Array(items.sorted { $0.time > $1.time }.prefix(limit))
    }

    public func messages(inFolder folderID: String, from: Date, to: Date) async throws -> [TimelineItem] {
        let targets = try await resolve(folderID)
        // При неполной выборке нельзя выдавать частичное число за полное.
        // Сохраняем предыдущий результат карточки, если один ящик не ответил.
        var items: [TimelineItem] = []
        for target in targets {
            items += try await target.box.provider.messages(inFolder: target.folder, from: from, to: to)
        }
        return items.sorted { $0.time > $1.time }
    }

    public func localMessages() async -> [TimelineItem] {
        (try? await gather(boxes) { await $0.provider.localMessages() }) ?? []
    }

    public func search(_ text: String, inFolder folderID: String?, fullText: Bool) async throws -> [TimelineItem] {
        let items: [TimelineItem]
        if let folderID {
            let targets = try await resolve(folderID)
            items = try await gather(targets) { try await $0.box.provider.search(text, inFolder: $0.folder, fullText: fullText) }
        } else {
            items = try await gather(boxes) { try await $0.provider.search(text, inFolder: nil, fullText: fullText) }
        }
        return items.sorted { $0.time > $1.time }
    }

    public func conversationCandidates(subject: String, inFolder folderID: String) async throws -> [TimelineItem] {
        let targets = try await resolve(folderID)
        return try await gather(targets) { try await $0.box.provider.conversationCandidates(subject: subject, inFolder: $0.folder) }
    }

    public func refresh() async throws {
        _ = try await gather(boxes) { box -> [Int] in
            try await box.provider.refresh()
            return []
        }
    }

    public func setChangeHandler(_ handler: @escaping @Sendable () -> Void) async {
        for box in boxes { await box.provider.setChangeHandler(handler) }
    }

    // MARK: - Разбор

    static func folderID(account: String, folder: String) -> String {
        "\(account):\(folder)"
    }

    /// `<ящик>:<папка>` → ящик и папка. Папка последней: в её имени
    /// бывают двоеточия, а в идентификаторе ящика — нет.
    static func parseFolder(_ id: String) -> (account: String, folder: String)? {
        let parts = id.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        return (String(parts[0]), String(parts[1]))
    }

    static func sharedTitle(_ role: MailFolder.Role) -> String {
        switch role {
        case .inbox: return String(localized: "Входящие")
        case .sent: return String(localized: "Отправленные")
        case .archive: return String(localized: "Архив")
        default: return role.rawValue
        }
    }

    private func box(ofItem itemID: String) throws -> Box {
        guard let account = MailItemID.account(of: itemID),
              let box = boxes.first(where: { $0.accountID == account }) else { throw Failure.unknownAccount }
        return box
    }

    private struct Target: Sendable {
        let box: Box
        let folder: String
    }

    /// Какие папки каких ящиков стоят за идентификатором: одна папка
    /// одного ящика или папка этой роли в каждом ящике.
    private func resolve(_ folderID: String, requireAll: Bool = false) async throws -> [Target] {
        if folderID.hasPrefix(Self.sharedPrefix) {
            let role = MailFolder.Role(rawValue: String(folderID.dropFirst(Self.sharedPrefix.count)))
            return try await gather(boxes, requireAll: requireAll) { box -> [Target] in
                let match = try await box.provider.folders().first { $0.role == role }
                return match.map { [Target(box: box, folder: $0.id)] } ?? []
            }
        }
        guard let (account, folder) = Self.parseFolder(folderID),
              let box = boxes.first(where: { $0.accountID == account }) else { throw Failure.unknownAccount }
        return [Target(box: box, folder: folder)]
    }

    /// Выполнить работу во всех ящиках сразу и сложить результаты
    /// в порядке ящиков.
    ///
    /// Один недоступный ящик не должен прятать письма остальных: ошибка
    /// выбрасывается, только если не ответил ни один. О сбое конкретного
    /// ящика сообщает его строка состояния.
    private func gather<Source: Sendable, T: Sendable>(
        _ sources: [Source],
        requireAll: Bool = false,
        _ work: @escaping @Sendable (Source) async throws -> [T]
    ) async throws -> [T] {
        guard !sources.isEmpty else { return [] }
        let results = await withTaskGroup(of: (Int, Result<[T], Error>).self) { group in
            for (index, source) in sources.enumerated() {
                group.addTask {
                    do {
                        return (index, .success(try await work(source)))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            var collected: [(Int, Result<[T], Error>)] = []
            for await result in group { collected.append(result) }
            return collected.sorted { $0.0 < $1.0 }.map(\.1)
        }
        var items: [T] = []
        var succeeded = false
        var firstError: Error?
        for result in results {
            switch result {
            case .success(let found):
                items += found
                succeeded = true
            case .failure(let error):
                firstError = firstError ?? error
            }
        }
        if requireAll || !succeeded, let firstError { throw firstError }
        return items
    }
}
