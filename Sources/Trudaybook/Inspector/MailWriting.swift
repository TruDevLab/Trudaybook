import SwiftUI
import TrudaybookCore

/// Один запрос на редактор. Команда из контекстного меню не должна
/// опередить шаблон, который уже готовится через панель инструментов.
@MainActor
final class MailWriting: ObservableObject {
    @Published private(set) var progress: String?
    @Published private(set) var problem: String?
    @Published private(set) var review: MailReviewReport?
    private var task: Task<Void, Never>?

    func cancel() {
        task?.cancel()
        task = nil
        progress = nil
        problem = nil
        review = nil
    }

    func invalidateReview() {
        guard let report = review, !report.stale else { return }
        task?.cancel()
        task = nil
        progress = nil
        review = MailReviewReport(issues: [], stale: true)
    }

    func check(editor: RichTextController, model: AppModel, signature: String?, subject: String,
               hasRecipients: Bool, attachments: [MailBody.Attachment], item: TimelineItem?,
               replyID: String?, quote: OutgoingMail.Quote?) {
        guard task == nil, let view = editor.textView, view.isEditable else { return }
        let before = editor.attributed
        let request = MailReviewRequest(text: before, signature: signature, subject: subject,
                                        hasRecipients: hasRecipients, attachments: attachments, item: item,
                                        replyID: replyID, quote: quote, model: model)
        problem = nil
        review = request.preliminary
        progress = String(localized: "Проверяю письмо…")
        let probe = model.options.reviewSample != nil
        if probe { model.demoWritingBusy = true }
        task = Task { [weak view] in
            var checkUndo = false
            defer { if probe && !checkUndo { model.demoWritingBusy = false } }
            let report = await request.evaluate(model: model) { partial in
                if !Task.isCancelled { self.review = partial }
            }
            if model.options.demo && model.options.reviewSample == "apply" {
                // Щелчок по результату происходит уже после загрузки письма.
                // В одной группе AppKit отменил бы вместе с ним и вставку подписи.
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard !Task.isCancelled else { return }
            let unchanged = view != nil && view === editor.textView && editor.attributed.isEqual(to: before)
            if probe { report.logProbe(unchanged: unchanged) }
            task = nil
            progress = nil
            review = unchanged ? report : MailReviewReport(issues: [], stale: true)
            if unchanged, model.options.demo, model.options.reviewSample == "apply",
               let suggestion = report.suggestion, let target = suggestion.target(in: editor),
               editor.replace(target, with: suggestion.text) {
                checkUndo = true
                finish(model, editor: editor, sample: before)
            }
        }
    }

    func connect(_ editor: RichTextController, model: AppModel) {
        guard model.aiEnabled else { editor.onRewrite = nil; cancel(); return }
        editor.onRewrite = { [weak self, weak editor, weak model] action in
            guard let self, let editor, let model, editor.hasSelection else { return }
            self.rewrite(action, editor: editor, model: model)
        }
    }

    func rewrite(_ action: ModelPrompts.Rewrite, editor: RichTextController, model: AppModel,
                 signature: String? = nil, whole: Bool = false) {
        guard task == nil, model.aiEnabled, let view = editor.textView, view.isEditable else { return }
        review = nil
        let range: NSRange?
        if whole {
            guard let body = MailModel.writingRange(in: view.string, signature: signature) else {
                problem = String(localized: "Выделите текст письма, который нужно изменить.")
                return
            }
            range = body
        } else {
            range = nil
        }
        guard let target = editor.rewriteTarget(in: range) else {
            problem = String(localized: "Выделите простой текст без встроенных ссылок, изображений и таблиц.")
            return
        }
        let sample = model.demoWritingBusy ? editor.attributed : nil
        problem = nil
        progress = String(localized: "Модель правит текст…")
        task = Task {
            let result = await model.rewrite(target.text, action)
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let text):
                if !editor.replace(target, with: text) {
                    problem = String(localized: "Текст поменяли, пока модель работала, — выделите его и попробуйте снова.")
                }
            case .failure(let error): problem = error.message
            }
            finish(model, editor: editor, sample: sample)
        }
    }

    func template(for item: TimelineItem, editor: RichTextController, model: AppModel) {
        guard task == nil, model.aiEnabled, let view = editor.textView, view.isEditable else { return }
        review = nil
        let before = editor.attributed
        problem = nil
        progress = String(localized: "Модель читает переписку…")
        task = Task { [weak view] in
            let result = await model.prepareReplyTemplate(for: item)
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let text):
                if let view, view === editor.textView, view.isEditable, editor.attributed.isEqual(to: before) {
                    editor.insertTemplate(text)
                } else {
                    problem = String(localized: "Пока готовился шаблон, письмо изменилось. Черновик сохранён без вставки шаблона.")
                }
            case .failure(let error): problem = error.message
            }
            finish(model, editor: editor, sample: before)
        }
    }

    func suggestSubject(_ subject: Binding<String>, editor: RichTextController, signature: String?, model: AppModel) {
        guard task == nil, model.aiEnabled, subject.wrappedValue.isEmpty,
              let view = editor.textView, view.isEditable else { return }
        review = nil
        let before = view.string
        guard let range = MailModel.writingRange(in: before, signature: signature) else {
            problem = String(localized: "Сначала напишите текст письма.")
            return
        }
        let body = (before as NSString).substring(with: range)
        let prompt = ModelPrompts.subject(body, language: AppLanguage.code)
        problem = nil
        progress = String(localized: "Подбираю тему…")
        task = Task { [weak view] in
            let result = await model.ai.complete(prompt, purpose: "тема письма", precise: true,
                                                 format: CaptureWriting.format(.event))
            guard !Task.isCancelled else { return }
            defer {
                task = nil
                progress = nil
                if model.demoWritingBusy {
                    DebugLog.write("проба темы письма: тема заполнена \(!subject.wrappedValue.isEmpty), текст сохранён \(view?.string == before)")
                    model.demoWritingBusy = false
                }
            }
            guard let view, view === editor.textView, view.string == before, subject.wrappedValue.isEmpty else { return }
            switch result {
            case .success(let answer):
                if let title = ModelPrompts.subjectText(answer, source: body) {
                    subject.wrappedValue = title
                } else {
                    problem = String(localized: "Не удалось подобрать тему. Введите её вручную.")
                }
            case .failure(let issue): problem = issue.message
            }
        }
    }

    private func finish(_ model: AppModel, editor: RichTextController, sample: NSAttributedString?) {
        task = nil
        progress = nil
        guard model.options.demo, model.demoWritingBusy, let sample else { return }
        // Завершить группу отмены AppKit перед проверкой. В журнале только
        // результат, содержимое письма остаётся в тестовом окне.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [self] in
            defer { model.demoWritingBusy = false }
            guard problem == nil, let view = editor.textView, let undo = editor.undoManager(for: view),
                  undo.canUndo, !editor.attributed.isEqual(to: sample) else {
                DebugLog.write("проба правки письма: нет замены")
                return
            }
            let after = editor.attributed
            undo.undo()
            let restored = editor.attributed.isEqual(to: sample)
            if undo.canRedo { undo.redo() }
            DebugLog.write("проба правки письма: отмена \(restored), повтор \(editor.attributed.isEqual(to: after))")
        }
    }

    func probe(_ editor: RichTextController, item: TimelineItem?, signature: String?, subject: Binding<String>? = nil, model: AppModel) {
        guard model.options.demo, model.options.snapshotPath != nil, task == nil else { return }
        if model.options.template, let item, item.kind == .mail {
            template(for: item, editor: editor, model: model)
        } else if let subject, model.options.subjectSample {
            suggestSubject(subject, editor: editor, signature: signature, model: model)
        } else if let action = model.options.rewriteSample, let view = editor.textView,
                  view.string.hasPrefix(Demo.writingSample(for: action)) {
            model.demoWritingBusy = true
            if action == .fix {
                view.setSelectedRange(NSRange(location: 0, length: Demo.writingSample(for: action).utf16.count))
                editor.onRewrite?(action)
            } else {
                rewrite(action, editor: editor, model: model, signature: signature, whole: true)
            }
        }
        model.demoWritingBusy = task != nil
    }
}

