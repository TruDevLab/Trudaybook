import Foundation
import TrudaybookCore

/// Строка слева, раскрытая тема и адресат ответа — три независимых выбора.
/// Смотреть переписку можно и тогда, когда исходное письмо вне текущей папки.
struct ChatContext {
    struct Chain {
        let id = UUID()
        var anchor: TimelineItem
        var letters: [TimelineItem]
        var priorReply: TimelineItem?
        var loading = true
        var incomplete = false
    }

    var chain: Chain?
    var reply: TimelineItem?
    var focus: UUID?

    struct ArchiveRequest: Identifiable {
        let id = UUID()
        let anchors: [TimelineItem]
        let includeSent: Bool
    }

    struct ArchivePreview: Identifiable {
        let id = UUID()
        let subject: String
        let letters: [TimelineItem]
        let sent: Set<String>
        let incomplete: Bool

        func selected(includingSent: Bool) -> [TimelineItem] {
            includingSent ? letters : letters.filter { !sent.contains($0.id) }
        }
    }

    mutating func replace(_ id: String, with moved: TimelineItem) {
        if reply?.id == id { reply = moved }
        if chain?.priorReply?.id == id { chain?.priorReply = moved }
        if chain?.anchor.id == id { chain?.anchor = moved }
        if let index = chain?.letters.firstIndex(where: { $0.id == id }) {
            chain?.letters[index] = moved
        }
    }
}

extension AppModel {
    var chatReplyTarget: TimelineItem? { chatContext.reply ?? chatContext.chain?.anchor ?? selectedItem }

    func resetChatContext() {
        if chatArchiveRequest != nil { chatArchiveRequest = nil }
        chatChainTask?.cancel()
        chatChainTask = nil
        if chatContext.chain != nil || chatContext.reply != nil || chatContext.focus != nil {
            chatContext = ChatContext()
        }
    }

    func replyInChat(to letter: TimelineItem) {
        guard showsMailConversations, let row = selectedItem,
              letter.mail?.accountID == row.mail?.accountID,
              (chatContext.chain?.letters ?? conversation(for: row).items).contains(where: { $0.id == letter.id })
        else { return }
        chatContext.reply = letter
        chatContext.focus = UUID()
    }

    func closeChatChain() {
        guard let chain = chatContext.chain else { return }
        resetChatContext()
        chatContext.reply = chain.priorReply
    }

    func showChatChain(for letter: TimelineItem) {
        guard showsMailConversations, let row = selectedItem, letter.mail?.accountID == row.mail?.accountID else { return }
        let known = conversation(for: row).items
        guard known.contains(where: { $0.id == letter.id }) || chatContext.chain?.anchor.id == letter.id else { return }
        let prior = chatContext.chain?.priorReply ?? chatContext.reply
        let chain = ChatContext.Chain(anchor: letter, letters: [letter], priorReply: prior)
        resetChatContext()
        chatContext.chain = chain
        // Как и у «Найти связанные», запросы к почтовому ящику возможны
        // только после нажатия. Переключение чата отменяет дальнейшие запросы.
        chatChainTask = Task { [weak self] in
            guard let self else { return }
            let result = await loadChatChain(letter, known: known, liveID: chain.id)
            guard !Task.isCancelled, chatContext.chain?.id == chain.id else { return }
            if let result { chatContext.chain?.letters = result.letters }
            chatContext.chain?.incomplete = result?.incomplete ?? true
            chatContext.chain?.loading = false
            chatChainTask = nil
        }
    }

    func listAvailability(of action: ItemAction, for letter: TimelineItem) -> Availability {
        if action == .archive, showsMailConversations, !chatsByPerson, letter.kind == .mail {
            // Даже если одно из писем уже в архиве, в других папках
            // могут быть ответы на него.
            return chatArchive(for: letter) != nil ? .enabled
                : .disabled(String(localized: "на сервере нет папки «Архив»"))
        }
        return availability(of: action, for: letter)
    }

