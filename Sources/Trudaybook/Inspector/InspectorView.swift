import SwiftUI
import WebKit
import UniformTypeIdentifiers
import TrudaybookCore

/// Правая панель: выбранное письмо, встреча или напоминание — или ответ.
/// Чат с ассистентом — отдельной карточкой над ней (`MainView.rightColumn`).
struct InspectorView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if model.draft != nil {
                // Ответ на выбранное или новое письмо.
                ComposerView(item: model.draftItem, draft: $model.draft, isSending: model.isSending,
                             onSend: model.sendDraft, onCancel: model.cancelDraft,
                             recoveryReplyID: model.draftReplyTo, canOpenInWindow: true)
                    .id(model.draftSerial)
            } else if model.multiSelection.count > 1 {
                SelectionSummary()
            } else if let item = model.selectedItem {
                switch item.kind {
                case .mail:
                    if model.showsMailConversations {
                        MailConversationView(item: item).id(model.chatMoves.identity(item.id))
                    } else {
                        MailDetail(item: item)
                    }
                // Своя `id`: разрешение «Загрузить картинки» и высота описания —
                // у каждой встречи свои, на следующую не переходят.
                case .event: EventDetail(item: item).id(item.id)
                case .reminder: ReminderDetail(item: item)
                }
            } else {
                DaySummary()
            }
        }
        // Стекло, как у остальных панелей; на старых системах — фон текста.
        .background(Panel())
    }
}

// MARK: - Общие части

/// Вид элемента, статус и «Вернуть в работу»; справа — свои значки
/// (у письма — приоритет, «Сохранить» и «В окне»).
private struct InspectorHeader<Accessories: View>: View {
    @EnvironmentObject private var model: AppModel
    let item: TimelineItem
    @ViewBuilder var accessories: Accessories

    private var kindTitle: String {
        switch item.kind {
        case .mail: return String(localized: "Письмо")
        case .event: return String(localized: "Встреча")
        case .reminder: return String(localized: "Напоминание")
        }
    }

    var body: some View {
        let status = model.status(of: item)
        VStack(alignment: .leading, spacing: Space.sm) {
            if model.showsDashboard, model.dashboardListOpen, item.kind == .mail {
                HStack(spacing: Space.sm) {
                    Text(model.dashboardListTitle).font(.callout.weight(.medium)).lineLimit(1)
                    Spacer(minLength: Space.xs)
                    let ids = model.dashboardReaderIDs
                    if let index = ids.firstIndex(of: item.id) {
                        Text("\(index + 1) из \(ids.count)").font(.caption).monospacedDigit().foregroundStyle(Palette.secondaryText)
                        Button { model.stepDashboardReader(-1) } label: { Image(systemName: "chevron.up") }
                            .labelHelp(String(localized: "Предыдущее письмо")).disabled(index == 0)
                        Button { model.stepDashboardReader(1) } label: { Image(systemName: "chevron.down") }
                            .labelHelp(String(localized: "Следующее письмо")).disabled(index == ids.count - 1)
                    }
                }
            }
            HStack(spacing: Space.md) {
            if model.showsDashboard || model.section == .calendar {
                Button { model.showDayOverview() } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.borderless)
                .labelHelp(model.section == .calendar ? String(localized: "К календарю")
                           : model.dashboardListOpen ? String(localized: "К списку писем") : String(localized: "К сводке дня"))
            }
            // Письмо в панели открыто — и значок открытого конверта.
            ViewThatFits(in: .horizontal) {
                Label(kindTitle, systemImage: item.kind == .mail ? "envelope.open" : item.symbol).fixedSize()
                Image(systemName: item.kind == .mail ? "envelope.open" : item.symbol).labelHelp(kindTitle)
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(Palette.secondaryText)
            StatusTag(status: status)
            Spacer()
            // Письмо переносится во Входящие из любой папки; у встречи и напоминания
            // снимается только отметка приложения — прошедшую встречу не вернуть.
            if model.canReopen(item) {
                Button(item.kind == .mail ? String(localized: "Переместить во Входящие")
                                          : String(localized: "Вернуть в работу")) { model.reopen(item.id) }
                    .buttonStyle(.link)
                    .font(.callout)
                    .lineLimit(1)
                    .fixedSize()
            }
            accessories
            }
        }
    }
}

extension InspectorHeader where Accessories == EmptyView {
    init(item: TimelineItem) {
        self.init(item: item) { EmptyView() }
    }
}

private struct StatusTag: View {
    let status: ItemStatus

    var body: some View {
        let (text, color): (String, Color) = {
            switch status {
            case .open: return (String(localized: "Ждёт действия"), Palette.warning)
            case .upcoming: return (String(localized: "Впереди"), Palette.info)
            case .snoozed(let until): return (String(localized: "Отложено до \(Format.time(until))"), Palette.warning)
            case .done(let reason): return (reason.title, Palette.success)
            }
        }()
        Tag(text: text, tint: color)
    }
}

/// Строка «поле — значение», как на макете: Тема, Участники, Время…
private struct Field<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.secondaryText)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ActionButtons: View {
    @EnvironmentObject private var model: AppModel
    let item: TimelineItem
    var titles: [ItemAction: String] = [:]
    /// Действия, у которых есть своя кнопка рядом (отказ — в «Ваш ответ»).
    var hidden: Set<ItemAction> = []

    var body: some View {
        // Компактные значки с подсказкой; родитель может переносить их на новую строку.
        ForEach(ItemAction.allCases.filter { $0.applies(to: item.kind) && !hidden.contains($0) }) { action in
            let availability = model.availability(of: action, for: item)
            let title = titles[action] ?? action.title
            HoverIconButton(title: title, symbol: action.symbol,
                            help: { if case .disabled(let reason) = availability { return reason }
                                    return "\(title) · ⌘\(String(action.key).uppercased())" }()) {
                model.perform(action, on: item.id)
            }
            .disabled(!availability.isEnabled)
            // «Переслать» — рядом с «Ответить всем», как в почтовых программах.
            if action == .replyAll, item.kind == .mail {
                HoverIconButton(title: String(localized: "Переслать"), symbol: ForwardButton.symbol,
                                help: String(localized: "Переслать · ⇧⌘F")) {
                    model.startForward(of: item)
                }
            }
        }
    }
}

// MARK: - Письмо

struct MailDetail: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    let item: TimelineItem
    @ViewState private var remoteAllowedFor: String?
    /// Письмо «на бумаге» (свои цвета) или тёмным; `nil` — само.
    @ViewState private var paperChoice: (id: String, value: Bool?)?

    var body: some View {
        let showRemote = remoteAllowedFor == item.id
        let paper = Binding<Bool?>(get: { paperChoice?.id == item.id ? paperChoice?.value : nil },
                                   set: { paperChoice = (item.id, $0) })
        let exposure = MailReadExposure(id: item.id, ready: model.body != nil, mode: model.mailReadMode, seconds: model.readDelaySeconds)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.sm) {
                InspectorHeader(item: item) {
                    HStack(spacing: Space.xs) {
                        PaperToggle(letter: model.body, paper: paper)
                        PriorityMenu(item: item)
                        if model.canPinToday(item) || model.todayPinnedDates[item.id] != nil {
                            Button { model.toggleTodayPin(item) } label: {
                                Image(systemName: model.todayPinnedDates[item.id] == nil ? "pin" : "pin.fill")
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(model.todayPinnedDates[item.id] == nil ? Color.secondary : Color.accentColor)
                            .labelHelp(model.todayPinnedDates[item.id] == nil ? String(localized: "Добавить в «Сегодня»") : String(localized: "Убрать из «Сегодня»"))
                        }
                        if let body = model.body {
                            LetterFileButton(item: item, letter: body)
                        }
                        OpenInWindowButton { LetterWindow.show(item, model: model) }
                    }
                }
                Text(item.title)
                    .font(.title2.weight(.semibold))
                    .textSelection(.enabled)
                LetterFields(item: item, account: model.accountName(of: item), compact: true)
                Button {
                    model.findRelated(to: item)
                } label: {
                    Label("Найти связанные", systemImage: "point.3.connected.trianglepath.dotted")
                }
                .buttonStyle(.link)
                .font(.caption)

                if let invitation = model.invitation {
                    InvitationCard(item: item, invitation: invitation)
                        .id(item.id)
                }

                if let attachments = model.body?.attachments, !attachments.isEmpty {
                    ReceivedAttachments(files: attachments)
                        .id(item.id)
                }

                if let started = model.replyDraft(for: item) {
                    ReplyDraftPlaque(item: item, draft: started)
                }

                if model.isDraft(item) {
                    Button {
                        model.continueDraft(item)
                    } label: {
                        Label("Продолжить черновик", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Открыть письмо в окне и дописать; сохранится сюда же, вместо этой версии")
                }

                ViewThatFits(in: .horizontal) {
                    primaryMailActions(includeReplyAll: true).fixedSize(horizontal: true, vertical: false)
                    primaryMailActions(includeReplyAll: false).fixedSize(horizontal: true, vertical: false)
                    CollapsingFlow(expanded: true, spacing: Space.xs, lineSpacing: Space.xs) {
                        ActionButtons(item: item, titles: [.reschedule: String(localized: "Отложить"), .replyAll: String(localized: "Ответить всем")])
                        HoverIconButton(title: String(localized: "Встреча"), symbol: "calendar.badge.plus",
                                        help: String(localized: "Назначить встречу с участниками письма")) { model.startMeeting(with: item) }
                    }
                }

                if let body = model.body, !showRemote {
                    RemoteImagesNotice(letter: body) { remoteAllowedFor = item.id }
                }

                // Пересказ — когда ИИ включён; почему модель не ответит, скажет сама плашка.
                if model.aiEnabled {
                    SummaryPlaque(item: item)
                        .id(item.id)
                }
            }
            .padding(Space.xl)
            .id(item.id)

            Divider()

            MailBodyView(body: model.body, allowRemote: showRemote,
                         paper: PaperToggle.isOn(paper.wrappedValue, letter: model.body, model: model, dark: colorScheme == .dark),
                         messageID: item.id)
                // Разрешённые сетевые картинки используют отдельное хранилище WebKit.
                .id(showRemote)
                .overlay { if model.body == nil { ProgressView() } }
        }
        .onChange(of: item.id) { _, _ in
            remoteAllowedFor = nil
            paperChoice = nil
        }
        .task(id: exposure) { await model.readAfterExposure(item, key: exposure) }
    }

    private func primaryMailActions(includeReplyAll: Bool) -> some View {
        HStack(spacing: Space.sm) {
            ForEach(includeReplyAll ? [ItemAction.reply, .replyAll, .archive] : [.reply, .archive]) { action in
                Button { model.perform(action, on: item.id) } label: { Label(action.title, systemImage: action.symbol) }
                    .disabled(!model.availability(of: action, for: item).isEnabled)
            }
            Menu {
                if !includeReplyAll {
                    Button { model.perform(.replyAll, on: item.id) } label: { Label(ItemAction.replyAll.title, systemImage: ItemAction.replyAll.symbol) }
                        .disabled(!model.availability(of: .replyAll, for: item).isEnabled)
                }
                Button { model.perform(.reschedule, on: item.id) } label: { Label("Отложить", systemImage: ItemAction.reschedule.symbol) }
                    .disabled(!model.availability(of: .reschedule, for: item).isEnabled)
                Button { model.startForward(of: item) } label: { Label("Переслать", systemImage: ForwardButton.symbol) }
                Button { model.startMeeting(with: item) } label: { Label("Встреча", systemImage: "calendar.badge.plus") }
            } label: { Image(systemName: "ellipsis") }.labelHelp(String(localized: "Другие действия"))
        }
    }

}

