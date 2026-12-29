import SwiftUI
import TrudaybookCore

struct ConversationComposer: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var draft: ConversationDraft
    let letter: TimelineItem
    let jump: () -> Void
    @StateObject private var editor = RichTextController()
    @StateObject private var writing = MailWriting()
    @ViewState private var focused = false
    @ViewState private var height = ControlMetrics.groupItem
    @ViewState private var formatting = false
    @ViewState private var showRecipients = false
    @ViewState private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            ChatReplyContext(letter: letter, jump: jump)
            if let error = draft.error {
                InlineNotice(error).font(.callout)
            } else if draft.saveFailed {
                InlineNotice(String(localized: "Локальная копия черновика не записана")).font(.callout)
            }
            if !draft.files.isEmpty {
                ScrollView(.horizontal) {
                    AttachmentChips(files: $draft.files)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if formatting {
                RichFormatControls(editor: editor) { EmptyView() }
                    .buttonStyle(.borderless)
                    .transition(Motion.disclosure(anchor: .bottomLeading))
            }
            MailWritingStatus(writing: writing, editor: editor, check: checkMail, handle: fixIssue)
            input
            // Обе раскладки используют одних адресатов. В длинной рассылке
            // сборка подсказок и проверка адресов заметны при смене ширины.
            let names = draft.recipientNames
            let addressButton = recipients(names: names.all)
            let actions = sendButtons(names: names)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.md) {
                    addressButton
                    Spacer(minLength: 0)
                    actions
                }
                VStack(alignment: .leading, spacing: Space.sm) {
                    addressButton
                    actions.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            // Длина изменённого списка может переключить раскладку.
            // Привязка к общей области оставляет редактор открытым.
            .popover(isPresented: $showRecipients, attachmentAnchor: .point(.leading), arrowEdge: .bottom) {
                ConversationRecipientEditor(draft: draft)
            }
        }
        .padding(Space.xl)
        .disabled(draft.sending)
        .modifier(MailTypingSuggestions(editor: editor, ai: model.ai, letter: letter,
                                        quote: draft.reply.quote?.text, subject: draft.reply.subject, signature: nil,
                                        account: draft.reply.accountID, paused: draft.sending || writing.progress != nil))
        .dropDestination(for: URL.self) { urls, _ in
            guard !draft.sending, !draft.loading, urls.contains(where: \.isFileURL) else { return false }
            draft.add(urls)
            return true
        } isTargeted: { targeted = $0 }
        .onAppear {
            writing.connect(editor, model: model)
            if model.options.demo, model.options.snapshotPath != nil {
                DispatchQueue.main.async {
                    if let action = model.options.rewriteSample { draft.richText = NoteRichText.plain(Demo.writingSample(for: action)) }
                    if let sample = model.options.reviewSample { draft.richText = NoteRichText.plain(Demo.reviewDraft(for: sample)) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        guard editor.textView?.window != nil else { return }
                        if model.options.reviewSample != nil { checkMail() }
                        else { writing.probe(editor, item: letter, signature: nil, model: model) }
                    }
                }
            }
        }
        .onChange(of: letter.id) { _, _ in writing.cancel() }
        .onChange(of: draft.richText) { writing.invalidateReview() }
        .onChange(of: draft.files.count) { writing.invalidateReview() }
        .onChange(of: draft.recipients) { writing.invalidateReview() }
        .onChange(of: draft.recipientInput) { writing.invalidateReview() }
        .onChange(of: model.aiEnabled) { _, _ in writing.connect(editor, model: model) }
        .onChange(of: draft.sending) { _, sending in
            if sending { writing.cancel() }
            // После отправки можно сразу набрать следующую реплику. Фокус
            // у поиска или другого окна за время ожидания не забираем.
            if !sending, let window = NSApp.keyWindow as? MainWindow, window.firstResponder === window {
                editor.focus()
            }
        }
        .onChange(of: model.chatContext.focus, initial: true) { _, token in
            guard let token else { return }
            DispatchQueue.main.async {
                guard model.chatContext.focus == token, model.chatReplyTarget?.id == draft.id else { return }
                editor.focus()
                model.chatContext.focus = nil
            }
        }
        .onDisappear {
            writing.cancel()
            editor.onRewrite = nil
            model.releaseEmptyDraft(draft)
        }
    }

    private func checkMail() {
        guard !draft.sending, !draft.loading else { return }
        let valid = !draft.recipients.to.isEmpty && draft.recipientQuery.isEmpty
            && (draft.recipients.to + draft.recipients.cc).allSatisfy(ConversationRecipients.isValid)
        writing.check(editor: editor, model: model, signature: nil, subject: draft.reply.subject,
                      hasRecipients: valid, attachments: draft.files, item: letter,
                      replyID: letter.id, quote: draft.reply.quote)
    }

    private func fixIssue(_ issue: MailChecks.Issue) {
        switch issue {
        case .missingRecipients: showRecipients = true
        case .missingAttachment: draft.add(AttachmentFiles.chooseURLs())
        default: editor.focus()
        }
    }

    private func sendButtons(names: (to: String, all: String)) -> some View {
        HStack(spacing: Space.sm) {
            Button {
                draft.send(all: false)
            } label: {
                Label("Отправить", systemImage: "paperplane.fill")
            }
            .buttonStyle(.borderedProminent)
            .help(String(localized: "Отправить · ⌘↩") + "\n" + names.to)
            .disabled(!draft.canSend(all: false))
            Button("Отправить всем") { draft.send(all: true) }
                .buttonStyle(.bordered)
                .help(names.all)
                .disabled(!draft.canSend(all: true))
        }
        .buttonBorderShape(.capsule)
        .fixedSize()
    }

    private var input: some View {
        HStack(alignment: .bottom, spacing: Space.md) {
            Button {
                draft.add(AttachmentFiles.chooseURLs())
                editor.focus()
            } label: {
                Image(systemName: "plus")
                    .font(.app(.large, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: ControlMetrics.groupItem, height: ControlMetrics.groupItem)
                    .background(Fill.accentSoft, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(ToolbarPressStyle())
            .labelHelp(String(localized: "Прикрепить файлы (или перетащите их сюда)"))
            .disabled(draft.loading)
            Button {
                withAnimation(Motion.quick) { formatting.toggle() }
                editor.focus()
            } label: {
                Image(systemName: "textformat")
                    .font(.app(.large, weight: .medium))
                    .foregroundStyle(formatting ? Color.accentColor : Palette.secondaryText)
                    .frame(width: ControlMetrics.groupItem, height: ControlMetrics.groupItem)
                    .background(formatting ? Fill.accentSoft : Fill.subtle, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(ToolbarPressStyle())
            .labelHelp(formatting ? String(localized: "Скрыть панель форматирования") : String(localized: "Показать панель форматирования"))
            .accessibilityAddTraits(formatting ? .isSelected : [])
            MailWritingMenu(writing: writing, editor: editor, item: letter, compact: true, check: checkMail)
                .disabled(draft.loading)
            ConversationEditor(controller: editor, draft: draft, height: $height, focused: $focused, formatting: $formatting)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .overlay(alignment: .leading) {
                    if draft.text.isEmpty {
                        Text("Сообщение…").foregroundStyle(.tertiary)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .help("↩ — новая строка, ⌘↩ — отправить")
            if draft.sending || draft.loading {
                ProgressView().controlSize(.small).frame(height: ControlMetrics.groupItem)
            }
        }
        .padding(.leading, Space.sm)
        .padding(.trailing, Space.xl)
        .padding(.vertical, Space.sm)
        .background(targeted ? Fill.accentSoft : Fill.faint, in: RoundedRectangle(cornerRadius: Radius.xl))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.xl)
                .strokeBorder(focused || targeted ? Fill.accentStrong : Fill.stroke)
                .allowsHitTesting(false)
        }
    }

    private func recipients(names: String) -> some View {
        let people = draft.recipients
        let pending = !draft.recipientQuery.isEmpty
        return Button { showRecipients = true } label: {
            HStack(spacing: Space.xs) {
                if pending {
                    InlineNotice(String(localized: "Проверьте получателей"))
                } else if let first = people.to.first {
                    Image(systemName: people.to.count + people.cc.count > 1 ? "person.2" : "person")
                    Text(first.display).lineLimit(1)
                    if people.to.count > 1 { Text(verbatim: "+\(people.to.count - 1)").fixedSize() }
                    if !people.cc.isEmpty {
                        Text(verbatim: "·")
                        Text("Копия").fixedSize()
                        Text(verbatim: "\(people.cc.count)").fixedSize()
                    }
                } else {
                    Label("Добавить получателя", systemImage: "person.badge.plus")
                }
                Image(systemName: "chevron.down").font(.app(.small))
            }
            .font(.callout)
            .foregroundStyle(Palette.secondaryText)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .labelHelp(String(localized: "Получатели ответа"))
        .accessibilityValue(Text(verbatim: names))
    }
}
