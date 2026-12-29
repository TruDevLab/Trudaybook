import SwiftUI
import TrudaybookCore

/// Ссылка на письмо остаётся над полем и после прокрутки истории.
/// В исходящее письмо фрагмент для ориентира не добавляется.
struct ChatReplyContext: View {
    @EnvironmentObject private var model: AppModel
    let letter: TimelineItem
    let jump: () -> Void
    @ViewState private var excerpt = ""

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .foregroundStyle(Color.accentColor)
            Button(action: jump) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    HStack(spacing: Space.sm) {
                        Text(letter.conversationSubject).font(.app(.text, weight: .semibold))
                            .lineLimit(1).help(letter.title)
                        Text(Format.relative(letter.time, now: model.now)).foregroundStyle(Palette.secondaryText)
                            .fixedSize()
                    }
                    HStack(spacing: Space.xs) {
                        Text(letter.mail.map { model.isMine($0.from) } == true
                             ? String(localized: "Вы") : letter.mail?.from.display ?? letter.subtitle).fontWeight(.medium)
                            .lineLimit(1).layoutPriority(1)
                        if !excerpt.isEmpty {
                            Text(verbatim: "·")
                            Text(verbatim: excerpt).lineLimit(1)
                        }
                    }
                    .foregroundStyle(Palette.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Перейти к исходному сообщению")
            if model.chatContext.chain == nil {
                Button { model.showChatChain(for: letter) } label: {
                    Label("Вся цепочка", systemImage: "bubble.left.and.bubble.right")
                }
                .buttonStyle(.link).fixedSize()
            }
            if letter.id != (model.chatContext.chain?.anchor.id ?? model.selectedID) {
                Button { model.chatContext.reply = nil } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.secondaryText)
                }
                .buttonStyle(.plain).labelHelp(String(localized: "Вернуться к ответу на выбранное письмо"))
            }
        }
        .font(.app(.label))
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
        .background(Fill.accentFaint, in: RoundedRectangle(cornerRadius: Radius.md))
        .task(id: letter.id) {
            let text = letter.mail?.snippet ?? ""
            excerpt = String(text.prefix(240).split(whereSeparator: \.isWhitespace).joined(separator: " "))
            if excerpt.isEmpty {
                let fresh = await model.listMailPreview(for: letter)?.text ?? ""
                if !Task.isCancelled { excerpt = fresh }
            }
        }
    }
}

struct ChatArchiveSheet: View {
    @EnvironmentObject private var model: AppModel
    let request: ChatContext.ArchiveRequest

    var body: some View {
        VStack(spacing: 0) {
            if let preview = model.chatArchivePreview {
                ChatArchiveReview(preview: preview, includingSent: request.includeSent)
            } else {
                VStack(spacing: Space.xl) {
                    ProgressView("Поиск писем")
                    Button("Отмена") { model.chatArchiveRequest = nil }.keyboardShortcut(.cancelAction)
                }
                .padding(Space.page)
                .frame(width: 490)
            }
        }
        .task(id: request.id) { await model.prepareChatArchive(request) }
    }
}

private struct ChatArchiveReview: View {
    @EnvironmentObject private var model: AppModel
    let preview: ChatContext.ArchivePreview
    @ViewState private var includingSent: Bool

    init(preview: ChatContext.ArchivePreview, includingSent: Bool) {
        self.preview = preview
        _includingSent = ViewState(wrappedValue: includingSent)
    }

    var body: some View {
        let selection = preview.selected(includingSent: includingSent)
        VStack(alignment: .leading, spacing: Space.xl) {
            Label("Цепочка в архив", systemImage: "archivebox")
                .font(.title2.weight(.semibold))
            Text(preview.subject).font(.headline).lineLimit(2).help(preview.subject)
            if preview.incomplete {
                InlineNotice(String(localized: "Показаны только найденные письма. Проверить всю цепочку не удалось."))
            }
            if preview.letters.isEmpty {
                Text("В этой цепочке нет писем, доступных для переноса в архив.")
            } else {
                if !preview.sent.isEmpty {
                    Toggle("Включить отправленные письма (\(preview.sent.count))", isOn: $includingSent)
                }
                if !selection.isEmpty {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: Space.sm) {
                            ForEach(selection) { item in
                                HStack(spacing: Space.md) {
                                    VStack(alignment: .leading, spacing: Space.xxs) {
                                        Text(item.mail?.from.display ?? item.subtitle).fontWeight(.medium)
                                        Text(item.title).foregroundStyle(Palette.secondaryText)
                                        if let account = model.accountName(of: item) {
                                            Text(account).font(.caption).foregroundStyle(Palette.secondaryText)
                                        }
                                    }
                                    .lineLimit(1).help(item.title)
                                    Spacer(minLength: Space.sm)
                                    if let folder = model.chatFolder(for: item) {
                                        Tag(text: folder.name.count > 16 ? String(folder.name.prefix(15)) + "…" : folder.name,
                                            style: .neutral, size: .compact).help(folder.path)
                                    }
                                    Text(Format.relative(item.time, now: model.now)).monospacedDigit()
                                }
                                Divider()
                            }
                        }
                    }
                    .frame(height: min(CGFloat(selection.count) * (ControlMetrics.primaryAction + Space.xl), 260))
                    .font(.callout)
                }
                Text("Переместятся только письма из списка. Отменить действие можно в течение 10 секунд.")
                    .foregroundStyle(Palette.secondaryText).font(.callout)
            }
            HStack {
                Spacer()
                Button("Отмена") { model.chatArchiveRequest = nil }.keyboardShortcut(.cancelAction)
                if !preview.letters.isEmpty {
                    Button("В архив (\(selection.count))") {
                        model.confirmChatArchive(preview, includingSent: includingSent)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selection.isEmpty)
                }
            }
        }
        .padding(Space.page)
        .frame(width: 490)
    }
}