/// Начатый ответ — прямо над письмом: продолжить, не открывая «Черновики».
struct ReplyDraftPlaque: View {
    @EnvironmentObject private var model: AppModel
    let item: TimelineItem
    let draft: TimelineItem

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.md) {
            Image(systemName: "square.and.pencil").foregroundStyle(Palette.warningText)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Черновик ответа · \(Format.relative(draft.time, now: model.now))")
                    .font(.callout.weight(.semibold))
                if let snippet = draft.mail?.snippet, !snippet.isEmpty {
                    Text(snippet).font(.caption).foregroundStyle(Palette.secondaryText).lineLimit(2)
                }
            }
            Spacer(minLength: Space.sm)
            Button("Продолжить") { model.continueReply(to: item, draft: draft) }
                .buttonStyle(.borderedProminent)
                .help("Открыть начатый ответ с наработанным текстом")
        }
        .padding(Space.lg)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Palette.warning.opacity(Alpha.wash)))
    }
}

/// Значок «в окне» — те же стрелки, что у заметки под календарём.
/// Белый лист у письма — в любой теме: кнопка в шапке письма (рядом с
/// приоритетом), в окне письма и в окне ответа. `paper` — выбор у этого
/// письма; нажатие запоминает его и для следующих (`AppModel.letterOnWhite`).
struct PaperToggle: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    var letter: MailBody?
    @Binding var paper: Bool?
    var showTitle = false

    /// На листе ли письмо: свой выбор, иначе общий; в тёмной теме письмо
    /// со своими цветами — на листе само.
    static func isOn(_ paper: Bool?, letter: MailBody?, model: AppModel, dark: Bool) -> Bool {
        paper ?? (model.letterOnWhite || (dark && MailBodyView.hasOwnColors(letter?.html)))
    }

    var body: some View {
        let dark = colorScheme == .dark
        let current = Self.isOn(paper, letter: letter, model: model, dark: dark)
        Button {
            paper = !current
            model.letterOnWhite = !current
        } label: {
            if showTitle {
                Label("Белый лист", systemImage: current ? "doc.fill" : "doc")
                    .font(.callout.weight(current ? .semibold : .regular))
                    .padding(.horizontal, Space.xs)
                    .frame(minHeight: ControlMetrics.fieldHeight)
                    .background(Capsule().fill(current ? Fill.accentSoft : .clear))
            } else {
                HeaderIcon(symbol: current ? "doc.fill" : "doc")
            }
        }
        .buttonStyle(.plain)
        .labelHelp(current
            ? (dark ? String(localized: "Белый лист включён — показать в тёмной теме") : String(localized: "Белый лист включён — показать без него"))
            : String(localized: "Показать на белом листе (в цветах письма)"))
    }
}

/// «Переслать» — значок общий у панели, правой панели и окна письма.
enum ForwardButton {
    static let symbol = "arrowshape.turn.up.right"
}

struct OpenInWindowButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HeaderIcon(symbol: "macwindow.on.rectangle")
        }
        .buttonStyle(.plain)
        .labelHelp(String(localized: "Открыть письмо в отдельном окне · ⌥⌘O"))
    }
}

