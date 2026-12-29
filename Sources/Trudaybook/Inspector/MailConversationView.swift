import Combine
import SwiftUI
import TrudaybookCore

extension TimelineItem {
    var conversationSubject: String {
        let subject = ThreadGrouping.searchSubject(title)
        return subject.isEmpty ? String(localized: "(без темы)") : subject
    }
}

/// Просмотр одной темы и ответ на реплику не меняют выбор в списке слева.
/// У каждого исходного письма свой редактор с собственной историей отмены.
struct MailConversationView: View {
    @EnvironmentObject private var model: AppModel
    let item: TimelineItem
    @ViewState private var original = false
    @ViewState private var pendingScroll: String?
    @ViewState private var jumpID: String?
    @StateObject private var historyIndex = ConversationHistoryIndex()
    // У одного письма диалог по теме и чат с человеком могут сильно
    // различаться. Разрешение на загрузку нельзя переносить между ними.
    @ViewState private var remoteImagesFor: String?

    var body: some View {
        VStack(spacing: 0) {
            if original {
                Button { original = false } label: { Label("К переписке", systemImage: "chevron.left") }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Space.xl)
                    .padding(.top, Space.sm)
                MailDetail(item: item)
            } else {
                let chain = model.chatContext.chain
                let chat = chain.map { MailThread(key: $0.id.uuidString, items: $0.letters) } ?? model.conversation(for: item)
                let target = model.chatReplyTarget ?? item
                let images = Binding(get: { remoteImagesFor == chat.key },
                                     set: { remoteImagesFor = $0 ? chat.key : nil })
                if let chain {
                    chainHeader(chain, images: images)
                } else {
                    header(count: chat.count, images: images, target: target)
                }
                Divider()
                history(chat.items, target: target, images: images)
                    .id(chat.key)
                    .onChange(of: chat.key) { _, _ in remoteImagesFor = nil }
                Divider()
                if let draft = model.conversationDraft(for: target) {
                    ConversationComposer(draft: draft, letter: target) {
                        jumpID = model.chatMoves.identity(target.id)
                    }
                    .id(ObjectIdentifier(draft))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func chainHeader(_ chain: ChatContext.Chain, images: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.md) {
                Button { model.closeChatChain() } label: {
                    Label("К переписке", systemImage: "chevron.left")
                }.buttonStyle(.link)
                if chain.loading {
                    ProgressView().controlSize(.small).accessibilityLabel("Поиск писем")
                } else {
                    Tag(text: String(chain.letters.count), symbol: "envelope", style: .neutral, size: .compact)
                        .help("Писем в диалоге: \(chain.letters.count)")
                }
                Spacer(minLength: 0)
                ConversationPictureOptions(allowRemote: images)
                Button { model.requestChatArchive(for: chain.anchor) } label: {
                    Label("Цепочку в архив…", systemImage: "archivebox")
                }
                .buttonStyle(.link)
                .disabled(chain.loading || model.chatArchive(for: chain.anchor) == nil)
            }
            Text(chain.anchor.conversationSubject).font(.headline).lineLimit(2).help(chain.anchor.title)
                .textSelection(.enabled)
            if chain.incomplete {
                InlineNotice(String(localized: "Показаны только найденные письма. Проверить всю цепочку не удалось."))
                    .font(.callout)
            }
        }
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.lg)
    }

