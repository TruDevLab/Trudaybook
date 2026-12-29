import AppKit
import SwiftUI
import TrudaybookCore

enum MailListDensity: String, CaseIterable {
    case compact, normal, large

    var title: String {
        switch self {
        case .compact: String(localized: "Компактный")
        case .normal: String(localized: "Обычный")
        case .large: String(localized: "Крупный")
        }
    }

    var textSize: CGFloat { switch self { case .compact: 12; case .normal: 13; case .large: 15 } }
    var metaSize: CGFloat { textSize - 1 }
    var inset: CGFloat { switch self { case .compact: Space.xxs; case .normal: Space.xs; case .large: Space.sm } }
    func rowHeight(member: Bool, extra: CGFloat = 0) -> CGFloat {
        let font = NSFont.systemFont(ofSize: textSize + extra)
        let line = ceil(font.ascender - font.descender + font.leading)
        return line * (member ? 3 : 4) + inset * 2 + Space.xs
    }
}

/// Строка элемента — в «Не разобрано» и в раскрытой пачке писем.
struct ItemRow: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.interfaceTextSize) private var interfaceSize
    let item: TimelineItem
    /// Общая цепочка нужна и последней строке, чтобы замкнуть фон.
    var thread: MailThread?
    /// Вложенные строки не повторяют тему и счётчик.
    var isMember = false
    var expanded = false
    var fixedMailHeight = false
    var onSelect: (() -> Void)?
    @ViewState private var loadedPreview: (id: String, preview: ListMailPreview)?
    @ViewState private var wideRow = false
    @AppStorage("mailListDensity") private var density: MailListDensity = .normal

    private func preview(of letter: TimelineItem) -> String {
        if let text = letter.mail?.snippet, !text.isEmpty { return text }
        return loadedPreview?.id == letter.id ? loadedPreview?.preview.text ?? "" : ""
    }

    var body: some View {
        let status = model.status(of: item)
        let conversation = fixedMailHeight && model.showsMailConversations ? thread : nil
        let latest = conversation?.head ?? item
        let selected = model.isSelected(item.id) || (model.multiSelection.isEmpty && conversation?.items.contains { $0.id == model.selectedID } == true)
        // Родитель показывает непрочитанное во всём диалоге, конверт — состояние самого письма.
        let unread = item.kind == .mail && (!model.isRead(item) || (!isMember && thread.map(model.hasUnread) == true))
        let priority = model.priority(of: item)
        let fill = selected && item.kind == .mail ? Fill.mailSelection : unread ? Fill.accentFaint : .clear

        Group {
            if let conversation {
                conversationRow(conversation, unread: unread, status: status, priority: priority)
            } else {
                letterRow(unread: unread, status: status, priority: priority)
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, density.inset)
        .frame(height: fixedMailHeight && item.kind == .mail ? density.rowHeight(member: isMember, extra: interfaceSize.extra) : nil, alignment: .center)
        .background {
            if conversation == nil, expanded, let thread {
                let top = isMember ? 0 : Radius.md
                let bottom = thread.items.last?.id == item.id ? Radius.md : 0
                let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                                   bottomTrailingRadius: bottom, topTrailingRadius: top)
                shape.fill(Fill.hover)
                    .overlay(shape.fill(fill))
            } else if selected || unread {
                RoundedRectangle(cornerRadius: Radius.sm).fill(fill)
            }
        }
        .overlay(alignment: .leading) {
            if selected {
                Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, Space.xs)
                    .allowsHitTesting(false)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 430 } action: {
            if wideRow != $0 { wideRow = $0 }
        }
        .contentShape(Rectangle())
        .modifier(RowClick(inList: fixedMailHeight, open: {
            if model.selectedID != item.id { model.selectedID = item.id }
            if model.isDraft(item) {
                model.continueDraft(item)
            } else if item.kind == .mail {
                LetterWindow.show(item, model: model)
            } else {
                model.show(day: model.effectiveTime(of: item))
            }
            onSelect?()
        }, select: {
            let flags = NSEvent.modifierFlags
            model.click(item, extend: flags.contains(.shift), toggle: flags.contains(.command), thread: thread)
            onSelect?()
        }))
        .actsAsRow(String(localized: "Выбрать")) {
            model.click(item, extend: false, toggle: false, thread: thread)
            onSelect?()
        }
        .modifier(ListDragSource(item: item))
        // Строка живёт в таблице AppKit — ей нужно своё разрешение на
        // нажатие, которое заодно активирует окно (см. главное окно).
        .allowsWindowActivationEvents(true)
        .contextMenu { ItemContextMenu(item: item) }
        .task(id: latest.kind == .mail ? latest.id : nil) {
            guard latest.kind == .mail, loadedPreview?.id != latest.id else { return }
            if let preview = await model.listMailPreview(for: latest), !Task.isCancelled {
                loadedPreview = (latest.id, preview)
            }
        }
    }

    private func conversationRow(_ conversation: MailThread, unread: Bool, status: ItemStatus, priority: Priority) -> some View {
        let last = conversation.head
        let preview = preview(of: last)
        let name = model.correspondent(of: model.chatsByPerson ? item : last)
        let size = density.textSize + interfaceSize.extra
        return HStack(spacing: Space.lg) {
            Button { model.toggleRead(item) } label: {
                Avatar(name: name, size: ControlMetrics.primaryAction)
                    .overlay(alignment: .bottomTrailing) {
                        MailReadGlyph(isRead: model.isRead(item))
                            .font(.app(.tiny, weight: .medium))
                            .padding(Space.xxs)
                            .background(.background, in: Circle())
                    }
            }
            .buttonStyle(.plain)
            .labelHelp(model.isRead(item) ? String(localized: "Пометить непрочитанным") : String(localized: "Пометить прочитанным"))
            VStack(alignment: .leading, spacing: Space.hairline) {
                HStack(spacing: Space.xs) {
                    Text(name).font(.system(size: size, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: Space.xs)
                    Text(Format.relative(last.time, now: model.now))
                        .font(.system(size: density.metaSize + interfaceSize.extra))
                        .foregroundStyle(Palette.secondaryText).fixedSize()
                }
                HStack(spacing: Space.xs) {
                    Text((model.chatsByPerson ? last : item).conversationSubject)
                        .fontWeight(unread ? .semibold : .regular).lineLimit(1)
                    mentionMark(for: last)
                    Spacer(minLength: 0)
                    rowMarks(status: status, priority: priority, compact: true)
                }
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    if let info = last.mail, model.isMine(info.from) {
                        Image(systemName: "arrow.turn.up.right").font(.app(.small)).labelHelp(String(localized: "Вы"))
                    }
                    if last.mail?.hasAttachments == true {
                        Image(systemName: "paperclip").font(.app(.small)).labelHelp(String(localized: "Вложения"))
                    }
                    Text(preview.isEmpty && last.mail?.hasAttachments == true ? String(localized: "Вложения") : preview)
                        .lineLimit(2, reservesSpace: true)
                }
                .foregroundStyle(Palette.secondaryText)
            }
            .font(.system(size: size))
        }
    }

    private func letterRow(unread: Bool, status: ItemStatus, priority: Priority) -> some View {
        let preview = preview(of: item)
        return HStack(spacing: Space.md) {
            if let thread, !isMember {
                // Стрелка раскрытия диалога — отдельная кнопка: сама строка
                // открывает письмо.
                let open = expanded
                Button { model.toggleThread(thread.key) } label: {
                    Image(systemName: "chevron.right")
                        .font(.app(.tiny, weight: .bold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .animation(Motion.quick, value: open)
                        .foregroundStyle(Palette.secondaryText)
                        .frame(width: Space.section, height: ControlMetrics.groupItem)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .labelHelp(open ? String(localized: "Свернуть диалог") : String(localized: "Показать весь диалог"))
            } else if item.kind == .mail && (model.groupThreads || model.relatedTarget != nil) {
                Color.clear.frame(width: Space.section)
            }
            // Прочитанное — открытый конверт, новое — закрытый.
            if item.kind == .mail {
                Button { model.toggleRead(item) } label: {
                    MailReadGlyph(isRead: model.isRead(item))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .labelHelp(model.isRead(item) ? String(localized: "Пометить непрочитанным") : String(localized: "Пометить прочитанным"))
            } else {
                Image(systemName: item.symbol)
                    .foregroundStyle(item.kind == .reminder ? Palette.reminder : Color.accentColor)
                    .frame(width: 18)
            }
            VStack(alignment: .leading, spacing: Space.hairline) {
                if !isMember {
                    HStack(spacing: Space.xs) {
                        Text(item.title)
                            .font(.system(size: density.textSize + interfaceSize.extra, weight: unread ? .semibold : .regular))
                            .lineLimit(1)
                            .layoutPriority(1)
                        mentionMark(for: item)
                        if !wideRow {
                            Spacer(minLength: 0)
                            rowMarks(status: status, priority: priority, compact: true)
                        }
                    }
                }
                HStack(spacing: Space.xs) {
                    if isMember, let info = item.mail, model.isMine(info.from) {
                        Image(systemName: "arrow.turn.up.right").font(.app(.small)).foregroundStyle(Color.accentColor)
                        Text("Вы").font(.system(size: density.metaSize + interfaceSize.extra, weight: .semibold))
                    } else {
                        Text(item.mail?.from.display ?? model.subtitle(of: item))
                            .font(.system(size: density.metaSize + interfaceSize.extra, weight: .semibold))
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                    Text(Format.relative(item.time, now: model.now))
                        .font(.system(size: density.metaSize + interfaceSize.extra))
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                        .fixedSize()
                    if isMember { mentionMark(for: item) }
                    Spacer(minLength: Space.xs)
                    if !isMember && wideRow {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: Space.xs) { rowMarks(status: status, priority: priority, compact: false) }
                                .fixedSize()
                            HStack(spacing: Space.xs) { rowMarks(status: status, priority: priority, compact: true) }
                                .fixedSize()
                        }
                    }
                }
                if item.kind == .mail, fixedMailHeight || !preview.isEmpty {
                    Text(preview)
                        .font(.system(size: density.textSize + interfaceSize.extra))
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(2, reservesSpace: fixedMailHeight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func mentionMark(for item: TimelineItem) -> some View {
        if loadedPreview?.id == item.id, loadedPreview?.preview.mentionsMe == true {
            Image(systemName: "at")
                .font(.app(.label, weight: .semibold))
                .foregroundStyle(Palette.warningText)
                .labelHelp(String(localized: "В письме вас упомянули"))
        }
    }

    @ViewBuilder private func rowMarks(status: ItemStatus, priority: Priority, compact: Bool) -> some View {
        if let thread, thread.count > 1 {
            Tag(text: "\(thread.count)", tint: Palette.warning, style: model.hasUnread(thread) ? .badge : .neutral, size: .compact)
                .help("Писем в диалоге: \(thread.count)")
        }
        if let role = model.recipientRole(of: item) { RecipientTag(role: role, compact: compact) }
        if let label = model.label(of: item) {
            if compact {
                Image(systemName: label.symbol).font(.caption).foregroundStyle(label.tint)
                    .labelHelp(label.singular + " · " + LabelTag.help(model.labelSource(of: item)))
            } else { LabelTag(label: label, source: model.labelSource(of: item)) }
        }
        PriorityMark(priority: priority)
        switch status {
        case .done(let reason):
            if compact { Image(systemName: "checkmark.circle").font(.caption).foregroundStyle(Palette.successText).labelHelp(reason.title) }
            else { Text(reason.title).font(.caption).foregroundStyle(Palette.successText).fixedSize() }
        case .snoozed(let until):
            if compact { Image(systemName: "clock").font(.caption).foregroundStyle(Palette.warningText).labelHelp(Format.relative(until, now: model.now)) }
            else { Label(Format.relative(until, now: model.now), systemImage: "clock").font(.caption).foregroundStyle(Palette.warningText).lineLimit(1) }
        case .open, .upcoming:
            if model.isInvitation(item) {
                Image(systemName: "calendar.badge.clock").font(.caption).foregroundStyle(Color.accentColor).help("Приглашение на встречу")
            }
            if model.hasReplyDraft(item) || thread?.items.contains(where: model.hasReplyDraft) == true {
                Image(systemName: "square.and.pencil").font(.caption).foregroundStyle(Palette.warningText).help("Начат ответ — черновик")
            }
            if item.mail?.hasAttachments == true {
                Image(systemName: "paperclip").font(.caption).foregroundStyle(Palette.secondaryText)
            }
        }
    }

}

/// Системный счётчик щелчков позволяет выбрать письмо сразу. В пачке
/// таймлайна выбор закрывает окно, там по-прежнему ждём второй щелчок.
private struct RowClick: ViewModifier {
    let inList: Bool
    let open: () -> Void
    let select: () -> Void

    func body(content: Content) -> some View {
        if inList {
            content.onTapGesture {
                if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount == 2 {
                    open()
                } else {
                    select()
                }
            }
        } else {
            content.onTapGesture(count: 2, perform: open).onTapGesture(perform: select)
        }
    }
}

/// Где искать набранное: везде, у отправителя, у получателей или в копии.
struct SearchScopeBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: Space.xs) {
            chip(.all, String(localized: "Везде"), "magnifyingglass")
            chip(.from, String(localized: "От кого"), "person")
            chip(.to, String(localized: "Кому"), "person.2")
            chip(.cc, String(localized: "Копия"), "person.2.wave.2")
            Spacer(minLength: 0)
        }
    }

    private func chip(_ scope: MailSearchQuery.Scope, _ title: String, _ symbol: String) -> some View {
        let selected = model.searchScope == scope
        return Button {
            withAnimation(HoverMotion.animation) { model.searchScope = scope }
        } label: {
            Label(title, systemImage: symbol)
                .font(.caption)
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.xxs)
                .foregroundStyle(selected ? Color.accentColor : .primary)
                .background(Capsule().fill(selected ? Fill.accent : Fill.faint))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
    }
}

/// «Мне» или «Копия» в строке списка: я среди адресатов или только в копии.
/// Письмо только мне — «Мне» красным: его, кроме меня, никто не прочтёт.
struct RecipientTag: View {
    let role: AppModel.RecipientRole
    var compact = false

    var body: some View {
        let tint: Color = role == .cc ? .secondary : Palette.violet
        let symbol = role == .onlyMe ? "person.fill" : role == .cc ? "person.2" : "person"
        let title = role == .onlyMe ? String(localized: "Только мне") : role == .cc ? String(localized: "Копия") : String(localized: "Мне")
        if compact {
            Image(systemName: symbol).font(.caption).foregroundStyle(tint).labelHelp(help)
        } else {
            Tag(text: title, symbol: symbol, tint: tint, style: role == .cc ? .neutral : .tinted, size: .compact, emphasized: role == .onlyMe)
                .help(help)
        }
    }

    private var help: String {
        switch role {
        case .onlyMe: String(localized: "Письмо только вам — других получателей нет")
        case .to: String(localized: "Письмо адресовано вам")
        case .cc: String(localized: "Вы только в копии")
        }
    }
}

extension View {
    /// Строка системного списка без его отступов, разделителей и фона —
    /// выглядит, как прежняя стопка строк.
    func plainListRow(inset: CGFloat = 0.5) -> some View {
        listRowInsets(EdgeInsets(top: inset, leading: 0, bottom: inset, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

struct MailReadGlyph: View {
    let isRead: Bool

    var body: some View {
        Image(systemName: isRead ? "envelope.open" : "envelope.fill")
            .foregroundStyle(isRead ? Palette.secondaryText : Color.accentColor)
    }
}

/// Значок приоритета справа в строке: ⌃⌃ красный, = оранжевый, ⌄ синий.
struct PriorityMark: View {
    let priority: Priority

    var body: some View {
        if priority != .none {
            Image(systemName: priority.symbol)
                .font(.app(.text, weight: .bold))
                .foregroundStyle(priority.color)
                .frame(width: 16)
                .help("Приоритет: \(priority.title.lowercased())")
        }
    }
}

extension Priority {
    var color: Color {
        switch self {
        case .none: .secondary
        case .high: Palette.danger
        case .medium: Palette.warning
        case .low: Palette.info
        }
    }
}

/// Выбор приоритета — в меню правой кнопки и в правой панели.
struct PriorityPicker: View {
    @EnvironmentObject private var model: AppModel
    let id: String
    let current: Priority

    var body: some View {
        Section("Приоритет") {
            ForEach([Priority.high, .medium, .low, .none]) { priority in
                Toggle(isOn: Binding(get: { current == priority },
                                     set: { if $0 { model.setPriority(priority, for: id) } })) {
                    Label("\(priority.title)  ⌘\(priority.key)", systemImage: priority.symbol)
                }
            }
        }
    }
}

/// Нижний список: «Не разобрано», Входящие, Отправленные, Архив и прочие
/// папки ящика, с поиском.
///
/// Набор в поле поиска фильтрует список сразу — по теме и людям. Return
/// ищет и в тексте писем на сервере: это дольше, поэтому только по просьбе.
struct MailListPanel: View {
    @EnvironmentObject private var model: AppModel
    /// В поле поиска стоит курсор: оно раздвигается, чтобы был виден весь запрос.
    @FocusState private var searchFocused: Bool
    /// Вкладки папок. В разделе «Почта» папки — своей колонкой слева.
    var showsTabs = true

    /// Папки на вкладках — в порядке и выборе из настроек; остальные — в меню «Ещё».
    private var primary: [MailFolder] {
        model.orderedFolders.filter(model.isTab)
    }

    private var others: [MailFolder] {
        model.orderedFolders.filter { !model.isTab($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.xs) {
                if showsTabs {
                    tabs
                } else {
                    Text(listTitle)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if model.relatedTarget == nil { controls }
            }
            if model.showsMailConversations {
                ViewThatFits(in: .horizontal) {
                    groupingPicker.labelStyle(.titleAndIcon)
                    groupingPicker.labelStyle(.titleOnly)
                }
            }
            listBody
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Panel())
    }

    private var groupingPicker: some View {
        CapsulePicker("Группировка переписок", selection: $model.groupMailByPerson, values: [false, true]) { byPerson in
            if byPerson {
                Label("По собеседникам", systemImage: "person")
                    .help("Собрать письма одного собеседника в один чат независимо от темы")
            } else {
                Label("По темам", systemImage: "bubble.left.and.bubble.right")
                    .help("Показывать каждую цепочку писем отдельно")
            }
        }
        .fixedSize()
    }

    /// Название открытой папки — над списком без вкладок.
    private var listTitle: String {
        guard let id = model.listFolderID else { return String(localized: "Входящие") }
        return model.folders.first { $0.id == id }?.name ?? id
    }

    @ViewBuilder private var tabs: some View {
        // Вкладки прокручиваются: их столько, сколько выбрано в
        // настройках, и раздвигать панель они не должны.
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.xs) {
                // Входящие — всегда первой вкладкой: это список по умолчанию.
                if !primary.contains(where: { $0.id == model.inboxFolderID }) {
                    let inbox = model.mainMailFolder(.inbox)
                    tab(String(localized: "Входящие"), folder: inbox)
                }
                ForEach(primary) { folder in
                    tab(folder.name, folder: folder)
                }
            }
            .padding(Space.xxs)
            .background(Capsule().fill(Fill.subtle))
        }
        // Отступ под капсулой раздела — только спискам сверху вниз.
        .contentMargins(.vertical, 0, for: .scrollContent)
        .layoutPriority(1)
        if !others.isEmpty {
            Menu {
                // Когда ящиков несколько — папки каждого под его адресом.
                ForEach(otherGroups, id: \.name) { group in
                    if let name = group.name {
                        Section(name) {
                            ForEach(group.folders, content: otherFolderButton)
                        }
                    } else {
                        ForEach(group.folders, content: otherFolderButton)
                    }
                }
            } label: {
                Text(currentOtherName ?? String(localized: "Ещё"))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .menuStyle(.borderlessButton)
            .frame(maxWidth: 170)
            .fixedSize(horizontal: currentOtherName == nil, vertical: false)
            .padding(.horizontal, Space.sm)
            .background(Capsule().fill(currentOtherName == nil ? .clear : Fill.accentSoft))
        }
    }

    private func otherFolderButton(_ folder: MailFolder) -> some View {
        let count = model.mailFolderCountMode.count(folder) ?? 0
        let title = count > 0 ? "\(folder.path) (\(count.formatted()))" : folder.path
        return Button(title) { model.show(list: .folder(folder.id)) }
    }

    /// Загрузка, порядок и поиск — справа над списком.
    @ViewBuilder private var controls: some View {
        if model.isLoadingList { ProgressView().controlSize(.small) }
        // Стрелки сортировки, а не воронка: воронка — это фильтр
        // (она же у «скрыть разобранные»), а здесь меняется порядок.
        // Включено — рядом флажок: «по приоритету».
        Button { model.sortByPriority.toggle() } label: {
            HStack(spacing: Space.xxs) {
                Image(systemName: "arrow.up.arrow.down")
                if model.sortByPriority {
                    Image(systemName: "flag.fill").font(.app(.tiny))
                }
            }
            .foregroundStyle(model.sortByPriority ? Color.accentColor : .secondary)
            .padding(.horizontal, model.sortByPriority ? 6 : 4)
            .padding(.vertical, Space.xs)
            .background(Capsule().fill(model.sortByPriority ? Fill.accentSoft : .clear))
        }
        .buttonStyle(.borderless)
        .help(model.sortByPriority
              ? "Сейчас сначала важное. Нажмите — по времени"
              : "Сортировать по приоритету: сначала высокий, потом средний и низкий")
        ListSearchField(text: $model.searchText, focus: $searchFocused, submit: model.searchOnServer)
            .onAppear { if model.consumeSearchFocusRequest() { searchFocused = true } }
            .onChange(of: model.searchFocusRequest) { if model.consumeSearchFocusRequest() { searchFocused = true } }
        // Нажали в поле — оно занимает всё место, что есть: вкладки
        // уступают (они прокручиваются), и запрос виден целиком.
        .frame(minWidth: searchFocused ? 260 : 80, maxWidth: searchFocused ? .infinity : 210)
        .layoutPriority(searchFocused ? 2 : 0)
        .animation(HoverMotion.animation, value: searchFocused)
        .help("Набор ищет по теме, отправителю, получателям и копии; «от:иван», «кому:анна», «копия:анна» — по одному полю. Return — ещё и в тексте писем на сервере")
    }

    @ViewBuilder private var listBody: some View {
        let items = model.listItems
        if model.relatedTarget != nil { RelatedFilterBar() } else {
        // Где искать — кнопками, а не «от:» руками. Видны, пока ищут.
        if searchFocused || !model.searchText.isEmpty || model.searchScope != .all {
            SearchScopeBar()
        }

        if model.listMode == .inbox, model.searchResults == nil, !model.folderListBase.isEmpty {
            LabelFilterBar()
        }

        if model.searchResults != nil {
            HStack {
                Text("В тексте писем найдено: \(items.count)")
                Spacer()
                Button("Сбросить") { model.searchText = "" }.buttonStyle(.link)
            }
            .font(.caption)
            .foregroundStyle(Palette.secondaryText)
            .padding(.horizontal, Space.sm)
        } else if !model.searchText.isEmpty {
            HStack(spacing: Space.sm) {
                Text("Найдено: \(items.count)")
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize()
                Spacer(minLength: 0)
                if model.searchScope == .all {
                    Button("В тексте на сервере  ⏎") { model.searchOnServer() }
                        .buttonStyle(.link)
                        .help("Искать «\(model.searchText)» в тексте писем на сервере  ⏎")
                }
            }
            .font(.caption)
            .padding(.horizontal, Space.sm)
        }

        }
        if items.isEmpty {
            EmptyState(symbol: emptySymbol, text: emptyText,
                       loading: model.isLoadingList || (model.listMode == .inbox && model.isAwaitingFirstMail && model.searchText.isEmpty))
                .contentShape(Rectangle())
                .onTapGesture { model.showDayOverview() }
        } else {
            MailRows(disclosure: model.threadDisclosure, items: items)
        }
    }

    /// Прочие папки по ящикам, в порядке подключения.
    private var otherGroups: [(name: String?, folders: [MailFolder])] {
        var groups: [(name: String?, folders: [MailFolder])] = []
        for folder in others {
            if let last = groups.indices.last, groups[last].name == folder.accountName {
                groups[last].folders.append(folder)
            } else {
                groups.append((folder.accountName, [folder]))
            }
        }
        return groups
    }

    /// Выбранная папка из «Ещё»: её имя и, если ящиков несколько, чья она.
    private var currentOtherName: String? {
        guard let id = model.listFolderID, let folder = others.first(where: { $0.id == id }) else { return nil }
        guard let box = folder.accountName else { return folder.name }
        return "\(folder.name) · \(box.split(separator: "@").first.map(String.init) ?? box)"
    }

    private var emptySymbol: String {
        if !model.searchText.isEmpty { return "magnifyingglass" }
        return "tray"
    }

    private var emptyText: String {
        if model.isLoadingList { return model.searchText.isEmpty ? String(localized: "Загружаю…") : String(localized: "Ищу…") }
        if !model.searchText.isEmpty { return String(localized: "Ничего не нашлось") }
        if model.listMode == .inbox, model.isAwaitingFirstMail { return String(localized: "Загружаю почту…") }
        return String(localized: "Папка пуста")
    }

    /// `folder` — `nil`, пока сервер не отдал папки: тогда вкладка — Входящие.
    private func tab(_ title: String, folder: MailFolder?) -> some View {
        let folderID = folder?.id
        let selected = folderID.map(model.isListing(folderID:)) ?? (model.listMode == .inbox)
        return Button {
            model.show(list: folderID.map { .folder($0) } ?? .inbox)
        } label: {
            HStack(spacing: Space.xs) {
                Text(title)
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                    .fixedSize()
                if let folder, let count = model.mailFolderCountMode.count(folder), count > 0 {
                    Tag(text: count.formatted(), tint: Palette.warning, style: .badge)
                        .accessibilityLabel(Text(model.mailFolderCountMode.label(count)))
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xs)
            .background(Capsule().fill(selected ? Fill.accentSoft : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .contextMenu { FolderReadMenu(folder: folder) }
    }
}

/// При вставке писем у соседей меняется индекс, но не содержимое.
/// Выбор и прочитанность по-прежнему приходят в ItemRow через модель.
private struct MailCell: View, Equatable {
    let entry: AppModel.ListRow

    var body: some View {
        ItemRow(item: entry.item, thread: entry.thread, isMember: entry.isMember,
                expanded: entry.expanded, fixedMailHeight: true)
    }
}

/// Раскрытие ветки меняет таблицу, не затрагивая шапку, инспектор и другие окна.
private struct MailRows: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var disclosure: AppModel.ThreadDisclosure
    let items: [TimelineItem]

    var body: some View {
        ScrollViewReader { proxy in
            // Системный список, а не стопка строк: только в нём
            // работают свайпы двумя пальцами по трекпаду.
            List {
                if let sections = model.listSections {
                    ForEach(sections, id: \.section) { group in
                        let collapsed = model.collapsedSections.contains(group.section.key)
                        SectionHeader(title: title(of: group.section),
                                      count: model.showsMailConversations ? group.threads.count : group.threads.reduce(0) { $0 + $1.count },
                                      collapsed: collapsed) { model.toggleSection(group.section) }
                            .plainListRow()
                        if !collapsed {
                            ForEach(model.rows(of: group.threads)) { entry in
                                row(entry)
                            }
                        }
                    }
                } else {
                    ForEach(model.rows(of: model.listThreads)) { entry in
                        row(entry)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            // Щелчок мимо строк — снять выбор, справа снова сводка дня:
            // иначе, открыв письмо, к ней было не вернуться. `onTapGesture`
            // у `List` не срабатывал: пустое место — это таблица AppKit под
            // списком, щелчок она забирает себе.
            .background(EmptyListClick { model.showDayOverview() })
            .environment(\.defaultMinListRowHeight, 1)
            .contentMargins(.horizontal, 0, for: .scrollContent)
            // Стрелками ушли к письму за краем — список следует за выбором.
            .onChange(of: model.selectedID) { _, id in
                guard let id, model.shouldScrollToSelection(id), items.contains(where: { $0.id == id }) else { return }
                withAnimation(Motion.quick) { proxy.scrollTo(id) }
            }
            .onChange(of: model.mailGrouping) { _, _ in
                guard let id = model.revealMailRowAfterViewChange() else { return }
                // Свёрнутая ветка попадёт в List на следующем проходе.
                DispatchQueue.main.async { proxy.scrollTo(id) }
            }
        }
    }

    // Модификаторы самой таблицы должны быть снаружи equatable(),
    // иначе AppKit теряет отступы, скрытые разделители и действия свайпа.
    private func row(_ entry: AppModel.ListRow) -> some View {
        let item = entry.item
        return MailCell(entry: entry)
            .equatable()
            .plainListRow(inset: entry.thread != nil && !model.showsMailConversations ? 0 : 0.5)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) { swipeButton(model.swipeLeft, item) }
            .swipeActions(edge: .leading, allowsFullSwipe: true) { swipeButton(model.swipeRight, item) }
    }

    @ViewBuilder
    private func swipeButton(_ action: SwipeAction, _ item: TimelineItem) -> some View {
        if model.canSwipe(action, on: item) {
            Button { model.performSwipe(action, on: item) } label: {
                Label(model.swipeTitle(action, on: item), systemImage: action.symbol)
            }
            .tint(action.tint)
        }
    }

    private func title(of section: DateSection) -> String {
        switch section {
        case .today: String(localized: "Сегодня")
        case .yesterday: String(localized: "Вчера")
        case .day(let date): Format.dayTitle(date)
        case .olderThanWeek: String(localized: "Старше 7 дней")
        case .olderThanMonth: String(localized: "Старше 30 дней")
        }
    }
}

/// Календарь месяца: выбор дня переключает таймлайн, точка — есть встречи.
struct MonthCalendarView: View {
    @EnvironmentObject private var model: AppModel

    private var days: [Date?] { MonthGrid.days(of: model.monthAnchor, calendar: model.calendar) }

    /// Год целиком — окошком от названия месяца.
    @ViewState private var showYear = false

    var body: some View {
        VStack(spacing: Space.sm) {
            HStack {
                Button { model.shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
                    .labelHelp(String(localized: "Предыдущий месяц"))
                Spacer()
                Button { showYear.toggle() } label: {
                    HStack(spacing: Space.xs) {
                        Text(Format.month(model.monthAnchor)).font(.headline)
                        // Стрелка вниз — «раскрывается»: сетка 3×3 читалась
                        // как отдельная непонятная кнопка.
                        Image(systemName: "chevron.down")
                            .font(.app(.small, weight: .semibold))
                            .foregroundStyle(Palette.secondaryText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Показать весь год")
                .accessibilityHint(Text("Показать весь год"))
                .popover(isPresented: $showYear, arrowEdge: .bottom) {
                    YearCalendarView { showYear = false }
                }

                Spacer()
                // Включено — подложкой, а не одним цветом значка: синий «#»
                // на «Сиянии» пропадал.
                Button { model.showWeekNumbers.toggle() } label: {
                    Image(systemName: "number")
                        .foregroundStyle(model.showWeekNumbers ? Color.primary : .secondary)
                        .frame(width: 24, height: 22)
                        .background(Capsule().fill(model.showWeekNumbers ? Fill.accentSoft : .clear))
                }
                .labelHelp(model.showWeekNumbers ? String(localized: "Скрыть номера недель") : String(localized: "Показать номера недель"))
                Button { model.shiftMonth(1) } label: { Image(systemName: "chevron.right") }
                    .labelHelp(String(localized: "Следующий месяц"))
            }
            .buttonStyle(.borderless)

            let weeks = model.showWeekNumbers
            let columns = (weeks ? [GridItem(.fixed(26), spacing: Space.xxs)] : [])
                + Array(repeating: GridItem(.flexible(), spacing: Space.xxs), count: 7)
            LazyVGrid(columns: columns, spacing: Space.xxs) {
                if weeks {
                    Text("Нед").font(.caption2).foregroundStyle(.tertiary)
                }
                ForEach([String(localized: "Пн"), String(localized: "Вт"), String(localized: "Ср"), String(localized: "Чт"), String(localized: "Пт"), String(localized: "Сб"), String(localized: "Вс")], id: \.self) { name in
                    Text(name).font(.caption2).foregroundStyle(Palette.secondaryText)
                }
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    if weeks, index % 7 == 0 {
                        WeekNumberCell(week: Array(days[index..<min(index + 7, days.count)]).compactMap { $0 })
                    }
                    if let day {
                        DayCell(day: day)
                    } else {
                        Color.clear.frame(height: 26)
                    }
                }
            }
        }
        .padding(Space.lg)
        .background(Panel())
    }
}

private struct DayCell: View {
    @EnvironmentObject private var model: AppModel
    let day: Date

    var body: some View {
        let calendar = model.calendar
        let selected = calendar.isDate(day, inSameDayAs: model.day)
        let today = calendar.isDate(day, inSameDayAs: model.now)
        let weekend = calendar.isDateInWeekend(day)

        Button {
            model.show(day: day)
        } label: {
            VStack(spacing: Space.hairline) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.app(.text, weight: today ? .bold : .regular).monospacedDigit())
                    .foregroundStyle(selected ? Color.white : (weekend ? Color.secondary : Color.primary))
                HStack(spacing: Space.xxs) {
                    Circle()
                        .fill(model.busyDays.contains(day) ? (selected ? Color.white : Color.accentColor) : .clear)
                        .frame(width: 4, height: 4)
                    // Есть заметка на день — вторая точка, янтарная.
                    if model.hasNote(day) {
                        Circle()
                            .fill(selected ? Color.white : Palette.amber)
                            .frame(width: 4, height: 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 26)
            .background(
                RoundedRectangle(cornerRadius: Radius.sm)
                    .fill(selected ? Color.accentColor : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.sm)
                    .strokeBorder(today && !selected ? Color.accentColor : .clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// «Перенести»: быстрые варианты и своё время.
struct RescheduleSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let item: TimelineItem
    @ViewState private var custom = Date()

    private var options: [RescheduleOption] {
        RescheduleOptions.options(for: item, now: model.now)
    }

    private var heading: String {
        switch item.kind {
        case .mail: return String(localized: "Отложить письмо")
        case .event: return String(localized: "Перенести встречу")
        case .reminder: return String(localized: "Перенести напоминание")
        }
    }

    private var explanation: String {
        switch item.kind {
        case .mail:
            return String(localized: "Письмо уйдёт с глаз и вернётся на таймлайн в выбранное время.")
        case .event:
            let recurring = item.event?.isRecurring == true ? String(localized: " Переносится только это вхождение повторяющейся встречи.") : ""
            return String(localized: "Сейчас: \(Format.range(item.time, item.end)). Длительность сохранится.\(recurring)")
        case .reminder:
            return String(localized: "Срок напоминания изменится в «Напоминаниях».")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(heading).font(.title3.weight(.semibold))
                Text("«\(item.title)»").lineLimit(2)
                Text(explanation).font(.callout).foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: Space.xs) {
                ForEach(options) { option in
                    Button {
                        model.reschedule(item, to: option.date)
                        dismiss()
                    } label: {
                        HStack(spacing: Space.md) {
                            Text(option.title).font(.body.weight(.medium))
                            Spacer(minLength: Space.sm)
                            Text(Format.relative(option.date, now: model.now))
                                .font(.callout).foregroundStyle(Palette.secondaryText)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Space.md)
                        .background(RoundedRectangle(cornerRadius: Radius.md).fill(Fill.subtle))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardFocusRing()
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: Space.sm) {
                Text("Своё время").font(.callout.weight(.medium))
                GlassDatePicker("Своё время", selection: $custom,
                                in: item.kind == .event ? nil : model.now...,
                                displayedComponents: [.date, .hourAndMinute], stepper: false)
                    .labelsHidden()
            }
            HStack {
                Spacer()
                Button("Отмена", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Перенести") {
                    model.reschedule(item, to: custom)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(item.kind != .event && custom <= model.now)
            }
        }
        .padding(Space.section)
        .frame(width: 460)
        .onAppear {
            custom = options.first?.date ?? item.time.addingTimeInterval(3600)
        }
    }
}

/// Номер недели по ISO 8601 — как в российских календарях: неделя
/// с понедельника, первая — та, где первый четверг года. Щелчок — к понедельнику.
struct WeekNumberCell: View {
    @EnvironmentObject private var model: AppModel
    let week: [Date]

    static let iso = Calendar(identifier: .iso8601)

    var body: some View {
        if let first = week.first {
            let number = Self.iso.component(.weekOfYear, from: first)
            let current = week.contains { model.calendar.isDate($0, inSameDayAs: model.day) }
            Button { model.show(day: first) } label: {
                // Текущая неделя — подложкой: один синий цвет цифры на
                // тёмном фоне не читался.
                Text("\(number)")
                    .font(.caption2.monospacedDigit().weight(current ? .semibold : .regular))
                    .foregroundStyle(current ? Color.primary : .secondary)
                    .padding(.horizontal, Space.xs)
                    .background(Capsule().fill(current ? Fill.accentSoft : .clear))
                    .frame(maxWidth: .infinity, minHeight: 26)
            }
            .buttonStyle(.plain)
            .help("Неделя \(number)")
        } else {
            Color.clear.frame(height: 26)
        }
    }
}

/// Заметка на выбранный день — под календарём месяца. Хранится в файле
/// Markdown выбранной папки, в журнал не пишется.
/// Оформление — то же, что в окне заметки; кнопки оформления и повестка —
/// там, здесь для них мало места.
struct DayNotePanel: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var session = NoteSession()

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Image(systemName: "note.text")
                Text("Заметка · \(Format.dayTitle(model.day))")
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button { NoteWindow.show(model: model) } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .labelHelp(String(localized: "Открыть заметку в окне: оформление, списки, повестка дня"))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Palette.secondaryText)
            VisualNoteEditor(controller: session.visualEditor, compact: true,
                             placeholder: String(localized: "Что важно в этот день…"))
            .padding(Space.xs)
            .frame(maxHeight: .infinity)
            .glassFieldSurface(multiline: true)
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Panel())
        .onAppear(perform: open)
        .onChange(of: model.day) { _, _ in open() }
        .onChange(of: model.noteRevision) { _, _ in session.reload() }
    }

    private func open() {
        session.open(model.noteKey(.day, for: model.day), model: model)
    }
}

/// Заголовок раздела «Не разобрано»: стрелка, название, число писем.
/// Щелчок сворачивает и разворачивает раздел.
private struct SectionHeader: View {
    let title: String
    let count: Int
    let collapsed: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: Space.sm) {
                Image(systemName: "chevron.right")
                    .font(.app(.tiny, weight: .bold))
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                Text(title)
                    .font(.caption.weight(.semibold))
                Tag(text: "\(count)", style: .neutral, size: .compact)
                Spacer()
            }
            .foregroundStyle(Palette.secondaryText)
            .padding(.horizontal, Space.md)
            .padding(.top, Space.md)
            .padding(.bottom, Space.xxs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(collapsed ? String(localized: "Развернуть") : String(localized: "Свернуть"))
    }
}

/// Щелчок по пустому месту системного списка — мимо строк и заголовков.
/// Свой монитор нажатий: таблица AppKit под `List` забирает щелчок, и жесты
/// SwiftUI до него не доходят. Событие не съедается — таблица получает его
/// как обычно.
private struct EmptyListClick: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        view.action = action
        return view
    }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.action = action
    }

    final class MonitorView: NSView {
        var action: (() -> Void)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                self?.handle(event)
                return event
            }
        }

        private weak var table: NSTableView?

        private func handle(_ event: NSEvent) {
            guard event.window === window, event.modifierFlags.intersection([.shift, .command]).isEmpty,
                  bounds.contains(convert(event.locationInWindow, from: nil)),
                  let table = table ?? findTable(at: event.locationInWindow) else { return }
            let row = table.row(at: table.convert(event.locationInWindow, from: nil))
            guard row < 0 else { return }
            DispatchQueue.main.async { [action] in action?() }
        }

        /// Таблица списка — обходом видов окна, а не `hitTest`: `hitTest`
        /// у окна SwiftUI до того, как нажатие дошло до строки, сбивал жест
        /// строки, и письмо или встреча начинали тащиться только со второго
        /// нажатия.
        private func findTable(at point: NSPoint) -> NSTableView? {
            var queue = window?.contentView.map { [$0] } ?? []
            while !queue.isEmpty {
                let view = queue.removeFirst()
                if let found = view as? NSTableView, let scroll = found.enclosingScrollView,
                   scroll.convert(scroll.bounds, to: nil).contains(point) {
                    table = found
                    return found
                }
                queue += view.subviews
            }
            return nil
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