/// Выделено несколько строк списка: что с ними сделать разом.
private struct SelectionSummary: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let items = model.selectionItems
        let letters = items.filter { $0.kind == .mail }
        let archivable = items.filter { model.listAvailability(of: .archive, for: $0).isEnabled }
        VStack(spacing: Space.xl) {
            if model.showsDashboard {
                HStack {
                    Button { model.showDayOverview() } label: { Label("К сводке дня", systemImage: "chevron.left") }
                        .buttonStyle(.borderless)
                    Spacer()
                }
            }
            Image(systemName: "envelope.stack")
                .font(.app(.hero))
                .foregroundStyle(Palette.secondaryText)
            Text(Self.title(items.count, letters: letters.count))
                .font(.title3.weight(.semibold))
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(items.prefix(6)) { item in
                    Text("\(item.subtitle) — \(item.title)")
                        .font(.callout)
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                if items.count > 6 {
                    Text("и ещё \(items.count - 6)").font(.callout).foregroundStyle(.tertiary)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
            HStack(spacing: Space.md) {
                Button { model.archiveSelection() } label: {
                    Label(archivable.count == items.count ? String(localized: "В архив")
                                                          : String(localized: "В архив: \(archivable.count)"),
                          systemImage: "archivebox")
                }
                .disabled(archivable.isEmpty)
                .help("В архив всё выделенное · ⌘E")
                Button(role: .destructive) { model.trash(letters.map(\.id)) } label: {
                    Label(letters.count == items.count ? String(localized: "В корзину")
                                                       : String(localized: "Письма в корзину: \(letters.count)"),
                          systemImage: "trash")
                }
                .disabled(letters.isEmpty)
                .help("В «Корзину» ящика — вернуть можно оттуда же · ⌫")
            }
            .controlSize(.large)
            Button("Снять выделение") { model.clearMultiSelection() }
                .buttonStyle(.link)
            Text("⇧ — выделить подряд, ⌘ — добавить или убрать одно")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(Space.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// «Выбрано 3 письма», а если в выделении и встречи — «Выбрано 4».
    static func title(_ count: Int, letters: Int) -> String {
        letters == count ? String(localized: "Выбрано писем: \(count)") : String(localized: "Выбрано: \(count)")
    }
}

/// От кого, кому, копия, время и ящик. Только имена; адрес — при
/// наведении. Все получатели видны сразу при открытии письма.
struct LetterFields: View {
    let item: TimelineItem
    /// Ящик — когда их несколько; у письма из файла — имя файла.
    var account: String?
    var accountTitle = String(localized: "Ящик")
    var compact = false
    @ViewState private var detailsExpanded = true

    var body: some View {
        let info = item.mail!
        if compact {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.sm) {
                    Text("От").foregroundStyle(Palette.secondaryText)
                    PeopleLine(people: [info.from])
                    Spacer(minLength: Space.xs)
                    Button {
                        detailsExpanded.toggle()
                    } label: {
                        Label("Подробности", systemImage: detailsExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption)
                    }
                    .buttonStyle(.link)
                    .accessibilityAddTraits(detailsExpanded ? .isSelected : [])
                }
                HStack(spacing: Space.sm) {
                    Text("\(Format.dayTitle(item.time)), \(Format.time(item.time))")
                    if let account {
                        Text(account).lineLimit(1).truncationMode(.middle).help(account)
                    }
                }.foregroundStyle(Palette.secondaryText).font(.caption)
                if detailsExpanded {
                    fields(info, includeSender: false)
                }
            }.font(.callout)
                .onChange(of: item.id) { _, _ in detailsExpanded = true }
        } else {
            fields(info, includeSender: true)
        }
    }

    private func fields(_ info: MailInfo, includeSender: Bool) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.lg, verticalSpacing: Space.xs) {
            if includeSender {
                GridRow {
                    Text("От").foregroundStyle(Palette.secondaryText)
                    PeopleLine(people: [info.from])
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !info.to.isEmpty {
                GridRow {
                    Text("Кому").foregroundStyle(Palette.secondaryText)
                    PeopleLine(people: info.to)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !info.cc.isEmpty {
                GridRow {
                    Text("Копия").foregroundStyle(Palette.secondaryText)
                    PeopleLine(people: info.cc)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if includeSender {
                GridRow {
                    Text("Время").foregroundStyle(Palette.secondaryText)
                    Text("\(Format.dayTitle(item.time)), \(Format.time(item.time))")
                }
            }
            if includeSender, let account {
                GridRow {
                    Text(accountTitle).foregroundStyle(Palette.secondaryText)
                    Text(account)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .font(.callout)
    }
}

/// Картинки из сети в письме не загружены — и кнопка «Загрузить».
struct RemoteImagesNotice: View {
    let letter: MailBody
    let load: () -> Void

    var body: some View {
        if let html = letter.html, html.range(of: "src=\"http", options: .caseInsensitive) != nil {
            HStack {
                Image(systemName: "photo.badge.exclamationmark")
                Text("Сетевые картинки заблокированы")
                    .font(.caption)
                    .help("Картинки из сети не загружены — так отправитель не узнает, что письмо открыто.")
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                Spacer(minLength: Space.xs)
                Button("Загрузить", action: load)
                    .controlSize(.small)
                    .fixedSize()
            }
            .padding(Space.md)
            .background(RoundedRectangle(cornerRadius: Radius.md).fill(Palette.notice.opacity(Alpha.tint)))
        }
    }
}

/// Тело письма с переключателем «на листе / тёмным» в тёмной теме.
struct LetterBodyPane: View {
    let letter: MailBody
    let allowRemote: Bool
    let messageID: String?
    /// Письмо на белом листе или в цветах темы; `nil` — как выбрано для всех
    /// писем (`AppModel.letterOnWhite`), а в тёмной теме письмо со своими
    /// цветами — на листе само.
    @Binding var paper: Bool?
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var model: AppModel

    var body: some View {
        MailBodyView(body: letter, allowRemote: allowRemote,
                     paper: PaperToggle.isOn(paper, letter: letter, model: model, dark: colorScheme == .dark),
                     messageID: messageID)
    }
}

/// Тело письма в WebKit: без JavaScript, внешние загрузки заблокированы,
/// ссылки открываются в браузере.
struct MailBodyView: NSViewRepresentable {
    let body: MailBody?
    let allowRemote: Bool
    /// Показать письмо «на бумаге» — в его собственных цветах на белом листе,
    /// в любой теме. `nil` — решить самим: в тёмной теме лист у письма со
    /// своими цветами (`hasOwnColors`).
    var paper: Bool?
    var messageID: String?
    /// Высота документа после загрузки — где просмотр стоит внутри прокрутки
    /// (описание встречи) и своей высоты ему не дано.
    var onHeight: ((CGFloat) -> Void)?
    /// Поля у простого текста: описание встречи стоит в своём поле панели,
    /// и отступ письма сдвигал бы его вправо.
    var textMargin = 16
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.interfaceTextSize) private var interfaceSize
    @EnvironmentObject private var model: AppModel

    /// В письме свои цвета: цветной текст, выделение, заливка ячеек таблиц.
    /// Тёмный стиль стёр бы их — такое письмо показываем как есть, на листе.
    @MainActor private static var lastColorCheck: (html: String, hasColors: Bool)?

    @MainActor static func hasOwnColors(_ html: String?) -> Bool {
        guard let html else { return false }
        if let cached = lastColorCheck, cached.html == html { return cached.hasColors }
        let patterns = [#"(?i)[^-]color\s*:\s*(?!inherit|currentcolor)"#, #"(?i)<font[^>]+color\s*="#,
                        #"(?i)bgcolor\s*="#, #"(?i)background(-color)?\s*:\s*(?!transparent|none|inherit)"#]
        let result = patterns.contains { html.range(of: $0, options: .regularExpression) != nil }
        lastColorCheck = (html, result)
        return result
    }

    /// Лист бумаги: свои цвета письма, светлый фон, скруглённые края.
    static let paperStyle = """
        <style>
        :root { color-scheme: light; }
        html { background: transparent !important; }
        body { background: #FFFFFF !important; color: #1D1D1F; border-radius: 10px;
               padding: 14px !important; margin: 10px !important; }
        </style>
        """

    /// Ссылка без чужого фона. Скопированная из страницы в тёмной теме (Jira:
    /// фон #1D2125, ссылка #579DFF) ссылка приносит фон в разметку письма —
    /// и в светлом письме стоит тёмной плашкой. У ссылок фон почти всегда
    /// такой случайный; выделение цветом в тексте письма не трогаем.
    static let linkStyle = """
        <style>
        a, a *, span:has(> a:only-child) { background: transparent !important; }
        </style>
        """

    /// Письма из Outlook и рассылок красят текст в чёрный прямо в разметке —
    /// на тёмной теме его не прочесть. Поверх письма кладётся стиль: текст
    /// светлый, фоны прозрачные, ссылки голубые; картинки не трогаются.
    /// Стиль в конце документа и с `!important` — перебивает стили письма.
    /// Только на экране: на печати (⌘P) светлый текст на белом не прочесть.
    static let darkStyle = """
        <style>
        @media screen {
        :root { color-scheme: dark; }
        html, body { background: transparent !important; color: #E6E6E6 !important; }
        body *:not(img):not(svg):not(video):not(picture) {
            color: #E6E6E6 !important;
            background-color: transparent !important;
            border-color: rgba(255,255,255,0.18) !important;
        }
        a, a * { color: #6CB6FF !important; }
        }
        </style>
        """

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MailWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        // Без памяти между письмами: куки и кэш удалённых картинок иначе
        // связывали бы одно письмо с другим (трекинг рассылок).
        configuration.websiteDataStore = .nonPersistent()
        InlineImages.install(in: configuration.userContentController, handler: context.coordinator)
        let view = MailWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.images = context.coordinator
        view.setValue(false, forKey: "drawsBackground")
        return view
    }

    func updateNSView(_ view: MailWebView, context: Context) {
        context.coordinator.onHeight = onHeight
        let zoom = interfaceSize == .large ? 1.15 : 1.0
        if view.pageZoom != zoom { view.pageZoom = zoom }
        // Пересказ выделенного — только когда ИИ включён: иначе пункта в меню нет.
        view.summarize = model.aiEnabled ? { [weak model] text in
            await model?.summarizeSelection(text) ?? .failure(.init(code: "disabled", message: ""))
        } : nil
        // Описание встречи вытянуто во всю высоту внутри прокрутки панели:
        // своей прокрутки у него нет, колёсико и трекпад — панели.
        view.forwardsScroll = onHeight != nil
        view.onWidthChange = onHeight == nil ? nil : { [weak view, coordinator = context.coordinator] in
            if let view { coordinator.scheduleMeasure(view) }
        }
        let dark = colorScheme == .dark
        let coordinator = context.coordinator
        guard let body else {
            if coordinator.loadedInput != nil {
                coordinator.loadedInput = nil
                coordinator.generation += 1
                coordinator.navigation = nil
                view.resetForNewDocument()
            }
            view.isHidden = true
            return
        }
        let input = ContentInput(messageID: messageID, html: body.html, text: body.text, allowRemote: allowRemote,
                                 dark: dark, paper: paper, margin: textMargin)
        guard coordinator.loadedInput != input else { return }
        coordinator.loadedInput = input
        coordinator.generation += 1
        let generation = coordinator.generation
        coordinator.navigation = nil
        view.resetForNewDocument()
        view.isHidden = true
        let onPaper = paper ?? (dark && Self.hasOwnColors(body.html))
        let html = (body.html ?? plainDocument(body.text ?? "")) + Self.linkStyle + (onPaper ? Self.paperStyle : dark ? Self.darkStyle : "")

        let controller = view.configuration.userContentController
        if allowRemote {
            controller.removeAllContentRuleLists()
            coordinator.navigation = view.loadHTMLString(html, baseURL: nil)
        } else {
            RemoteBlocker.list { list in
                // Пока правило компилировалось, окно могло показать другое письмо.
                guard coordinator.generation == generation else { return }
                controller.removeAllContentRuleLists()
                if let list {
                    controller.add(list)
                    coordinator.navigation = view.loadHTMLString(html, baseURL: nil)
                } else {
                    // Если WebKit не скомпилировал правило, остаётся безопасный простой текст.
                    let plain = body.text ?? MailModel.plainText(body)
                    coordinator.navigation = view.loadHTMLString(plainDocument(plain), baseURL: nil)
                }
            }
        }
    }

    struct ContentInput: Equatable {
        let messageID: String?
        let html: String?
        let text: String?
        let allowRemote: Bool
        let dark: Bool
        let paper: Bool?
        let margin: Int
    }

    private func plainDocument(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        return """
            <html><head><meta charset="utf-8"><style>
            :root { color-scheme: light dark; }
            body { font: 13px -apple-system, sans-serif; margin: \(textMargin)px; line-height: 1.45; }
            pre { white-space: pre-wrap; font: inherit; margin: 0; }
            </style></head><body><pre>\(escaped)</pre></body></html>
            """
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var loadedInput: ContentInput?
        var generation = 0
        var navigation: WKNavigation?
        var onHeight: ((CGFloat) -> Void)?
        private var measureTask: Task<Void, Never>?

        func scheduleMeasure(_ view: MailWebView) {
            measureTask?.cancel()
            measureTask = Task { [weak self, weak view] in
                do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
                if let self, let view { self.measure(view) }
            }
        }

        /// Картинка, по которой щёлкнули правой кнопкой, — для пунктов меню.
        var menuImage: MailBody.Attachment?
        /// Что было выделено, когда щёлкнули правой кнопкой.
        var menuSelection = ""

        /// Скрипты письма выключены; высоту спрашивает само приложение — в своём
        /// мире (`defaultClient`), письму этот вызов не виден.
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let navigation, navigation === self.navigation else { return }
            webView.isHidden = false
            measure(webView)
        }

        func measure(_ webView: WKWebView) {
            guard let onHeight else { return }
            webView.evaluateJavaScript("document.documentElement.scrollHeight", in: nil, in: .defaultClient) { result in
                if case .success(let value) = result, let height = value as? Double {
                    MainActor.assumeIsolated { onHeight(CGFloat(height)) }
                }
            }
        }

        /// Сообщения скрипта картинок (`InlineImages`): щелчок — открыть,
        /// правая кнопка — запомнить для меню.
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }
            let file = (body["src"] as? String).flatMap { src in
                InlineImage.attachment(fromDataURI: src, number: max(body["number"] as? Int ?? 1, 1))
            }
            switch kind {
            case "open":
                guard let file else { return }
                DebugLog.write("картинка из письма: открыта (\(file.mimeType), \(file.size) байт)")
                AttachmentSaver.open(file)
            default:
                menuImage = file
                menuSelection = body["selection"] as? String ?? ""
            }
        }

        /// Письмо — чужой документ. Разрешено только показать его самого:
        /// переходы (в том числе `<meta refresh>`) и отправка форм — нет,
        /// иначе фишинговая форма «введите пароль» работала бы прямо здесь.
        /// Ссылку, по которой щёлкнули, открывает система — см. `MailLinks`.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            let url = action.request.url
            switch action.navigationType {
            case .linkActivated:
                if let url { MailLinks.open(url) }
                decisionHandler(.cancel)
            case .formSubmitted, .formResubmitted:
                DebugLog.write("письмо: отправка формы из письма заблокирована")
                decisionHandler(.cancel)
            default:
                // Своя загрузка (`loadHTMLString`) — это about:blank; картинки
                // `cid:` и `data:` — не переходы. Всё прочее — мимо.
                let scheme = url?.scheme?.lowercased() ?? "about"
                decisionHandler(scheme == "about" || scheme == "data" ? .allow : .cancel)
            }
        }
    }
}

/// Просмотр письма. Сверх WebKit: описание встречи, вытянутое во всю
/// высоту, отдаёт прокрутку панели; в меню правой кнопки у картинки из
/// письма — свои «Открыть» и «Сохранить»: пункты WebKit без окна браузера
/// и загрузок, которых у просмотра нет, ничего не делают. У выделенного
/// текста — «Кратко пересказать»: ответ модели всплывает рядом.
final class MailWebView: WKWebView, NSSearchFieldDelegate {
    var forwardsScroll = false
    var onWidthChange: (() -> Void)?
    weak var images: MailBodyView.Coordinator?
    /// Пересказ выделенного местной моделью; `nil` — ИИ выключен.
    var summarize: ((String) async -> Result<String, AppModel.ReplyTemplateError>)?
    /// Где щёлкнули правой кнопкой — у этого места всплывёт пересказ.
    private var menuPoint: NSPoint = .zero
    private var summaryPopover: NSPopover?

    override func scrollWheel(with event: NSEvent) {
        // Вбок — себе: широкая таблица в описании листается сама.
        if forwardsScroll, abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX), let next = nextResponder {
            next.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = abs(newSize.width - frame.width) > 0.5
        super.setFrameSize(newSize)
        // Уже стала панель — текст переносится и описание растёт.
        if changed { onWidthChange?() }
        placeFindField()
    }

    // MARK: - Поиск по письму (⌘F, ⌘G)

    /// Поле поиска поверх письма. `NSTextFinder` здесь не годится: открыто
    /// `WKWebView` его клиентом не объявлен, и приведение роняло программу.
    private var findField: NSSearchField?

    override func performTextFinderAction(_ sender: Any?) {
        guard let tag = (sender as? NSValidatedUserInterfaceItem)?.tag,
              let action = NSTextFinder.Action(rawValue: tag) else { return }
        switch action {
        case .showFindInterface: showFindField()
        case .nextMatch: findNext(backwards: false)
        case .previousMatch: findNext(backwards: true)
        case .hideFindInterface: hideFindField()
        default: break
        }
    }

    private func showFindField() {
        let field = findField ?? {
            let field = NSSearchField()
            field.placeholderString = String(localized: "Найти в письме")
            field.sendsSearchStringImmediately = false
            field.target = self
            field.action = #selector(findFromField)
            field.delegate = self
            addSubview(field)
            findField = field
            return field
        }()
        placeFindField()
        window?.makeFirstResponder(field)
    }

    func resetForNewDocument() {
        stopLoading()
        if findField != nil { hideFindField() }
        summaryPopover?.close()
        images?.menuImage = nil
        images?.menuSelection = ""
    }

    private func hideFindField() {
        findField?.removeFromSuperview()
        findField = nil
        window?.makeFirstResponder(self)
    }

    @objc private func findFromField() { findNext(backwards: false) }

    private func findNext(backwards: Bool) {
        guard let text = findField?.stringValue, !text.isEmpty else {
            showFindField()
            return
        }
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        configuration.wraps = true
        find(text, configuration: configuration) { result in
            if !result.matchFound { NSSound.beep() }
        }
    }

    /// Esc в поле — закрыть поиск, ↩ — следующее совпадение.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        hideFindField()
        return true
    }

    /// В правом верхнем углу письма.
    private func placeFindField() {
        guard let findField else { return }
        let width = min(260, bounds.width - 16)
        let height = findField.intrinsicContentSize.height
        findField.frame = NSRect(x: bounds.width - width - 8, y: isFlipped ? 8 : bounds.height - height - 8,
                                 width: width, height: height)
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        menuPoint = convert(event.locationInWindow, from: nil)
        // «Скопировать» WebKit кладёт в меню, только когда что-то выделено.
        let selected = menu.items.contains { $0.identifier?.rawValue == "WKMenuItemIdentifierCopy" }
            || !(images?.menuSelection ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if summarize != nil, selected {
            let item = NSMenuItem(title: String(localized: "Кратко пересказать выделенное"),
                                  action: #selector(summarizeSelection), keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
            item.target = self
            menu.insertItem(item, at: 0)
            menu.insertItem(.separator(), at: 1)
        }
        if selected { CaptureSources.addCommand(to: menu, for: self) }
        let useless: Set<String> = ["WKMenuItemIdentifierOpenImageInNewWindow", "WKMenuItemIdentifierDownloadImage"]
        guard let index = menu.items.firstIndex(where: { useless.contains($0.identifier?.rawValue ?? "") }) else { return }
        menu.items.filter { useless.contains($0.identifier?.rawValue ?? "") }.forEach(menu.removeItem)
        let open = NSMenuItem(title: String(localized: "Открыть картинку"), action: #selector(openImage), keyEquivalent: "")
        let save = NSMenuItem(title: String(localized: "Сохранить картинку…"), action: #selector(saveImage), keyEquivalent: "")
        for (offset, item) in [open, save].enumerated() {
            item.target = self
            menu.insertItem(item, at: min(index + offset, menu.items.count))
        }
    }

    /// Выделенное спрашиваем у страницы в момент выбора пункта: запомненное
    /// при щелчке — запасной путь, если страница не ответила.
    @objc private func summarizeSelection() {
        let remembered = images?.menuSelection ?? ""
        evaluateJavaScript("window.getSelection().toString()", in: nil, in: .defaultClient) { [weak self] result in
            MainActor.assumeIsolated {
                var text = remembered
                if case .success(let value) = result, let current = value as? String,
                   !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    text = current
                }
                self?.showSummary(of: text)
            }
        }
    }

    private func showSummary(of text: String) {
        guard let summarize, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return NSSound.beep() }
        summaryPopover?.close()
        let state = TextDigest(length: text.count)
        let controller = NSHostingController(rootView: TextDigestView(state: state).glassControls())
        controller.sizingOptions = .preferredContentSize
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = controller
        popover.show(relativeTo: NSRect(x: menuPoint.x - 1, y: menuPoint.y - 1, width: 2, height: 2),
                     of: self, preferredEdge: .maxY)
        summaryPopover = popover
        Task { state.result = await summarize(text) }
    }

    /// Картинку из сети (её адрес — не `data:`) не открыть: пусто — молча.
    @objc private func openImage() {
        guard let file = images?.menuImage else { return NSSound.beep() }
        DebugLog.write("картинка из письма: открыта из меню (\(file.mimeType))")
        AttachmentSaver.open(file)
    }

    @objc private func saveImage() {
        guard let file = images?.menuImage else { return NSSound.beep() }
        do {
            _ = try AttachmentSaver.saveAs(file)
        } catch {
            DebugLog.write("картинка из письма: не сохранена — \(error.localizedDescription)")
        }
    }
}

/// Скрипт приложения для картинок письма — в своём мире: скрипты самого
/// письма выключены, а этот письму не виден и в его переменные не ходит.
/// Щелчок по картинке (не по ссылке) открывает её в Просмотре.
@MainActor
enum InlineImages {
    static let world = WKContentWorld.world(name: "trudaybook-images")

    static func install(in controller: WKUserContentController, handler: WKScriptMessageHandler) {
        controller.add(handler, contentWorld: world, name: "image")
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd,
                                              forMainFrameOnly: true, in: world))
    }

    private static let script = """
        (() => {
          const post = (kind, img) => window.webkit.messageHandlers.image.postMessage({
            kind, src: img ? img.src : "", number: img ? Array.from(document.images).indexOf(img) + 1 : 0 });
          const imageAt = (target) => target && target.closest ? target.closest("img") : null;
          document.addEventListener("click", (event) => {
            const img = imageAt(event.target);
            if (!img || img.closest("a") || !img.src.startsWith("data:")) return;
            event.preventDefault();
            post("open", img);
          }, true);
          document.addEventListener("contextmenu", (event) => {
            const img = imageAt(event.target);
            window.webkit.messageHandlers.image.postMessage({
              kind: "menu", src: img ? img.src : "", number: img ? Array.from(document.images).indexOf(img) + 1 : 0,
              selection: String(window.getSelection()) });
          }, true);
          const style = document.createElement("style");
          style.textContent = 'img[src^="data:"]:not(a img) { cursor: zoom-in; }';
          document.documentElement.appendChild(style);
        })();
        """
}

/// Правило WebKit, запрещающее любые загрузки из сети. Компилируется один раз.
@MainActor
private enum RemoteBlocker {
    private static var compiled: WKContentRuleList?
    private static var waiting: [(WKContentRuleList?) -> Void] = []

    static func list(_ completion: @escaping (WKContentRuleList?) -> Void) {
        if let compiled { return completion(compiled) }
        waiting.append(completion)
        guard waiting.count == 1 else { return }
        let rules = #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}]"#
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "trudaybook-block-remote", encodedContentRuleList: rules
        ) { list, _ in
            MainActor.assumeIsolated {
                compiled = list
                let callbacks = waiting
                waiting = []
                callbacks.forEach { $0(list) }
            }
        }
    }
}

// MARK: - Встреча

private struct EventDetail: View {
    @EnvironmentObject private var model: AppModel
    let item: TimelineItem
    @ViewState private var askDelete = false
    /// Картинки из сети в описании — по нажатию, как в письме.
    @ViewState private var showRemote = false
    @ViewState private var descriptionHeight: CGFloat = 120

    /// Встреча отменена организатором — убрать её из календаря одной кнопкой
    /// (письмо об отмене, если оно есть, уйдёт в архив).
    private var cancelledBanner: some View {
        HStack(spacing: Space.lg) {
            Image(systemName: "calendar.badge.minus").foregroundStyle(Palette.dangerText)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Встреча отменена").font(.callout.weight(.semibold))
                Text("Организатор её отменил — в календаре она осталась.").font(.caption).foregroundStyle(Palette.secondaryText)
            }
            Spacer(minLength: 8)
            Button {
                model.removeCancelledEvent(item)
            } label: {
                if model.removingCancelled == item.id {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Удалить из календаря", systemImage: "trash")
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.danger)
            .disabled(model.removingCancelled != nil || !canDelete)
        }
        .padding(Space.lg)
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Palette.danger.opacity(Alpha.wash)))
    }

    /// Удалить можно из календаря, который разрешает правку, — и чужую
    /// встречу тоже: она уйдёт только из своего календаря.
    private var canDelete: Bool {
        guard let info = item.event else { return false }
        let calendar = model.calendarSources.first { $0.id == info.calendarID }
        return calendar?.isWritable ?? info.canEdit
    }

    var body: some View {
        let info = item.event!
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                InspectorHeader(item: item)

                if info.isCancelled { cancelledBanner }

                // Без подписи «Тема»: крупный заголовок и так читается темой.
                Text(item.title).font(.title2.weight(.semibold)).textSelection(.enabled)
                    .strikethrough(info.isCancelled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Field(title: String(localized: "Время")) {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(Format.when(item))
                        if info.isRecurring {
                            Label(info.recurrenceSummary ?? String(localized: "Повторяющаяся встреча"), systemImage: "repeat")
                                .font(.caption).foregroundStyle(Palette.secondaryText)
                        }
                        // Календарь и цвет — одной кнопкой «● Работа ⌄»: раньше
                        // название было цветным текстом (на тёмном фоне не
                        // читалось), а «Цвет» рядом не было видно, что нажимается.
                        Menu {
                            EventColorMenu(item: item)
                        } label: {
                            // Картинкой, а не `Circle`: подпись меню рисует только текст и картинку.
                            Label {
                                Text(info.calendarTitle)
                            } icon: {
                                Image(nsImage: EventPalette.swatch(item.color ?? RGB(item.swiftUIColor), size: 10))
                            }
                            .font(.callout)
                        }
                        .menuStyle(.button)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                        .help(info.isRecurring ? String(localized: "Календарь встречи. Цвет этой встречи или всей серии — только в Trudaybook")
                                               : String(localized: "Календарь встречи. Цвет встречи — только в Trudaybook"))
                    }
                }

                if let link = info.link {
                    Field(title: String(localized: "Ссылка")) {
                        VStack(alignment: .leading, spacing: Space.sm) {
                            Button {
                                MeetingOpener.open(link)
                            } label: {
                                Label("Подключиться · \(link.provider.rawValue)", systemImage: "video.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .help(link.url.absoluteString)
                            autoJoinToggle(item)
                        }
                    }
                } else if let location = info.location, !location.isEmpty {
                    Field(title: String(localized: "Место")) { Text(location).textSelection(.enabled) }
                }

                Field(title: String(localized: "Участники")) {
                    if info.attendees.isEmpty {
                        Text("Только вы").foregroundStyle(Palette.secondaryText)
                    } else {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            ForEach(info.attendees, id: \.self) { attendee in
                                let response = info.response(of: attendee)
                                HStack(spacing: Space.sm) {
                                    Image(systemName: icon(response))
                                        .foregroundStyle(color(response))
                                        .frame(width: 16)
                                    Text(attendee.isMe ? String(localized: "Вы") : attendee.person.display)
                                        .help(attendee.person.address ?? "")
                                    if attendee.person == info.organizer {
                                        Text("организатор").font(.caption).foregroundStyle(Palette.secondaryText)
                                    }
                                }
                            }
                        }
                    }
                }

                // Чужая встреча — ответить прямо здесь, не ища приглашения в почте.
                let answers = info.myResponse != nil && !info.isCancelled
                if answers {
                    Field(title: String(localized: "Ваш ответ")) {
                        EventResponseBlock(item: item).id(item.id)
                    }
                }

                CollapsingFlow(expanded: true, spacing: Space.sm, lineSpacing: Space.sm) {
                    ActionButtons(item: item, titles: [.archive: String(localized: "Разобрано"), .reply: String(localized: "Организатору"),
                                                       .replyAll: String(localized: "Всем участникам"),
                                                       .decline: info.canEdit ? String(localized: "Отменить") : String(localized: "Отклонить")],
                                  hidden: answers ? [.decline] : [])
                    HoverIconButton(title: String(localized: "Переслать…"), symbol: ForwardButton.symbol,
                                    help: model.canForwardEvent(item)
                                        ? String(localized: "Переслать приглашение на встречу")
                                        : String(localized: "У встречи нет организатора — переслать приглашение не к кому привязать")) {
                        model.forwardEventTarget = item
                    }
                    .disabled(!model.canForwardEvent(item))
                    HoverIconButton(title: String(localized: "Изменить…"), symbol: "pencil",
                                    help: info.canEdit ? String(localized: "Время, повтор, участники, описание")
                                                       : String(localized: "Изменить встречу может только организатор")) {
                        model.startEditing(item)
                    }
                    .disabled(!info.canEdit)
                    HoverIconButton(title: String(localized: "Удалить…"), symbol: "trash", tint: Palette.danger) {
                        askDelete = true
                    }
                    .disabled(!canDelete)
                }
                .confirmationDialog(info.isRecurring ? String(localized: "Удалить повторяющуюся встречу") : String(localized: "Удалить встречу «\(item.title)»?"),
                                    isPresented: $askDelete) {
                    if info.isRecurring {
                        ForEach(RecurrenceScope.allCases, id: \.self) { scope in
                            Button(scope.title, role: .destructive) { model.deleteEvent(item, scope: scope) }
                        }
                    } else {
                        Button("Удалить", role: .destructive) { model.deleteEvent(item, scope: .thisEvent) }
                    }
                } message: {
                    if info.attendees.contains(where: { !$0.isMe }) {
                        Text(info.canEdit ? String(localized: "Участники получат отмену встречи.") : String(localized: "Встреча удалится только из вашего календаря."))
                    }
                }

                if !info.canReschedule {
                    Label("Встречу назначил другой человек — перенести её может только организатор.",
                          systemImage: "lock")
                        .font(.caption)
                        .foregroundStyle(Palette.secondaryText)
                }

                if let rich = model.eventBody {
                    if !rich.attachments.isEmpty {
                        ReceivedAttachments(files: rich.attachments)
                            .id(item.id)
                    }
                    if rich.html != nil {
                        Field(title: String(localized: "Описание")) {
                            VStack(alignment: .leading, spacing: Space.sm) {
                                if !showRemote {
                                    RemoteImagesNotice(letter: rich) { showRemote = true }
                                }
                                MailBodyView(body: rich, allowRemote: showRemote, onHeight: { height in
                                    descriptionHeight = min(max(height, 40), 30_000)
                                })
                                .frame(height: descriptionHeight)
                                .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                            }
                        }
                    }
                }
                if model.eventBody?.html == nil, let notes = info.notes, !notes.isEmpty {
                    // Просмотром письма, а не `Text`: у выделенного в нём есть
                    // «Кратко пересказать», как в письме.
                    Field(title: String(localized: "Описание")) {
                        MailBodyView(body: MailBody(text: notes), allowRemote: false, onHeight: { height in
                            descriptionHeight = min(max(height, 20), 30_000)
                        }, textMargin: 0)
                        .frame(height: descriptionHeight)
                    }
                }
            }
            .padding(Space.xxl)
        }
    }

    /// Подключиться само — у любой встречи со ссылкой, и у чужой: окна
    /// правки у неё нет, а отметка всё равно только своя, на этом Mac.
    @ViewBuilder
    private func autoJoinToggle(_ item: TimelineItem) -> some View {
        let possible = AutoJoinRules.canAutoJoin(item)
        Toggle(isOn: Binding(get: { possible && model.autoJoins(item) },
                             set: { model.setAutoJoin($0, for: item) })) {
            Text("Автоподключение")
        }
        .toggleStyle(GlassCheckboxStyle())
        .disabled(!possible)
        .help(possible
              ? String(localized: "Ссылка откроется сама, когда встреча начнётся. Для всех встреч — в Настройках → Календари.")
              : String(localized: "Сама открывается только ссылка Zoom, Teams, Google Meet, Телемоста, Webex или Whereby у неотменённой и неотклонённой встречи."))
    }

    private func icon(_ response: Attendee.Response) -> String {
        switch response {
        case .accepted: return "checkmark.circle.fill"
        case .declined: return "xmark.circle.fill"
        case .tentative: return "questionmark.circle.fill"
        case .pending, .unknown: return "circle"
        }
    }

    private func color(_ response: Attendee.Response) -> Color {
        switch response {
        case .accepted: return Palette.success
        case .declined: return Palette.danger
        case .tentative: return Palette.warning
        case .pending, .unknown: return .secondary
        }
    }
}