    private func header(count: Int, images: Binding<Bool>, target: TimelineItem) -> some View {
        let name = model.correspondent(of: item)
        let title = model.chatsByPerson ? name : item.conversationSubject
        let subtitle = model.chatsByPerson ? target.conversationSubject : name
        return HStack(spacing: Space.md) {
            Avatar(name: name, size: ControlMetrics.primaryAction)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title)
                    .font(.headline).lineLimit(2).help(title).textSelection(.enabled)
                HStack(spacing: Space.xs) {
                    Text(subtitle).lineLimit(1).help(subtitle)
                    if let account = model.accountName(of: item) {
                        Text(verbatim: "·")
                        Text(account).truncationMode(.middle).lineLimit(1).help(account)
                    }
                    if count > 1 {
                        Tag(text: String(count), symbol: "envelope", style: .neutral, size: .compact)
                            .help("Писем в диалоге: \(count)")
                    }
                }
                .font(.callout).foregroundStyle(Palette.secondaryText)
            }
            Spacer(minLength: 0)
            ConversationPictureOptions(allowRemote: images)
            BarIconButton(symbol: "doc.text", help: String(localized: "Показать письмо целиком")) {
                if item.id == target.id { original = true } else { LetterWindow.show(target, model: model) }
            }
            BarIconButton(symbol: ForwardButton.symbol, help: String(localized: "Переслать")) {
                if target.id == item.id {
                    model.startForward(of: item)
                } else {
                    Task {
                        let body = await model.letterBody(of: target.id)
                        guard target.id == model.chatReplyTarget?.id,
                              let forward = model.windowForward(target, body: body) else { return }
                        ComposeWindow.show(forward, model: model, item: target)
                    }
                }
            }
            if model.chatsByPerson {
                Menu {
                    Button("Только это письмо") {
                        if let archive = model.chatArchive(for: target) { model.moveChatMessage(target, to: archive) }
                    }
                    .disabled(!model.canMoveChatMessage(target) || model.chatFolder(for: target)?.role == .archive)
                    Button("Цепочку в архив…") { model.requestChatArchive(for: target) }
                } label: { Image(systemName: ItemAction.archive.symbol) }
                    .menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
                    .labelHelp(String(localized: "В архив") + " · " + target.conversationSubject)
                    .disabled(model.chatArchive(for: target) == nil)
            } else {
                BarIconButton(symbol: ItemAction.archive.symbol, help: String(localized: "Цепочку в архив…")) {
                    model.requestChatArchive(for: item)
                }
                .disabled(model.chatArchive(for: item) == nil)
            }
            Menu {
                if item.id == target.id {
                    ItemContextMenu(item: item)
                } else {
                    Button("Открыть письмо в окне") { LetterWindow.show(target, model: model) }
                    Button("Ответить на это сообщение") { model.replyInChat(to: target) }
                    Button("Показать всю цепочку") { model.showChatChain(for: target) }
                    Divider()
                    ChatMoveMenu(item: target)
                }
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .labelHelp(String(localized: "Другие действия"))
        }
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.lg)
    }

    private func history(_ letters: [TimelineItem], target: TimelineItem, images: Binding<Bool>) -> some View {
        let index = historyIndex.snapshot(letters, selected: item.id, moves: model.chatMoves)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: Space.xl) {
                    if model.sentHistoryIncomplete && model.sentRequest != nil {
                        InlineNotice(String(localized: "Не все отправленные письма удалось загрузить."))
                            .font(.callout)
                    }
                    ForEach(index.rows) { row in
                        // В LazyVStack на каждое письмо приходится ровно один
                        // элемент, даже если у него есть заголовок дня.
                        VStack(spacing: Space.xl) {
                            let letter = letters[row.index]
                            if row.index == letters.count - 1
                                || !model.calendar.isDate(letter.time, inSameDayAs: letters[row.index + 1].time) {
                                Text(Format.dayTitle(letter.time))
                                    .font(.app(.label, weight: .medium))
                                    .foregroundStyle(Palette.secondaryText)
                                    .padding(.vertical, Space.xs)
                            }
                            MailBubble(item: letter, selected: letter.id == item.id, replying: letter.id == target.id,
                                       parent: index.parents?[letter.id], allowRemote: images, jump: {
                                jumpID = model.chatMoves.identity($0.id)
                            }, open: {
                                if item.id == letter.id { original = true }
                                else { LetterWindow.show(letter, model: model) }
                            }) {
                                // Имена вложений и полный текст меняют высоту уже
                                // показанной реплики после загрузки предпросмотра.
                                guard pendingScroll == row.id else { return }
                                proxy.scrollTo(row.id, anchor: .bottom)
                                pendingScroll = nil
                            }
                        }
                        .id(row.id)
                    }
                    if index.containsSelected, let invitation = model.invitation {
                        InvitationCard(item: item, invitation: invitation)
                    }
                    if index.containsSelected, let started = model.replyDraft(for: item) {
                        ReplyDraftPlaque(item: item, draft: started)
                    }
                }
                .padding(Space.xl)
            }
            .defaultScrollAnchor(.bottom)
            .defaultScrollAnchor(.top, for: .alignment)
            .task(id: index.id) { await historyIndex.completeLinks(for: index) }
            .onChange(of: jumpID) { _, id in
                guard let id else { return }
                withAnimation(Motion.quick) { proxy.scrollTo(id, anchor: .center) }
                jumpID = nil
            }
            .onChange(of: model.chatContext.chain?.loading) { _, loading in
                if loading == false { proxy.scrollTo(model.chatMoves.identity(target.id), anchor: .center) }
            }
            .onChange(of: index.rows.last?.id, initial: true) { previous, latest in
                if previous != nil, previous != latest, let latest, let author = letters.first?.mail?.from, model.isMine(author) {
                    pendingScroll = latest
                    proxy.scrollTo(latest, anchor: .bottom)
                    return
                }
                // При поиске совпадение может быть в середине длинной цепочки.
                if !model.effectiveSearch.isEmpty || model.relatedTarget != nil || letters.first?.id != target.id {
                    proxy.scrollTo(model.chatMoves.identity(target.id), anchor: .center)
                }
            }
        }
    }
}

