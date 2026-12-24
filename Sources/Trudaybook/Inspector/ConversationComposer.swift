import SwiftUI
import TrudaybookCore

struct ConversationComposer: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var draft: ConversationDraft
    let letter: TimelineItem
    let jump: () -> Void
    @StateObject private var editor = RichTextController()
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
                RichFormatControls(editor: editor, shortcuts: false) { EmptyView() }
                    .buttonStyle(.borderless)
                    .transition(.opacity)
            }
            input
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.md) {
                    recipients
                    Spacer(minLength: 0)
                    sendButtons
                }
                VStack(alignment: .leading, spacing: Space.sm) {
                    recipients
                    sendButtons.frame(maxWidth: .infinity, alignment: .trailing)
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
        .dropDestination(for: URL.self) { urls, _ in
            guard !draft.sending, !draft.loading, urls.contains(where: \.isFileURL) else { return false }
            draft.add(urls)
            return true
        } isTargeted: { targeted = $0 }
        .onChange(of: draft.sending) { _, sending in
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
        .onDisappear { model.releaseEmptyDraft(draft) }
    }

    private var sendButtons: some View {
        HStack(spacing: Space.sm) {
            Button {
                draft.send(all: false)
            } label: {
                Label("Отправить", systemImage: "paperplane.fill")
            }
            .buttonStyle(.borderedProminent)
            .help(String(localized: "Отправить · ⌘↩") + "\n" + Person.formatList(draft.reply.to))
            .disabled(!draft.canSend(all: false))
            Button("Отправить всем") { draft.send(all: true) }
                .buttonStyle(.bordered)
                .help(Person.formatList(draft.reply.to + draft.reply.cc))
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
            .buttonStyle(.plain)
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
            .buttonStyle(.plain)
            .labelHelp(formatting ? String(localized: "Скрыть панель форматирования") : String(localized: "Показать панель форматирования"))
            .accessibilityAddTraits(formatting ? .isSelected : [])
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

    private var recipients: some View {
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
        .accessibilityValue(Text(verbatim: Person.formatList(people.to + people.cc)))
    }
}