// MARK: - Напоминание

private struct ReminderDetail: View {
    @EnvironmentObject private var model: AppModel
    let item: TimelineItem

    var body: some View {
        let info = item.reminder!
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                InspectorHeader(item: item)
                Field(title: String(localized: "Напоминание")) {
                    Text(item.title).font(.title2.weight(.semibold)).textSelection(.enabled)
                }
                Field(title: String(localized: "Срок")) {
                    Text(info.hasTime ? "\(Format.dayTitle(item.time)), \(Format.time(item.time))"
                                      : Format.dayTitle(item.time))
                }
                Field(title: String(localized: "Список")) { Text(info.listTitle) }
                HStack(spacing: Space.sm) {
                    ActionButtons(item: item, titles: [.archive: String(localized: "Выполнено"), .decline: String(localized: "Удалить")])
                }
                if let notes = info.notes, !notes.isEmpty {
                    Field(title: String(localized: "Заметки")) { Text(notes).textSelection(.enabled) }
                }
            }
            .padding(Space.xxl)
        }
    }
}

// MARK: - Ответ

/// Редактор ответа: свой текст с оформлением сверху, исходное письмо —
/// под чертой со своим оформлением, как в Mail. Символов «>» здесь нет:
/// они появляются только в текстовой копии уходящего письма.
struct ComposerView: View {
    @EnvironmentObject private var model: AppModel
    /// Исходное письмо или встреча; `nil` — новое письмо.
    let item: TimelineItem?
    /// Черновик: у правой панели — модели (`draft`), у отдельного
    /// окна — свой (`ComposeWindow`).
    @Binding var draft: OutgoingMail?
    var isSending: Bool
    var onSend: () -> Void
    var onCancel: () -> Void
    var recoveryReplyID: String? = nil
    var canOpenInWindow = false
    var transferredDraft = false
    var initialSelection: NSRange? = nil
    @ViewState private var transferring = false
    @ViewState private var initialFocusPending = true
    @StateObject private var editor = RichTextController()
    @StateObject private var keeper = DraftKeeper()
    /// «Отмена» с правками — спросить, оставить ли черновик.
    @ViewState private var askKeep = false
    @ViewState private var askEmptySubject = false
    @FocusState private var recipientFocused: Bool
    @FocusState private var subjectFocused: Bool
    @ViewState private var composerHeaderHeight: CGFloat = 0
    @ViewState private var to: [Person] = []
    @ViewState private var cc: [Person] = []
    @ViewState private var bcc: [Person] = []
    @ViewState private var showCc = false
    /// Строка скрытой копии свёрнута, пока её не раскроют (или пока в ней нет адресов).
    @ViewState private var showBcc = false
    /// Набранное в полях адресов и ещё не ставшее плашкой.
    @ViewState private var toText = ""
    @ViewState private var ccText = ""
    @ViewState private var bccText = ""
    @ViewState private var subject = ""
    @ViewState private var includeQuote = true
    /// Подпись, которая сейчас стоит в тексте, — чтобы заменить её при смене ящика.
    @ViewState private var appliedSignature: String?
    /// Шаблон ответа от Trunook: готовится, не вышел или ещё не просили.
    @ViewState private var assist: ReplyAssist = .idle
    /// Правка выделенного моделью: идёт, не вышла или нет.
    @ViewState private var rewriting: ReplyAssist = .idle
    /// Высота цитаты под ручкой — одна на все ответы.
    @AppStorage("composerQuoteHeight") private var quoteHeight = ComposerView.defaultQuoteHeight