/// Номера строк и ссылки на исходные письма зависят от заголовков.
/// Изменение размеров окна, ввод ответа и загрузка тел их не меняют.
@MainActor
private final class ConversationHistoryIndex: ObservableObject {
    nonisolated let objectWillChange = ObservableObjectPublisher()

    struct Row: Identifiable {
        let id: String
        let index: Int
    }

    struct Snapshot {
        let id = UUID()
        let letters: [TimelineItem]
        let selected: String
        let containsSelected: Bool
        let rows: [Row]
        var parents: [String: TimelineItem]?
    }

    private var cached: Snapshot?

    func snapshot(_ letters: [TimelineItem], selected: String, moves: ConversationMoves) -> Snapshot {
        if let cached, cached.selected == selected, cached.letters == letters { return cached }
        let rows = letters.indices.reversed().map { Row(id: moves.identity(letters[$0].id), index: $0) }
        // У короткой цепочки сразу известна окончательная высота реплик.
        // В длинной разбор тысяч Message-ID может задержать первый кадр.
        let snapshot = Snapshot(letters: letters, selected: selected,
                                containsSelected: letters.contains { $0.id == selected }, rows: rows,
                                parents: letters.count <= 64 ? ConversationChain.parents(in: letters) : nil)
        cached = snapshot
        return snapshot
    }

    func completeLinks(for snapshot: Snapshot) async {
        guard snapshot.parents == nil, !Task.isCancelled else { return }
        let letters = snapshot.letters
        let parents = await Task.detached(priority: .userInitiated) { ConversationChain.parents(in: letters) }.value
        guard !Task.isCancelled, cached?.id == snapshot.id else { return }
        objectWillChange.send()
        cached?.parents = parents
    }
}

/// Сворачивание длинного текста учитывает подпись. Готовим каждый
/// запрошенный вариант один раз и освобождаем вместе с самой репликой.
@MainActor
private final class BubblePreview {
    let message: ConversationMessage
    let files: [String]
    private lazy var hidden = message.display(signatures: .hidden)
    private lazy var text = message.display(signatures: .text)

    init(_ result: (message: ConversationMessage, files: [String])) {
        message = result.message
        files = result.files
    }

    func display(signatures mode: ChatSignatureMode) -> ConversationMessage {
        switch mode {
        case .full: message
        case .hidden: hidden
        case .text: text
        }
    }
}

