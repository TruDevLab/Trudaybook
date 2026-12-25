import Foundation
import TrudaybookCore

/// У каждого исходного письма свой ввод. Пока человек не выбрал «Отправить
/// всем», в локальной копии только адресаты из поля «Кому».
@MainActor
final class ConversationDraft: ObservableObject {
    private(set) var id: String
    private let original: OutgoingMail
    @Published var recipients: ConversationRecipients {
        didSet {
            cachedNames = nil
            changed()
        }
    }
    private var cachedNames: (to: String, all: String)?
    var recipientNames: (to: String, all: String) {
        if let cachedNames { return cachedNames }
        let to = Person.formatList(recipients.to)
        let all = recipients.cc.isEmpty ? to : Person.formatList(recipients.to + recipients.cc)
        let names = (to: to, all: all)
        cachedNames = names
        return names
    }

    @Published var recipientInput = ""
    @Published var addingCopy = false
    var reply: OutgoingMail { recipients.applying(to: original) }
    var recipientQuery: String { recipientInput.trimmingCharacters(in: .whitespacesAndNewlines) }
    var recipientsChanged: Bool { recipients != ConversationRecipients(original) || !recipientQuery.isEmpty }
    @Published var richText = NSAttributedString() { didSet { changed() } }
    var text: String { richText.string }
    @Published var files: [MailBody.Attachment] = [] { didSet { changed() } }
    @Published private(set) var sending = false
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var saveFailed = false
    private weak var model: AppModel?
    private var recoveryID: UUID?
    private var pending: Task<Void, Never>?

    init(model: AppModel, id: String, reply: OutgoingMail) {
        self.model = model
        self.id = id
        self.original = reply
        self.recipients = ConversationRecipients(reply)
    }

    var isEmpty: Bool { text.isEmpty && files.isEmpty && !loading && !recipientsChanged }

    func relocate(to newID: String) {
        id = newID
        if recoveryID != nil { saveLocal() }
    }

    func resetRecipients() {
        recipientInput = ""
        addingCopy = false
        recipients = ConversationRecipients(original)
    }

    func canSend(all: Bool) -> Bool {
        // Закрытие окна щелчком снаружи не должно ни добавить адрес
        // без подтверждения, ни позволить отправить письмо без него.
        !sending && !loading && model != nil && recipientQuery.isEmpty
            && ConversationReply.canSend(reply, text: text, files: files, all: all)
    }

    func add(_ urls: [URL]) {
        guard !urls.isEmpty, !sending, !loading else { return }
        loading = true
        Task {
            let loaded = await Task.detached(priority: .userInitiated) {
                urls.filter(\.isFileURL).compactMap(AttachmentFiles.load)
            }.value
            loading = false
            guard model != nil else { return }
            files += loaded
            if loaded.count != urls.count { error = String(localized: "Не все файлы удалось прикрепить.") }
        }
    }

    func send(all: Bool) {
        guard let model, model.showsMailConversations, model.chatReplyTarget?.id == id, canSend(all: all) else { return }
        sending = true
        error = nil
        saveLocal()
        let mail = message(model, all: all)
        Task {
            defer { sending = false }
            if let failure = await model.send(mail, replyingTo: id) {
                error = failure
                if model.chatReplyTarget?.id != id || !model.showsMailConversations { model.errorMessage = failure }
            } else {
                // AppModel.send уже удалил именно эту локальную копию.
                if let recoveryID { model.releaseDraftRecovery(recoveryID) }
                recoveryID = nil
                saveFailed = false
                richText = NSAttributedString()
                files = []
                resetRecipients()
            }
        }
    }

    private func message(_ model: AppModel, all: Bool, forRecovery: Bool = false) -> OutgoingMail {
        let signature = model.richSignatureForDraft(accountID: reply.accountID, isReply: true)
        var mail = ConversationReply.compose(reply, text: richText, files: files, all: all, signature: signature)
        if forRecovery {
            mail.recoveryRichText = NoteRichText.rtf(ConversationReply.body(text: richText, signature: signature), type: .rtfd)
        }
        mail.recoveryID = recoveryID
        return mail
    }

    private func changed() {
        guard let model, !sending else { return }
        error = nil
        pending?.cancel()
        if text.isEmpty && files.isEmpty {
            if let recoveryID {
                model.removeDraftRecovery(recoveryID)
                model.releaseDraftRecovery(recoveryID)
                self.recoveryID = nil
            }
            saveFailed = false
            return
        }
        if recoveryID == nil {
            let key = UUID()
            recoveryID = key
            model.registerDraftRecovery(key) { [weak self] in self?.saveLocal() }
        }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { self?.saveLocal() }
        }
    }

    private func saveLocal() {
        pending?.cancel()
        guard let model, let recoveryID else { return }
        let mail = message(model, all: false, forRecovery: true)
        saveFailed = !model.saveDraftRecovery(.init(id: recoveryID, mail: mail, replyID: id))
    }

    /// После отключения ящика восстановление возможно через меню черновиков.
    func detach() {
        saveLocal()
        if let recoveryID { model?.releaseDraftRecovery(recoveryID) }
        model = nil
    }
}