    enum ReplyAssist: Equatable {
        case idle
        case loading
        case failed(code: String, message: String)
    }

    var body: some View {
        composerLifecycle
            .alert("Письмо без темы", isPresented: $askEmptySubject) {
                Button("Указать тему", role: .cancel) { subjectFocused = true }
                Button("Отправить без темы") { sendConfirmed() }
            } message: { Text("Тема письма не указана. Отправить письмо без темы?") }
            .confirmationDialog(String(localized: "Сохранить письмо в «Черновиках»?"), isPresented: $askKeep) {
                Button("Сохранить") { keeper.saveAndFinish(); onCancel() }
                Button("Не сохранять", role: .destructive) { keeper.discard(keepingOpened: openedDraft); onCancel() }
                Button("Продолжить", role: .cancel) {}
            } message: {
                Text(openedDraft ? String(localized: "Не сохранив, вы потеряете правки после последнего сохранения.")
                                 : String(localized: "Письмо можно будет продолжить из папки «Черновики»."))
            }
    }

    private var composerLayout: some View {
        VStack(spacing: 0) {
            composerActions
            GeometryReader { available in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    composerHeader
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerHeaderHeight = $0 }
                    composerContent
                        .frame(height: max(draft?.quote == nil ? 160 : 300,
                                           available.size.height - composerHeaderHeight - Space.xl))
                        .padding(.bottom, Space.xl)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            }
        }
    }

    private var composerLifecycle: some View {
        composerTrackingRecipients
            .onChange(of: includeQuote) { keeper.changed() }
            .onChange(of: draft?.attachments.count) { keeper.changed() }
            .onChange(of: draft) { _, new in if let new { base = new } }
            .onChange(of: isSending) { _, sending in if !sending, draft != nil { keeper.sendFailed() } }
            .onDisappear { keeper.left() }
    }

    private var composerTrackingRecipients: some View {
        composerFocus
            .onChange(of: to) { keeper.changed() }
            .onChange(of: cc) { keeper.changed() }
            .onChange(of: bcc) { keeper.changed() }
            .onChange(of: toText) { keeper.changed() }
            .onChange(of: ccText) { keeper.changed() }
            .onChange(of: bccText) { keeper.changed() }
            .onChange(of: subject) { keeper.changed() }
    }

    private var composerFocus: some View {
        composerSetup
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
                if let window = notification.object as? NSWindow, window === editor.textView?.window {
                    focusInitialText()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                focusInitialText()
            }
    }

    /// AppKit может назначить первый элемент SwiftUI при активации окна.
    /// Повторяем начальный фокус после активации, не перехватывая ввод
    /// пользователя в другом текстовом поле.
    private func focusInitialText() {
        guard initialFocusPending, let view = editor.textView, let window = view.window else { return }
        if !recipientFocused && !subjectFocused { editor.focus() }
        guard NSApp.isActive, window.isKeyWindow else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            guard initialFocusPending, view.window === window, NSApp.isActive, window.isKeyWindow else { return }
            if !(window.firstResponder is NSTextView), !recipientFocused, !subjectFocused { editor.focus() }
            initialFocusPending = false
        }
    }

    private var composerSetup: some View {
        composerLayout
            .onAppear {
                load()
                keeper.model = model
                editor.onChange = { keeper.changed() }
                editor.onPasteFiles = { urls in addAttachments(urls.compactMap(AttachmentFiles.load)) }
                editor.onRewrite = model.aiEnabled ? { rewrite($0) } : nil
                if model.options.template, model.options.snapshotPath != nil, let item, item.kind == .mail {
                    requestTemplate(item)
                }
            }
            .disabled(transferring)
            .onReceive(NotificationCenter.default.publisher(for: .openDraftInWindow)) { _ in
                if canOpenInWindow { openInWindow() }
            }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                AttachmentFiles.dropped(providers) { addAttachments($0) }
            }
    }

    private var composerActions: some View {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.sm) {
                    composerTitle
                    draftStatus.fixedSize()
                    Spacer(minLength: Space.xs)
                    senderControl.fixedSize(horizontal: true, vertical: false)
                    sendButtons
                }
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack(spacing: Space.xs) {
                        composerTitle
                        Spacer(minLength: 0)
                        sendButtons
                    }
                    HStack(spacing: Space.sm) {
                        senderControl
                        Spacer(minLength: 0)
                        draftStatus
                    }
                }
            }
            .padding([.horizontal, .top], Space.xxl)
            .padding(.bottom, Space.lg)
    }

    private var composerHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.accounts.isEmpty || model.options.demo {
                Text("Отправка тестовая: письмо никуда не уйдёт")
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .padding(.horizontal, Space.xxl)
                    .padding(.bottom, Space.md)
            }

            // Получатели — плашками с поиском, как участники встречи.
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.md, verticalSpacing: Space.md) {
                GridRow {
                    Text("Кому").foregroundStyle(Palette.secondaryText)
                    HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                        PeopleField(people: $to, text: $toText, placeholder: String(localized: "имя или адрес"), inputFocus: $recipientFocused, fieldLabel: String(localized: "Кому"))
                        if !showCc {
                            Button("Копия") { showCc = true }.buttonStyle(.link).font(.caption)
                                .help("Добавить получателей в копию")
                        }
                        if !showCc && !showBcc {
                            Button("Скрытая") { showBcc = true }.buttonStyle(.link).font(.caption)
                        }
                    }
                }
                if showCc {
                    GridRow {
                    Text("Копия").foregroundStyle(Palette.secondaryText)
                    HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                        PeopleField(people: $cc, text: $ccText, placeholder: String(localized: "имя или адрес"), fieldLabel: String(localized: "Копия"))
                        if !showBcc {
                            Button("Скрытая") { withAnimation(HoverMotion.animation) { showBcc = true } }
                                .buttonStyle(.link)
                                .font(.caption)
                                .help("Добавить скрытую копию: эти получатели не видны остальным")
                        }
                    }
                    }
                }
                if showBcc {
                    GridRow {
                        Text("Скрытая").foregroundStyle(Palette.secondaryText)
                        PeopleField(people: $bcc, text: $bccText, placeholder: String(localized: "имя или адрес — другим не видно"), fieldLabel: String(localized: "Скрытая копия"))
                    }
                }
                GridRow {
                    Text("Тема").foregroundStyle(Palette.secondaryText)
                    TextField("", text: $subject)
                        .accessibilityLabel(Text("Тема письма"))
                        .focused($subjectFocused)
                        .textFieldStyle(GlassTextFieldStyle())
                }
            }
            .padding(.horizontal, Space.xxl)

            // Вложения — под темой, над текстом: внизу, под длинным письмом
            // и цитатой, их не было видно.
            AttachmentChips(files: attachments)
                .padding(.horizontal, Space.xxl)
                .padding(.top, Space.lg)

            formatBar
                .padding(.horizontal, Space.xxl)
                .padding(.top, Space.lg)

        }
    }

    private var composerTitle: some View {
        Label(item == nil ? String(localized: "Новое письмо") : item?.kind == .mail ? String(localized: "Ответ") : String(localized: "Письмо участникам"),
              systemImage: item == nil ? "square.and.pencil" : "arrowshape.turn.up.left")
            .font(.headline)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder private var senderControl: some View {
        if model.accounts.count > 1 {
            HStack(spacing: Space.xs) {
                Text("от").font(.caption).foregroundStyle(Palette.secondaryText)
                GlassPicker("От", selection: sender) {
                    ForEach(model.accounts) { Text($0.email).tag(Optional($0.id)) }
                }
                .labelsHidden()
                .help("С какого ящика отправить")
            }
        } else {
            Text(model.accounts.first.map { String(localized: "от \($0.email)") } ?? model.mailName)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var composerContent: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 0) {
                    // Белый лист — поле письма белое и светлое в любой теме.
                    RichTextEditorView(controller: editor, onWhite: model.letterOnWhite, autofocus: true)
                        .frame(minHeight: Self.minEditorHeight, maxHeight: .infinity)
                        .glassFieldSurface(multiline: true, whitePaper: model.letterOnWhite)
                        .padding(.horizontal, Space.xxl)
                        .padding(.vertical, Space.md)

                if let quote = draft?.quote {
                    quoteSection(quote, available: geometry.size.height)
                }
            }
        }
    }

    /// Черновик открыли из папки «Черновики» — «Не сохранять» его не стирает.
    private var openedDraft: Bool { initialHandle != nil }

    @ViewState private var initialHandle: String?
    /// Черновик, каким его видели последним: модель обнуляет `draft`
    /// при выборе другого письма раньше, чем окно ввода уходит.
    @ViewState private var base: OutgoingMail?

    /// «Сохранено» у заголовка — видно, что письмо не потеряется.
    @ViewBuilder
    private var draftStatus: some View {
        switch keeper.status {
        case .saving:
            Text("Сохраняется…").font(.caption).foregroundStyle(Palette.secondaryText)
        case .saved(let time):
            Text("Черновик · \(Format.time(time))").font(.caption).foregroundStyle(Palette.secondaryText)
                .help("Письмо сохранено в «Черновики» ящика — его можно продолжить оттуда")
        case .failed(let message):
            Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(Palette.warningText)
                .help(message)
        case .localOnly(let message):
            Label("Черновик на этом Mac", systemImage: "internaldrive")
                .font(.caption).foregroundStyle(Palette.warningText).help(message)
        case .idle:
            EmptyView()
        }
    }

    private func cancel() {
        if keeper.isEdited {
            askKeep = true
        } else {
            keeper.discard(keepingOpened: openedDraft)
            onCancel()
        }
    }

    /// Вложения живут в черновике: переживают перерисовку редактора.
    private var attachments: Binding<[MailBody.Attachment]> {
        Binding(get: { draft?.attachments ?? [] }, set: { draft?.attachments = $0 })
    }

    private func addAttachments(_ files: [MailBody.Attachment]) {
        guard !files.isEmpty else { return }
        draft?.attachments.append(contentsOf: files)
    }

    /// Ящик отправителя. Хранится в черновике, чтобы выбор пережил
    /// перерисовку редактора.
    private var sender: Binding<String?> {
        Binding(
            get: { draft?.accountID },
            set: { account in
                draft?.accountID = account
                applySignature()
            }
        )
    }

    /// Подпись ящика «от» в конце текста; сменили ящик — меняется и она.
    private func applySignature() {
        let signature = model.richSignatureForDraft(accountID: draft?.accountID, isReply: item != nil)
        editor.setSignature(signature, replacing: appliedSignature)
        appliedSignature = signature.string
    }

    private var sendButtons: some View {
        HStack(spacing: Space.sm) {
            if canOpenInWindow {
                OpenInWindowButton(action: openInWindow)
                    .disabled(isSending || transferring)
            }
            Button("Отмена") { cancel() }
                .keyboardShortcut(.cancelAction)
            Button {
                if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { askEmptySubject = true }
                else { sendConfirmed() }
            } label: {
                if isSending { ProgressView().controlSize(.small) } else { Text("Отправить") }
            }
            // Курсор в поле чата — ⌘↩ отправляет вопрос ассистенту, не письмо.
            .keyboardShortcut(model.chatInputFocused ? nil : KeyboardShortcut(.return, modifiers: .command))
            .buttonStyle(.borderedProminent)
            .disabled(isSending)
            .help("Отправить · ⌘↩")
        }
        .fixedSize()
    }

    private func openInWindow() {
        guard !isSending, !transferring, let current = snapshot() else { return }
        transferring = true
        let serial = model.draftSerial
        let selection = editor.textView?.selectedRange()
        Task {
            let moved = await keeper.transfer(current)
            if model.draftSerial == serial { onCancel() }
            ComposeWindow.show(moved, model: model, replyingTo: recoveryReplyID, item: item, transferred: true, selection: selection)
        }
    }

    private func sendConfirmed() {
        guard !isSending, let updated = snapshot() else { return }
        draft = updated
        keeper.sendStarted()
        onSend()
    }

    /// Полю ввода всегда остаётся столько — даже если цитату вытянули вверх.
    static let minEditorHeight: Double = 120
    static let defaultQuoteHeight: Double = 200

    /// Цитата под ручкой: высота — сколько человек вытянул, но не больше,
    /// чем оставляет полю ввода его минимум.
    @ViewBuilder
    private func quoteSection(_ quote: OutgoingMail.Quote, available: Double) -> some View {
        // Ручка, галочка и подпись цитаты, поля и вложения над ней.
        let reserved = Self.minEditorHeight + 120
        let upper = max(60, available - reserved)
        let height = min(max(quoteHeight, 60), upper)
        VStack(alignment: .leading, spacing: Space.sm) {
            if includeQuote {
                ResizeHandle(value: $quoteHeight, current: height, range: 60...upper, dimension: .height,
                             growsTowardStart: true, reset: Self.defaultQuoteHeight,
                             name: String(localized: "высота цитаты"), alwaysVisible: true, thickness: Space.xl)
            }
            Toggle("Цитировать исходное письмо", isOn: $includeQuote)
                .toggleStyle(GlassCheckboxStyle())
                .font(.callout)
            if includeQuote {
                Text(quote.attribution)
                    .lineLimit(2)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                HStack(spacing: 0) {
                    Rectangle().fill(Fill.strong).frame(width: 2)
                    MailBodyView(body: MailBody(html: quote.html, text: quote.text), allowRemote: false,
                                 paper: model.letterOnWhite ? true : nil)
                }
                .frame(height: height)
                .opacity(0.85)
            }
        }
        .padding(.horizontal, Space.xxl)
    }

    /// Кнопки оформления, вложения и ссылка.
    private var formatBar: some View {
        RichFormatControls(editor: editor) {
            RichFormatButton(symbol: "paperclip", help: String(localized: "Прикрепить файлы (или перетащите их сюда)"),
                             title: String(localized: "Вложения")) {
                addAttachments(AttachmentFiles.choose())
                editor.focus()
            }
            if model.aiEnabled { rewriteMenu }
            PaperToggle(paper: composerPaper, showTitle: true)
        }
        .buttonStyle(.borderless)
    }

    /// У окна ответа своего выбора нет — только общий: лист у поля и у цитаты.
    private var composerPaper: Binding<Bool?> {
        Binding(get: { nil }, set: { _ in })
    }

    /// Всё ИИ окна письма — под ✨: шаблон ответа (у ответа на письмо) и
    /// правка выделенного — исправить ошибки, улучшить написание, структуру,
    /// тон. Ответ модели встаёт на место выделенного; ⌘Z возвращает как было.
    @ViewBuilder
    private var rewriteMenu: some View {
        let canTemplate = item?.kind == .mail
        Menu {
            if let item, canTemplate {
                Button { requestTemplate(item) } label: {
                    Label("Подготовить шаблон ответа", systemImage: "text.bubble")
                }
                .disabled(assist == .loading)
                Divider()
            }
            Section(editor.hasSelection ? String(localized: "Выделенный текст") : String(localized: "Выделите текст в письме")) {
                ForEach(ModelPrompts.Rewrite.allCases, id: \.self) { action in
                    Button { rewrite(action) } label: { Label(action.title, systemImage: action.symbol) }
                        .disabled(!editor.hasSelection)
                }
            }
        } label: {
            Label("ИИ", systemImage: "sparkles")
                .frame(minHeight: ControlMetrics.fieldHeight)
        }
        .menuStyle(.borderlessButton)
        .frame(height: ControlMetrics.fieldHeight)
        .fixedSize()
        .disabled(rewriting == .loading || assist == .loading)
        .labelHelp(canTemplate
            ? String(localized: "ИИ: шаблон ответа на письмо, правка выделенного текста. Модель — только на этом Mac.")
            : String(localized: "ИИ: исправить ошибки, улучшить написание или структуру выделенного текста. Модель — только на этом Mac."))
        // Шаблон ответа: модель читает письмо и прошлую переписку и пишет
        // черновик, где отвечено на каждый вопрос; решений не принимает.
        switch assist {
        case .loading:
            ProgressView().controlSize(.small).padding(.leading, Space.xs)
            Text("Модель читает переписку…").font(.caption).foregroundStyle(Palette.secondaryText)
        case let .failed(code, message):
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.warningText).padding(.leading, Space.xs)
            Text(message).font(.caption).foregroundStyle(Palette.secondaryText).lineLimit(1)
                .help(SummaryPlaque.advice(code) ?? message)
        case .idle:
            EmptyView()
        }
        switch rewriting {
        case .loading:
            ProgressView().controlSize(.small).padding(.leading, Space.xs)
            Text("Модель правит текст…").font(.caption).foregroundStyle(Palette.secondaryText)
        case let .failed(code, message):
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.warningText).padding(.leading, Space.xs)
            Text(message).font(.caption).foregroundStyle(Palette.secondaryText).lineLimit(1)
                .help(SummaryPlaque.advice(code) ?? message)
        case .idle:
            EmptyView()
        }
    }

    private func rewrite(_ action: ModelPrompts.Rewrite) {
        guard rewriting != .loading, let (range, text) = editor.selection() else { return }
        rewriting = .loading
        Task {
            switch await model.rewrite(text, action) {
            case .success(let result):
                rewriting = editor.replace(range, expected: text, with: result) ? .idle
                    : .failed(code: "changed", message: String(localized: "Текст поменяли, пока модель работала, — выделите его и попробуйте снова."))
            case .failure(let error):
                rewriting = .failed(code: error.code, message: error.message)
            }
        }
    }

    /// «Подготовить шаблон ответа» (меню ✨): решения, сроки и суммы модель
    /// оставляет пометками в скобках — их вписывает человек.
    private func requestTemplate(_ item: TimelineItem) {
        assist = .loading
        Task {
            switch await model.prepareReplyTemplate(for: item) {
            case .success(let text):
                editor.insertTemplate(text)
                assist = .idle
            case .failure(let error):
                assist = .failed(code: error.code, message: error.message)
            }
        }
    }

    private func load() {
        guard let draft else { return }
        to = draft.to
        cc = draft.cc
        bcc = draft.bcc
        showCc = !draft.cc.isEmpty
        showBcc = !draft.bcc.isEmpty
        subject = draft.subject
        initialHandle = draft.draftHandle
        base = draft
        // Поле текста появляется чуть позже — текст и подпись после него.
        let text = draft.text
        DispatchQueue.main.async {
            if let data = draft.recoveryRichText, let rich = NoteRichText.decode(data, type: .rtfd) {
                editor.load(rich)
            } else { editor.prefill(text) }
            if draft.draftHandle == nil, draft.recoveryID == nil, !transferredDraft {
                applySignature()
            } else {
                // Продолжаем черновик: подпись в тексте уже есть.
                appliedSignature = model.richSignatureForDraft(accountID: draft.accountID, isReply: item != nil).string
            }
            if let start = snapshot() {
                let reply = recoveryReplyID ?? (draft.inReplyTo == nil ? nil : item?.id)
                keeper.start(start, original: draft, replyID: reply, snapshot: snapshot)
            }
            recipientFocused = false
            if let initialSelection, let view = editor.textView {
                let length = (view.string as NSString).length
                let location = min(initialSelection.location, length)
                let range = NSRange(location: location, length: min(initialSelection.length, length - location))
                view.setSelectedRange(range)
                view.scrollRangeToVisible(range)
            }
            focusInitialText()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focusInitialText() }
        }
    }

    /// Письмо как сейчас в окне. `nil` — поля ввода уже нет (окно закрыто):
    /// пустой текст вместо настоящего черновик бы затёр.
    private func snapshot() -> OutgoingMail? {
        guard var updated = draft ?? base, editor.textView != nil else { return nil }
        let text = editor.attributed
        updated.to = PeopleField.merged(to, typed: toText)
        updated.cc = PeopleField.merged(cc, typed: ccText)
        updated.bcc = PeopleField.merged(bcc, typed: bccText)
        updated.subject = subject
        updated.text = text.string
        let rendered = RichTextHTML.render(text, signature: appliedSignature)
        updated.html = rendered.html
        updated.inlineImages = rendered.images
        updated.recoveryRichText = NoteRichText.rtf(text, type: .rtfd)
        updated.recoveryID = keeper.recoveryID
        if !includeQuote { updated.quote = nil }
        updated.draftHandle = keeper.handle
        return updated
    }

}