private struct MailBubble: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.interfaceTextSize) private var interfaceSize
    let item: TimelineItem
    let selected: Bool
    let replying: Bool
    let parent: TimelineItem?
    @Binding var allowRemote: Bool
    let jump: (TimelineItem) -> Void
    let open: () -> Void
    let loaded: () -> Void
    @ViewState private var preview: BubblePreview?
    @ViewState private var failed = false
    @ViewState private var expanded = false
    @ViewState private var showSignature = false
    @ViewState private var showRecipients = false
    @ViewState private var visible = false
    @ViewState private var formattedHeight: CGFloat?
    @ViewState private var unavailableFormatting: ChatSignatureMode?

    var body: some View {
        let mine = item.mail.map { model.isMine($0.from) } ?? false
        let folder = model.chatFolder(for: item)
        let exposure = MailReadExposure(id: item.id, ready: selected && visible && model.body != nil,
                                        mode: model.mailReadMode, seconds: model.readDelaySeconds)
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Text(mine ? String(localized: "Вы") : item.mail?.from.display ?? item.subtitle)
                    .font(.app(.text, weight: .semibold)).lineLimit(1)
                    .help(item.mail?.from.formatted ?? "")
                Text(Format.time(item.time)).monospacedDigit().foregroundStyle(Palette.secondaryText)
                if let info = item.mail, !info.to.isEmpty || !info.cc.isEmpty {
                    MessageRecipientsButton(info: info, expanded: $showRecipients)
                }
                if model.mailReadMode == .manual {
                    Button { model.toggleRead(item) } label: {
                        MailReadGlyph(isRead: model.isRead(item))
                            .padding(Space.xxs).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(model.chatMoves.needsSync(item.id))
                    .labelHelp(readAction)
                } else if !model.isRead(item) {
                    Circle().fill(Color.accentColor).frame(width: Space.sm, height: Space.sm)
                        .accessibilityLabel("Не прочитано")
                }
                if item.mail?.hasAttachments == true {
                    Image(systemName: "paperclip").foregroundStyle(Palette.secondaryText).labelHelp(String(localized: "Вложения"))
                }
                Button { model.replyInChat(to: item) } label: {
                    Image(systemName: "arrowshape.turn.up.left")
                        .foregroundStyle(Color.accentColor)
                        .padding(Space.xs).contentShape(Rectangle())
                        .overlay(alignment: .topTrailing) {
                            if !replying && model.hasChatDraft(for: item.id) {
                                Image(systemName: "pencil").font(.app(.micro)).foregroundStyle(Color.accentColor)
                            }
                        }
                }
                .buttonStyle(.plain)
                .labelHelp(String(localized: "Ответить на это сообщение"))
                Button(action: open) {
                    Image(systemName: selected ? "doc.text" : "arrow.up.right.square")
                        .padding(Space.xxs).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .labelHelp(selected ? String(localized: "Показать письмо целиком") : String(localized: "Открыть письмо в окне"))
                // Spacer растянул бы даже короткую реплику на всю колонку.
                folderMark(folder).hidden().accessibilityHidden(true)
            }
            .font(.app(.label))
            if model.chatsByPerson && model.chatContext.chain == nil {
                Button { model.showChatChain(for: item) } label: {
                    HStack(spacing: Space.xs) {
                        Text(item.conversationSubject).lineLimit(2)
                        Image(systemName: "chevron.right").font(.app(.small))
                    }
                    .font(.app(.label, weight: .semibold))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.link)
                .help(String(localized: "Показать всю цепочку") + " · " + item.title)
            }
            if let parent {
                Button { jump(parent) } label: {
                    HStack(spacing: Space.xs) {
                        Image(systemName: "arrow.turn.up.left")
                        Text(parent.mail.map { model.isMine($0.from) } == true
                             ? String(localized: "Вы") : parent.mail?.from.display ?? parent.subtitle).fontWeight(.medium)
                        let text = parent.mail?.snippet ?? ""
                        Text(verbatim: text.isEmpty ? parent.conversationSubject : text).lineLimit(1)
                    }
                    .font(.app(.label)).lineLimit(1).foregroundStyle(Palette.secondaryText)
                    .padding(.vertical, Space.xs).padding(.horizontal, Space.sm)
                    .background(Fill.subtle, in: RoundedRectangle(cornerRadius: Radius.sm))
                }
                .buttonStyle(.plain)
                .help("Перейти к исходному сообщению")
            } else if model.chatsByPerson, model.chatContext.chain == nil,
                      item.mail?.inReplyTo?.isEmpty == false {
                Button { model.showChatChain(for: item) } label: {
                    Label("Показать всю цепочку", systemImage: "arrow.turn.up.left")
                }.font(.callout).buttonStyle(.link)
            }
            if showRecipients, let info = item.mail {
                MessageRecipients(info: info)
                    .overlay { MessageContextSurface() }
            }
            message
            if selected, let attachments = model.body?.attachments, !attachments.isEmpty {
                ReceivedAttachments(files: attachments)
            } else if let names = preview?.files, !names.isEmpty {
                Button(action: open) {
                    Text(verbatim: names.joined(separator: " · ")).lineLimit(2).truncationMode(.middle)
                }
                .buttonStyle(.link)
                .help("Открыть письмо в окне")
            }
        }
        .overlay(alignment: .topTrailing) { folderMark(folder) }
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.md)
        .background(RoundedRectangle(cornerRadius: Radius.xl, style: .continuous).fill(mine ? Fill.accentSoft : Fill.subtle))
        .overlay {
            if replying {
                RoundedRectangle(cornerRadius: Radius.xl, style: .continuous)
                    .strokeBorder(Fill.accentStrong).allowsHitTesting(false)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
        .contextMenu {
            Button("Ответить на это сообщение") { model.replyInChat(to: item) }
            if model.chatContext.chain == nil {
                Button("Показать всю цепочку") { model.showChatChain(for: item) }
            }
            Divider()
            ChatMoveMenu(item: item)
            Divider()
            Button("Открыть письмо в окне") { LetterWindow.show(item, model: model) }
            Button(readAction) { model.toggleRead(item) }
                .disabled(model.chatMoves.needsSync(item.id))
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .padding(mine ? .leading : .trailing, Space.page)
        .onScrollVisibilityChange(threshold: 0.1) { visible = $0 }
        .task(id: exposure) {
            if selected { await model.readAfterExposure(item, key: exposure) }
        }
        .task(id: visible) {
            guard visible, preview == nil else { return }
            let result = await model.conversationPreview(for: item)
            guard !Task.isCancelled else { return }
            if let result {
                preview = BubblePreview(result)
                if failed { failed = false }
            } else {
                failed = true
            }
        }
        .onChange(of: previewReady) { _, ready in if ready { loaded() } }
        .onChange(of: model.chatSignatureMode) { _, _ in showSignature = false; formattedHeight = nil }
        .onChange(of: showSignature) { _, _ in formattedHeight = nil }
        .onDisappear {
            // Состояние LazyVStack может пережить уход строки за край окна.
            // Не накапливаем в нём исходные файлы всей переписки.
            if preview?.message.hasEmbeddedPictures == true || preview?.message.formatting != nil {
                preview = nil
                formattedHeight = nil
                unavailableFormatting = nil
            }
        }
    }

    private var readAction: String {
        model.isRead(item) ? String(localized: "Пометить непрочитанным") : String(localized: "Пометить прочитанным")
    }

    private var signatures: ChatSignatureMode { showSignature ? .full : model.chatSignatureMode }

    private var previewReady: Bool {
        guard let preview else { return failed }
        return preview.message.formatting == nil || unavailableFormatting == signatures || formattedHeight != nil
    }

    @ViewBuilder private func folderMark(_ folder: MailFolder?) -> some View {
        if let folder {
            let waiting = model.chatMoves.isPending(item.id)
            let name = folder.name.count > 16 ? String(folder.name.prefix(15)) + "…" : folder.name
            Tag(text: name, symbol: waiting ? "clock" : MailFolderTree.symbol(folder.role),
                tint: .accentColor, style: folder.role == .inbox || folder.role == .sent ? .neutral : .tinted, size: .compact)
                .help(folder.path)
                .accessibilityLabel(String(localized: "Папка") + " " + folder.path)
        }
    }

    @ViewBuilder private var message: some View {
        let content = preview?.display(signatures: signatures)
        let parts = expanded || showSignature ? content?.parts : content?.collapsed ?? content?.parts
        let formatted = unavailableFormatting == signatures ? nil : preview?.message.formatting
        let hasMore = if formatted != nil {
            (formattedHeight ?? 0) > ControlMetrics.chatPreviewHeight
        } else {
            content?.collapsed != nil
        }
        if let parts, !parts.isEmpty {
            if let formatted {
                let fullHeight = formattedHeight ?? ControlMetrics.fieldHeight
                MailBodyView(body: MailBody(html: formatted.html), allowRemote: false, messageID: item.id,
                             onHeight: { height in
                                 if height > 12_000 { unavailableFormatting = signatures }
                                 else if height > 0 { formattedHeight = ceil(height) }
                             },
                             chatPresentation: ChatHTMLPresentation(formatting: formatted, signatures: signatures),
                             onFormattingUnavailable: { unavailableFormatting = signatures })
                    .frame(maxWidth: .infinity)
                    .frame(height: expanded || showSignature ? fullHeight : min(fullHeight, ControlMetrics.chatPreviewHeight))
            }
            let firstRemote = parts.firstIndex(where: \.isRemotePicture)
            ForEach(parts.indices, id: \.self) { index in
                let part = parts[index]
                switch part {
                case .text(let text):
                    if formatted == nil { messageText(text) }
                case .picture(let picture):
                    if (formatted == nil || part.isRemotePicture),
                       allowRemote || !part.isRemotePicture || index == firstRemote {
                        ConversationPicture(picture: picture, allowRemote: $allowRemote)
                    }
                }
            }
            if !showSignature, hasMore {
                Button(expanded ? String(localized: "Свернуть текст") : String(localized: "Развернуть")) {
                    expanded.toggle()
                }
                .font(.callout).buttonStyle(.link)
            }
            if model.chatSignatureMode == .hidden, preview?.message.hasSignature == true {
                Button { showSignature.toggle() } label: {
                    Image(systemName: showSignature ? "chevron.up" : "ellipsis")
                        .font(.app(.label, weight: .semibold))
                        .foregroundStyle(Palette.secondaryText)
                        .frame(width: ControlMetrics.groupItem, height: Space.section)
                        .background(Fill.subtle, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .labelHelp(showSignature ? String(localized: "Свернуть подпись или баннер")
                                         : String(localized: "Показать скрытую часть письма"))
            }
        } else if preview == nil, let snippet = item.mail?.snippet, !snippet.isEmpty {
            messageText(snippet)
        } else if preview?.files.isEmpty == true {
            Button("Открыть письмо", action: open).buttonStyle(.link)
        } else if preview == nil && !failed {
            ProgressView().controlSize(.small)
        }
        if failed {
            InlineNotice(String(localized: "Письмо не загрузилось — проверьте подключение к почте.")).font(.caption)
        }
    }

    private func messageText(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.chat(ChatTextSize.standard + interfaceSize.extra))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .overlay { MessageContextSurface() }
    }
}

/// На macOS выделяемый Text открывает своё меню раньше меню реплики.
/// Только контекстный щелчок отдаём родительскому виду. Выделение текста,
/// копирование и прокрутку продолжает обрабатывать системный редактор.
private struct MessageContextSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) {}

    final class Surface: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent,
                  event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            else { return nil }
            // Если пользователь уже выделил фрагмент, оставляем ему
            // системное меню копирования именно этого фрагмента.
            if let text = window?.firstResponder as? NSTextView, text.selectedRange().length > 0,
               text.bounds.intersects(text.convert(bounds, from: self)) { return nil }
            return super.hitTest(point)
        }
    }
}

private struct ChatMoveMenu: View {
    @EnvironmentObject private var model: AppModel
    let item: TimelineItem

    var body: some View {
        let current = model.chatFolder(for: item)
        let archive = model.chatArchive(for: item)
        let canMove = model.canMoveChatMessage(item)
        Button {
            if let archive { model.moveChatMessage(item, to: archive) }
        } label: { Label("В архив", systemImage: "archivebox") }
        .disabled(!canMove || archive == nil || current?.role == .archive)
        Button { model.requestChatArchive(for: item) } label: {
            Label("Цепочку в архив…", systemImage: "archivebox")
        }
        .disabled(archive == nil || model.chatContext.chain?.loading == true)
        Menu {
            ForEach(model.chatFolders(for: item)) { destination in
                Button {
                    model.moveChatMessage(item, to: destination)
                } label: {
                    Label(destination.path, systemImage: destination.id == current?.id
                          ? "checkmark" : MailFolderTree.symbol(destination.role))
                }
                .disabled(destination.id == current?.id)
            }
        } label: { Label("Переместить в…", systemImage: "folder") }
        .disabled(!canMove)
    }
}
