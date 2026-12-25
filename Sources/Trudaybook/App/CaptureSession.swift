import SwiftUI
import TrudaybookCore
import TrudaybookMail

/// Состояние одного вызова. Ни общий черновик почты, ни история ассистента
/// не используются до передачи явно подтверждённых полей редактору.
@MainActor
final class CaptureSession: ObservableObject {
    private let model: AppModel
    private(set) var now: Date
    private(set) var mailID: String?
    private(set) var noteFolder = ""
    private(set) var suggestion: CaptureSuggestion?
    private(set) var fromSearch = false
    @Published var external = false
    @Published var source = ""
    @Published var draft: CaptureDraft?
    @Published private(set) var parsing = false
    @Published private(set) var saving = false
    @Published private(set) var writing = false
    @Published private(set) var replacement: (text: String, mailID: String?)?
    @Published private(set) var proposal: CaptureWriting?
    @Published var error: String?
    private var work: Task<Void, Never>?
    private var original: (kind: CaptureKind, title: String, body: String)?

    init(model: AppModel) {
        self.model = model
        now = model.currentTime
    }

    var hasSource: Bool { !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func offerReplacement(text: String, mailID: String?) {
        guard !saving else { return }
        replacement = (text, mailID)
    }

    func replace(_ accept: Bool) {
        guard !saving, let replacement else { return }
        self.replacement = nil
        if accept { start(text: replacement.text, mailID: replacement.mailID) }
    }

    func start(text: String, mailID: String?, parsed: CaptureSuggestion? = nil) {
        guard !saving else { return }
        stop()
        self.mailID = mailID
        noteFolder = model.quickNoteFolder
        fromSearch = parsed != nil
        now = model.currentTime
        error = nil
        suggestion = nil
        draft = nil
        source = text
        guard hasSource else { return }
        // Большую вставку оставляем для правки целиком, не отправляем её
        // незаметно усечённой в календарь или модель.
        guard text.utf8.count <= 64 * 1024 else {
            error = String(localized: "Выберите фрагмент поменьше (до 64 КБ).")
            return
        }
        if let parsed {
            prepare(parsed)
            return
        }
        parsing = true
        let date = now, calendar = model.calendar
        work = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                CaptureParser.parse(text: text, now: date, calendar: calendar)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.prepare(result)
        }
    }

    private func prepare(_ result: CaptureSuggestion) {
        suggestion = result
        parsing = false
        draft = CaptureDraft(suggestion: result, now: now, calendar: model.calendar, minutes: model.newEventMinutes,
                             listID: model.newReminderListID, calendarID: model.newEventCalendarID,
                             accountID: model.newMailAccountID)
    }

    /// При запуске через службу справочники могут прийти позже самого текста.
    /// Пропавший выбранный ID сохраняем, чтобы требовать новый выбор вручную.
    func fillMissingTargets() {
        guard var value = draft, !saving else { return }
        if value.meeting.calendarID == nil { value.meeting.calendarID = model.newEventCalendarID }
        if value.reminder.listID == nil { value.reminder.listID = model.newReminderListID }
        if value.mail.accountID == nil { value.mail.accountID = model.newMailAccountID }
        if value != draft { draft = value }
    }

    func stop() {
        work?.cancel()
        work = nil
        parsing = false
        writing = false
        proposal = nil
        original = nil
    }

    func formulate() {
        guard let draft, !saving, !parsing, !writing else { return }
        stop()
        error = nil
        let ai = model.ai
        if let problem = ai.problem { error = problem; return }
        let text = draft.kind == .note ? draft.noteText : source, kind = draft.kind
        guard text.count <= MailModel.maxText else {
            error = String(localized: "Для ИИ выделите до \(MailModel.maxText) символов.")
            return
        }
        writing = true
        original = (kind, draft.title, kind == .note ? draft.noteText : draft.mail.text)
        let messages = ModelPrompts.capture(text, kind: kind, language: AppLanguage.code)
        work = Task { [weak self] in
            let result = await ai.chat(messages, purpose: "создание из выделения", temperature: LocalAI.preciseTemperature,
                                       format: CaptureWriting.format(kind))
            guard !Task.isCancelled, let self else { return }
            self.writing = false
            switch result {
            case .success(let answer):
                self.proposal = CaptureWriting.parse(answer, kind: kind, source: text)
                if self.proposal == nil {
                    self.error = String(localized: "Не удалось получить подходящий текст. Поля оставлены без изменений.")
                }
            case .failure(let failure): self.error = failure.message
            }
        }
    }

    var canApply: Bool {
        guard let draft, let original, proposal != nil else { return false }
        return !saving && original.kind == draft.kind && original.title == draft.title
            && (draft.kind != .mail || original.body == draft.mail.text)
            && (draft.kind != .note || original.body == draft.noteText)
    }

    func apply() {
        guard canApply, let proposal, var draft else { return }
        draft.title = proposal.title
        if let body = proposal.body { draft.mail.text = body }
        self.draft = draft
        stop()
    }

    func confirm(openEditor: Bool = false) {
        guard let draft, !saving, !parsing, replacement == nil, !writing, proposal == nil else { return }
        let action: CaptureAction
        switch draft.kind {
        case .reminder:
            guard !draft.reminderNeedsChoice else { return }
            action = .reminder(draft.preparedReminder(source: source, mailID: mailID))
        case .event:
            guard !draft.meetingNeedsChoice else { return }
            action = .event(draft.preparedMeeting(source: source), linkConsent: draft.linkConsent, openEditor: openEditor)
        case .mail:
            guard draft.mail.subject.rangeOfCharacter(from: .newlines.union(.controlCharacters)) == nil else {
                error = String(localized: "Тема должна быть в одну строку.")
                return
            }
            action = .mail(draft.mail)
        case .note:
            guard let title = MarkdownNotes.safeTitle(draft.noteTitle),
                  !draft.noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            action = .note(title: title, text: draft.noteText, folder: noteFolder,
                           open: draft.openNote && model.quickNavigationProblem == nil)
        }
        saving = true
        error = nil
        Task {
            do {
                try await model.commitCapture(action)
                saving = false
                CaptureCoordinator.shared?.cancel()
            } catch {
                saving = false
                self.error = MailAccounts.describe(error)
            }
        }
    }
}