/// Приоритет выбранного: значок уровня и меню уровней.
struct PriorityMenu: View {
    @EnvironmentObject private var model: AppModel
    let item: TimelineItem

    var body: some View {
        let current = model.priority(of: item)
        Menu {
            PriorityPicker(id: item.id, current: current)
            if current != .none, model.priorities[item.id] == nil {
                Text("Важность указал отправитель")
            }
        } label: {
            HeaderIcon(symbol: current == .none ? "flag" : current.symbol, tint: current == .none ? nil : current.color)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text(current == .none ? String(localized: "Приоритет") : String(localized: "Приоритет: \(current.title.lowercased())")))
        .help(String(localized: "Приоритет: ⌘1 высокий, ⌘2 средний, ⌘3 низкий, ⌘0 снять"))
    }
}

/// Цвета для текста письма: насыщенные — читаются и на белом, и на тёмном;
/// выделения — светлые, как маркер.
enum TextPalette {
    struct Choice {
        let name: String
        let rgb: RGB
        var color: NSColor { NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1) }
    }

    struct TableSize: Hashable {
        let columns: Int
        let rows: Int
    }

    static let text: [Choice] = [
        Choice(name: String(localized: "Красный"), rgb: RGB(0.85, 0.16, 0.16)),
        Choice(name: String(localized: "Оранжевый"), rgb: RGB(0.93, 0.47, 0.05)),
        Choice(name: String(localized: "Зелёный"), rgb: RGB(0.13, 0.55, 0.2)),
        Choice(name: String(localized: "Синий"), rgb: RGB(0.1, 0.4, 0.85)),
        Choice(name: String(localized: "Фиолетовый"), rgb: RGB(0.5, 0.25, 0.8)),
        Choice(name: String(localized: "Серый"), rgb: RGB(0.45, 0.45, 0.48)),
    ]

    static let highlight: [Choice] = [
        Choice(name: String(localized: "Жёлтый"), rgb: RGB(1.0, 0.93, 0.35)),
        Choice(name: String(localized: "Зелёный"), rgb: RGB(0.7, 0.93, 0.6)),
        Choice(name: String(localized: "Голубой"), rgb: RGB(0.62, 0.85, 1.0)),
        Choice(name: String(localized: "Розовый"), rgb: RGB(1.0, 0.72, 0.82)),
        Choice(name: String(localized: "Оранжевый"), rgb: RGB(1.0, 0.8, 0.55)),
        Choice(name: String(localized: "Красный"), rgb: RGB(1.0, 0.68, 0.66)),
        Choice(name: String(localized: "Фиолетовый"), rgb: RGB(0.85, 0.76, 1.0)),
        Choice(name: String(localized: "Бирюзовый"), rgb: RGB(0.65, 0.94, 0.9)),
        Choice(name: String(localized: "Серый"), rgb: RGB(0.88, 0.88, 0.9)),
    ]

    /// Размеры шрифта; 13 — обычный (`RichTextHTML.bodySize`).
    static let fontSizes: [CGFloat] = [8, 9, 10, 11, 12, 13, 14, 16, 18, 20, 24, 28, 32, 36, 48, 72]

    static let tableSizes: [TableSize] = [
        TableSize(columns: 2, rows: 2), TableSize(columns: 3, rows: 2), TableSize(columns: 3, rows: 3),
        TableSize(columns: 4, rows: 3), TableSize(columns: 4, rows: 4), TableSize(columns: 5, rows: 4),
    ]
}