struct MailWritingMenu: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var writing: MailWriting
    @ObservedObject var editor: RichTextController
    var item: TimelineItem?
    var signature: String?
    var subject: Binding<String>?
    var compact = false
    let check: () -> Void

    var body: some View {
        if writing.progress != nil && writing.review == nil {
            Button { writing.cancel() } label: {
                Image(systemName: "stop.circle").frame(width: ControlMetrics.groupItem, height: ControlMetrics.groupItem)
            }
            .buttonStyle(ToolbarPressStyle())
            .labelHelp(String(localized: "Остановить"))
        } else if model.aiEnabled {
            Menu {
                Button(action: check) { Label("Проверить письмо", systemImage: "checklist") }
                Divider()
                if let subject, subject.wrappedValue.isEmpty {
                    Button { writing.suggestSubject(subject, editor: editor, signature: signature, model: model) } label: {
                        Label("Предложить тему", systemImage: "textformat")
                    }
                    Divider()
                }
                if let item, item.kind == .mail {
                    Button { writing.template(for: item, editor: editor, model: model) } label: {
                        Label("Подготовить шаблон ответа", systemImage: "text.bubble")
                    }
                    Divider()
                }
                let whole = !editor.hasSelection
                Section(whole ? String(localized: "Текст письма без подписи") : String(localized: "Выделенный текст")) {
                    ForEach(ModelPrompts.Rewrite.allCases, id: \.self) { action in
                        Button {
                            writing.rewrite(action, editor: editor, model: model, signature: signature, whole: whole)
                        } label: { Label(action.title, systemImage: action.symbol) }
                    }
                }
            } label: {
                if compact {
                    Image(systemName: "sparkles")
                        .font(.app(.large, weight: .medium))
                        .frame(width: ControlMetrics.groupItem, height: ControlMetrics.groupItem)
                        .background(Fill.subtle, in: Circle())
                } else {
                    Label("ИИ", systemImage: "sparkles").frame(minHeight: ControlMetrics.fieldHeight)
                }
            }
            .menuStyle(.borderlessButton)
            .disabled(writing.progress != nil)
            .menuIndicator(compact ? .hidden : .automatic)
            .fixedSize()
            .labelHelp(String(localized: "Проверить письмо или изменить текст с помощью ИИ на этом Mac."))
        } else if compact {
            Button(action: check) {
                Image(systemName: "checklist")
                    .frame(width: ControlMetrics.groupItem, height: ControlMetrics.groupItem)
                    .background(Fill.subtle, in: Circle())
            }
            .buttonStyle(ToolbarPressStyle())
            .labelHelp(String(localized: "Проверить письмо"))
            .disabled(writing.progress != nil)
        }
    }
}

struct MailWritingStatus: View {
    @ObservedObject var writing: MailWriting
    let editor: RichTextController
    let check: () -> Void
    let handle: (MailChecks.Issue) -> Void

    var body: some View {
        if let review = writing.review {
            MailReviewPanel(report: review, progress: writing.progress, editor: editor,
                            check: check, handle: handle, close: writing.cancel)
        } else if let message = writing.progress {
            HStack(spacing: Space.md) {
                ProgressView().controlSize(.small)
                Text(message).font(.caption).foregroundStyle(Palette.secondaryText)
            }
        } else if let message = writing.problem {
            HStack(spacing: Space.md) {
                InlineNotice(message).font(.callout)
                Button { writing.cancel() } label: { Image(systemName: "xmark") }
                    .buttonStyle(ToolbarPressStyle())
                    .labelHelp(String(localized: "Закрыть"))
            }
        }
    }
}