    /// Клавиатура работает с открытой цепочкой, в том числе внутри чата
    /// другого собеседника. Контекстное меню и свайп — со своей строкой.
    func performSelectedAction(_ action: ItemAction) {
        guard let id = selectedID else { return }
        if showsMailConversations, action == .archive, let chain = chatContext.chain {
            requestChatArchive(for: chain.anchor)
        } else if chatsByPerson, action == .archive, let reply = chatContext.reply {
            if let archive = chatArchive(for: reply) { moveChatMessage(reply, to: archive) }
        } else {
            performListAction(action, on: id)
        }
    }

    /// Архив из уведомления или окна письма не расширяем.
    func performListAction(_ action: ItemAction, on id: String) {
        if action == .archive, showsMailConversations, !chatsByPerson, let letter = item(id), letter.kind == .mail {
            requestChatArchive(for: letter)
        } else {
            perform(action, on: id)
        }
    }

    func requestChatArchive(for letter: TimelineItem) { requestChatArchive(for: [letter]) }

    func requestChatArchive(for letters: [TimelineItem]) {
        guard showsMailConversations, chatArchiveRequest == nil, !letters.isEmpty else { return }
        guard letters.allSatisfy({ chatArchive(for: $0) != nil }) else {
            errorMessage = String(localized: "на сервере нет папки «Архив»")
            return
        }
        chatArchivePreview = nil
        chatArchiveRequest = .init(anchors: letters, includeSent: !chatsByPerson)
    }

    func prepareChatArchive(_ request: ChatContext.ArchiveRequest) async {
        guard chatArchivePreview == nil, let first = request.anchors.first else { return }
        var seen = Set<String>()
        var letters: [TimelineItem] = []
        var incomplete = false
        for anchor in request.anchors where !seen.contains(anchor.id) {
            guard !Task.isCancelled, chatArchiveRequest?.id == request.id else { return }
            let known = conversation(for: anchor).items + (chatContext.chain?.letters ?? [])
            let result = await loadChatChain(anchor, known: known)
            guard !Task.isCancelled, chatArchiveRequest?.id == request.id else { return }
            guard let result else {
                chatArchiveRequest = nil
                errorMessage = String(localized: "Список писем изменился. Откройте цепочку и проверьте её ещё раз.")
                return
            }
            incomplete = incomplete || result.incomplete
            letters += chatArchiveCandidates(result.letters).filter { seen.insert($0.id).inserted }
        }
        guard chatArchivePreview == nil, chatArchiveRequest?.id == request.id else { return }
        let sent = letters.filter { chatFolder(for: $0)?.role == .sent }
        let subject = request.anchors.count == 1 ? first.conversationSubject
            : String(localized: "Выбрано цепочек: \(request.anchors.count)")
        chatArchivePreview = .init(subject: subject, letters: letters,
                                   sent: Set(sent.map(\.id)), incomplete: incomplete)
    }

    func confirmChatArchive(_ preview: ChatContext.ArchivePreview, includingSent: Bool) {
        guard showsMailConversations, let request = chatArchiveRequest, preview.id == chatArchivePreview?.id else { return }
        chatArchiveRequest = nil
        let selected = preview.selected(includingSent: includingSent)
        guard !selected.isEmpty else { return }
        let batches = Dictionary(grouping: selected) { $0.mail?.accountID ?? "" }
        guard includingSent || !selected.contains(where: { chatFolder(for: $0)?.role == .sent }),
              batches.values.allSatisfy({ chatArchiveCandidates($0).count == $0.count }) else {
            errorMessage = String(localized: "Список писем изменился. Откройте цепочку и проверьте её ещё раз.")
            return
        }
        if request.anchors.count > 1 { clearMultiSelection() }
        // У каждого ящика собственная папка архива. Отмена одна на всё выделение.
        if batches.count > 1 { undo.beginUndoGrouping() }
        for letters in batches.values { archiveChatChain(letters) }
        if batches.count > 1 { undo.endUndoGrouping() }
    }

    func updateChainAfterMove(_ item: TimelineItem, moved: TimelineItem?) {
        guard let moved else { return }
        chatContext.replace(item.id, with: moved)
    }
}