/// Письмо файлом `.eml`: нажатие — сохранить куда скажут, перетаскивание —
/// на полку Trunook или в Finder. Не `Button` — у кнопки перетаскивание
/// не начинается, поэтому вид кнопки нарисован, а нажатие — жестом.
struct LetterFileButton: View {
    let item: TimelineItem
    let letter: MailBody
    /// Исходный файл письма (открытого из `.eml`) — сохраняется как есть.
    var raw: Data?

    var body: some View {
        HeaderIcon(symbol: "square.and.arrow.down")
            .help(String(localized: "Сохранить письмо файлом · ⇧⌘S. Можно и перетащить — на полку Trunook или в Finder"))
            .onTapGesture { Self.save(item, letter, raw: raw) }
            .actsAsButton(String(localized: "Сохранить")) { Self.save(item, letter, raw: raw) }
            .onDrag {
                guard let url = Self.file(item, letter, raw: raw) else { return NSItemProvider() }
                return NSItemProvider(contentsOf: url) ?? NSItemProvider()
            }
    }

    /// «Сохранить как…»: имя — по теме письма, файл — с карантинной
    /// меткой, как вложение: внутри чужие файлы.
    static func save(_ item: TimelineItem, _ letter: MailBody, raw: Data? = nil) {
        guard let data = raw ?? MessageBuilder.export(item, body: letter) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = MessageBuilder.exportFileName(item.title)
        panel.allowedContentTypes = [UTType(filenameExtension: "eml") ?? .data]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let window = NSApp.keyWindow
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try AttachmentSaver.write(data, to: url)
                DebugLog.write("письмо сохранено файлом")
            } catch {
                NSAlert(error: error).runModal()
            }
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(panel.runModal())
        }
    }

    /// Файл во временной папке: своя подпапка на письмо, чтобы одинаковые
    /// темы не затирали друг друга.
    static func file(_ item: TimelineItem, _ body: MailBody, raw: Data? = nil) -> URL? {
        guard let data = raw ?? MessageBuilder.export(item, body: body) else { return nil }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Trudaybook-letters/\(abs(item.id.hashValue))", isDirectory: true)
        let url = folder.appendingPathComponent(MessageBuilder.exportFileName(item.title))
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // С карантинной меткой: внутри — вложения чужого человека.
            try AttachmentSaver.write(data, to: url)
            return url
        } catch {
            return nil
        }
    }
}

