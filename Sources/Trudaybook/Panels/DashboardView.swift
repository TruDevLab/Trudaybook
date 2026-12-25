import SwiftUI
import TrudaybookCore

enum DashboardDefaults {
    static func load() -> [DashboardFilter] {
        if let data = UserDefaults.standard.data(forKey: "dashboardFilters"),
           let filters = try? JSONDecoder().decode([DashboardFilter].self, from: data) { return filters }
        return standard(includePhone: UserDefaults.standard.bool(forKey: "phoneEnabled"))
    }

    static func standard(includePhone: Bool = true) -> [DashboardFilter] {
        var conditions: [DashboardFilter.Condition] = [.unread, .direct, .important, .answer, .snoozed]
        if includePhone { conditions.append(.missedCalls) }
        return conditions.map { DashboardFilter(name: "", condition: $0) }
    }
}

extension DashboardFilter.Condition {
    var title: String {
        switch self {
        case .all: String(localized: "Все письма")
        case .unread: String(localized: "Непрочитанные")
        case .read: String(localized: "Прочитанные")
        case .direct: String(localized: "Я в получателях")
        case .onlyMe: String(localized: "Только мне")
        case .important: String(localized: "Высокий приоритет")
        case .answer: String(localized: "Без ответа")
        case .answered: String(localized: "Отвеченные")
        case .snoozed: String(localized: "Отложенные")
        case .attachments: String(localized: "С вложениями")
        case .copy: String(localized: "Я в копии")
        case .missedCalls: String(localized: "Пропущенные звонки")
        }
    }

    /// Короткая подсказка видна на карточке, полная — в конструкторе.
    var shortDescription: String {
        switch self {
        case .all: String(localized: "Все статусы")
        case .unread: String(localized: "Ещё не прочитаны")
        case .read: String(localized: "Помечены прочитанными")
        case .direct: String(localized: "Мой адрес в «Кому»")
        case .onlyMe: String(localized: "Я один в «Кому»")
        case .important: String(localized: "Приоритет: высокий")
        case .answer: String(localized: "Мне · нет ответа")
        case .answered: String(localized: "Есть мой ответ")
        case .snoozed: String(localized: "До срока отложения")
        case .attachments: String(localized: "Есть вложения")
        case .copy: String(localized: "Мой адрес в «Копия»")
        case .missedCalls: String(localized: "Входящие без ответа")
        }
    }

    var explanation: String {
        switch self {
        case .all: String(localized: "Письма выбранной папки за период.")
        case .unread: String(localized: "Письма без отметки о прочтении.")
        case .read: String(localized: "Письма с отметкой о прочтении.")
        case .direct: String(localized: "Мой адрес в поле «Кому». В том числе прочитанные и письма с другими получателями.")
        case .onlyMe: String(localized: "Мой адрес — единственный в поле «Кому», поле «Копия» пустое.")
        case .important: String(localized: "Высокий приоритет из заголовка письма или заданный вручную.")
        case .answer: String(localized: "Мой адрес в поле «Кому», отметки о моём ответе ещё нет.")
        case .answered: String(localized: "Есть отметка об ответе на сервере или в приложении.")
        case .snoozed: String(localized: "Письма, которые я отложил до будущего времени.")
        case .attachments: String(localized: "Письма с прикреплёнными файлами.")
        case .copy: String(localized: "Мой адрес в поле «Копия».")
        case .missedCalls: String(localized: "Входящие SIP-звонки со статусом «Пропущенный» за выбранный период.")
        }
    }

    var symbol: String {
        switch self {
        case .all: "tray"
        case .unread: "envelope.badge"
        case .read: "envelope.open"
        case .direct: "person.2"
        case .onlyMe: "person.crop.circle"
        case .important: "flag.fill"
        case .answer: "arrowshape.turn.up.left"
        case .answered: "checkmark.bubble"
        case .snoozed: "clock"
        case .attachments: "paperclip"
        case .copy: "person.2"
        case .missedCalls: "phone.arrow.down.left"
        }
    }

    var tint: Color {
        switch self {
        case .important, .missedCalls: Palette.danger
        case .answer: Palette.warning
        case .snoozed, .answered: Palette.success
        case .direct, .onlyMe, .copy: Palette.violet
        default: .accentColor
        }
    }
}

extension DashboardFilter {
    var title: String {
        if !name.isEmpty { return name }
        if conditions == [.all], let senders, !senders.isEmpty { return PeopleField.summary(senders, shown: 1) }
        return primaryCondition.title
    }

    var periodTitle: String {
        conditions == [.snoozed] ? String(localized: "До срока отложения") : String(localized: "За \(days) дн.")
    }

    var ruleTitle: String {
        let joiner = matchAny == true ? String(localized: " или ") : String(localized: " и ")
        let rules = conditions.map(\.shortDescription).joined(separator: joiner)
        if let senders, !senders.isEmpty {
            let people = PeopleField.summary(senders, shown: 1)
            return conditions == [.all] ? String(localized: "Отправители: \(people)") : rules + " · " + people
        }
        return rules
    }

    var detailTitle: String {
        var parts = conditions.map(\.explanation)
        if conditions.count > 1 {
            parts.insert(matchAny == true ? String(localized: "Любое условие.") : String(localized: "Все условия."), at: 0)
        }
        if let labelID, let label = MailLabel(rawValue: labelID) {
            parts.append(String(localized: "Метка: \(label.title)"))
        }
        if let priorityID, let priority = Priority(rawValue: priorityID) {
            parts.append(String(localized: "Приоритет: \(priority.title)"))
        }
        if let senders, !senders.isEmpty { parts.append(String(localized: "Отправители: \(senders.map(\.display).joined(separator: ", "))")) }
        if !query.isEmpty { parts.append(String(localized: "Поиск: \(query)")) }
        return parts.joined(separator: " ")
    }
}

/// Сохранённые выборки — рабочий список внутри «Почты».
struct SavedFiltersView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var phone: PhoneService
    @ViewState private var editing: DashboardFilter?
    @ViewState private var listAnchor: String?
    @ViewState private var anchorOrder: [String] = []
    @ViewState private var filterEditorWidth: CGFloat = 850
    @FocusState private var focusSearch: Bool

    var body: some View {
        SectionPage(.mail) {
            Button { model.hideSavedFilters() } label: { Label("К папкам", systemImage: "sidebar.left") }
                .disabled(model.draft != nil)
            MailStatus().glassCapsule()
        } content: {
            GeometryReader { area in
                let narrow = area.size.width < 980
                HStack(spacing: MainView.gap) {
                    if !narrow || (!model.dashboardListOpen && !model.inspectorHasContent) {
                        filters.frame(width: narrow ? area.size.width : 245)
                    }
                    if model.dashboardListOpen && (!narrow || !model.inspectorHasContent) {
                        letters.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if model.inspectorHasContent {
                        VStack(spacing: Space.xs) {
                            if model.draft == nil {
                                Button { model.showDayOverview() } label: { Label("К списку писем", systemImage: "chevron.left") }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            InspectorView()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .tourSpot(.inspector)
                    } else if !narrow && !model.dashboardListOpen {
                        EmptyState(symbol: "line.3.horizontal.decrease", text: String(localized: "Выберите фильтр"))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { min(850, max(560, $0.size.width - Space.page)) } action: { filterEditorWidth = $0 }
        .onDisappear { model.deactivateDashboard() }
        .task {
            await model.loadDashboardFolders()
            if model.options.demo, model.options.dashboardPreview != nil, !model.dashboardListOpen,
               let id = model.dashboardSelectedFilter ?? model.dashboardFilters.first?.id {
                model.openDashboardFilter(id)
            }
            if model.options.demo {
                switch model.options.dashboardPreview {
                case "editor": editing = model.dashboardFilters.first { $0.condition == .direct }
                case "senders": editing = DashboardFilter(name: "", condition: .all)
                case "calls":
                    if let id = model.dashboardFilters.first(where: { $0.isPhone })?.id { model.openDashboardFilter(id) }
                default: break
                }
            }
        }
        .onChange(of: model.selectedID) { _, id in
            if let id { listAnchor = id; anchorOrder = model.dashboardReaderIDs }
        }
        .onChange(of: model.dashboardSelectedFilter) { listAnchor = nil; anchorOrder = [] }
        .onChange(of: model.dashboardAllUnread) { listAnchor = nil; anchorOrder = [] }
        .sheet(item: $editing) { filter in
            DashboardFilterEditor(filter: filter, phone: phone, width: filterEditorWidth)
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                Text("Сохранённые фильтры").font(.headline)
                Spacer(minLength: Space.xs)
                BarIconButton(symbol: "plus", help: String(localized: "Добавить фильтр")) {
                    editing = DashboardFilter(name: "", condition: .all)
                }
                .disabled(model.draft != nil)
            }
            ScrollView {
                VStack(spacing: Space.xs) {
                    ForEach(model.dashboardFilters) { filter in filterRow(filter) }
                }
            }
        }
        .padding(Space.lg)
        .background(Panel())
    }

    private func filterRow(_ filter: DashboardFilter) -> some View {
        let selected = model.dashboardListOpen && !model.dashboardAllUnread && model.relatedTarget == nil && model.dashboardFilter?.id == filter.id
        let state = dataState(for: filter)
        let count = filter.isPhone ? calls(for: filter).count : model.dashboardItems(for: filter).count
        return Button { model.openDashboardFilter(filter.id) } label: {
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.sm) {
                    Image(systemName: (filter.cardAppearance ?? filter.primaryCondition).symbol).foregroundStyle(Palette.secondaryText)
                    Text(filter.title).font(.callout.weight(.medium)).lineLimit(2)
                    Spacer(minLength: Space.xxs)
                    if state.failed { Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.warningText) }
                    Text((state.loading || state.failed) && !state.hasData ? "—" : String(count)).monospacedDigit().foregroundStyle(Palette.secondaryText)
                }
                Text(cardScope(filter) + " · " + filter.periodTitle).font(.caption).foregroundStyle(Palette.secondaryText).lineLimit(1)
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.sm).fill(selected ? Fill.accentFaint : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardFocusRing()
        .disabled(model.draft != nil)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("Изменить фильтр") { editing = filter }
            Button("Переместить вверх") { move(filter, by: -1) }
            Button("Переместить вниз") { move(filter, by: 1) }
            Button("Удалить фильтр", role: .destructive) {
                if selected { model.closeDashboardList() }
                model.dashboardFilters.removeAll { $0.id == filter.id }
                Task { await model.loadDashboardFolders() }
            }
        }
    }

    private struct FilterDataState {
        var loading = false
        var failed = false
        var hasData = true
        var updated: Date?
    }

    private func dataState(for filter: DashboardFilter?) -> FilterDataState {
        guard filter?.isPhone != true else { return FilterDataState() }
        if let folder = filter?.folderID {
            let hasData = model.dashboardFolderItems[folder] != nil
            let failed = model.dashboardFolderErrors.contains(folder) || !model.folders.contains { $0.id == folder }
            return FilterDataState(loading: !hasData && !failed && model.dashboardFolderLoading,
                                   failed: failed, hasData: hasData,
                                   updated: model.dashboardFolderUpdated[folder])
        }
        let status = filter?.accountID.flatMap { model.syncStatuses[$0] } ?? model.mailStatus
        let accountMissing = !model.options.demo && (filter?.accountID.map { id in !model.accounts.contains { $0.id == id } } ?? false)
        let needsHistory = filter.map(model.dashboardNeedsHistory) ?? false
        let failure = accountMissing || status?.error != nil || (needsHistory && model.dashboardHistoryError)
        return FilterDataState(loading: model.isAwaitingFirstMail || (needsHistory && model.dashboardFolderLoading),
                               failed: failure, hasData: !accountMissing && (status?.lastSync != nil || model.hasKnownDashboardMail || model.options.demo),
                               updated: needsHistory ? model.dashboardHistoryUpdated : status?.lastSync)
    }

    private func cardScope(_ filter: DashboardFilter) -> String {
        if filter.isPhone { return String(localized: "Журнал SIP") }
        let folder = filter.folderID.flatMap { id in model.folders.first { $0.id == id }?.name }
            ?? (filter.folderID == nil ? String(localized: "Входящие") : String(localized: "Папка недоступна"))
        if let accountID = filter.accountID, let account = model.accounts.first(where: { $0.id == accountID }) {
            return account.email + " · " + folder
        }
        return folder
    }

    private func move(_ filter: DashboardFilter, by step: Int) {
        guard let index = model.dashboardFilters.firstIndex(where: { $0.id == filter.id }),
              model.dashboardFilters.indices.contains(index + step) else { return }
        model.dashboardFilters.swapAt(index, index + step)
    }

    private func calls(for filter: DashboardFilter) -> [CallRecord] {
        phone.book.calls.filter {
            filter.matchesCall($0, displayName: phone.book.displayName(for: $0.number, fallback: $0.name), now: model.now)
        }.sorted { $0.start > $1.start }
    }

    private var letters: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Button {
                    if model.relatedTarget != nil { model.exitRelated() }
                    else { model.closeDashboardList() }
                } label: { Image(systemName: "chevron.left") }
                    .labelHelp(model.relatedTarget == nil ? String(localized: "К фильтрам") : String(localized: "Назад"))
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(model.dashboardListTitle)
                        .font(.title3.weight(.semibold))
                    if model.dashboardAllUnread && model.relatedTarget == nil {
                        Text("Все синхронизированные входящие").font(.caption).foregroundStyle(Palette.secondaryText)
                    } else if model.relatedTarget == nil, let filter = model.dashboardFilter {
                        Text(filter.periodTitle + " · " + filter.detailTitle)
                            .font(.caption)
                            .foregroundStyle(Palette.secondaryText)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: Space.xs)
                if model.relatedTarget == nil, model.dashboardWidgetCallFilter == nil, let filter = model.dashboardFilter {
                    Button("Настроить") { editing = filter }
                }
                if model.relatedTarget == nil {
                    Button { model.dashboardAscending.toggle() } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .labelHelp(String(localized: "Порядок"))
                }
            }
            if model.relatedTarget != nil {
                RelatedFilterBar(showTitle: false)
                mailList
            } else {
                ListSearchField(text: $model.dashboardSearch, focus: $focusSearch, prompt: "Поиск по фильтру")
                    .onAppear { if model.consumeSearchFocusRequest() { focusSearch = true } }
                    .onChange(of: model.searchFocusRequest) { if model.consumeSearchFocusRequest() { focusSearch = true } }
                if let filter = model.dashboardFilter, filter.isPhone {
                    phoneList(filter)
                } else {
                    mailList
                }
            }
        }
        .padding(Space.xxl)
        .background(Panel())
    }

    @ViewBuilder private var mailList: some View {
        let state = dataState(for: model.dashboardFilter)
        if model.relatedTarget == nil {
            if state.failed {
                HStack {
                    InlineNotice(state.hasData ? String(localized: "Частичные данные") : String(localized: "Не удалось обновить"))
                    Spacer(minLength: Space.xs)
                    if let updated = state.updated { Text(Format.time(updated)).font(.caption).foregroundStyle(Palette.secondaryText) }
                    Button("Обновить") { model.refreshMail(); Task { await model.loadDashboardFolders() } }
                }
            } else if state.loading {
                ProgressView().controlSize(.small)
            }
        }
        let items = model.dashboardVisibleItems
        if items.isEmpty {
            EmptyState(symbol: "tray", text: state.failed && model.relatedTarget == nil ? String(localized: "Не удалось обновить") : model.dashboardSearch.isEmpty ? String(localized: "Нет писем по фильтру") : String(localized: "Ничего не найдено"),
                       loading: model.relatedLoading || (model.relatedTarget == nil && state.loading && !state.failed))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: Space.xxs) {
                        ForEach(model.rows(of: model.dashboardThreads)) { entry in
                            ItemRow(item: entry.item, thread: entry.thread, isMember: entry.isMember, expanded: entry.expanded)
                                .id(entry.item.id)
                        }
                    }
                }
                .task {
                    if let anchor = listAnchor {
                        let available = Set(items.map(\.id))
                        let next = anchorOrder.firstIndex(of: anchor).flatMap { index in
                            anchorOrder.dropFirst(index).first(where: available.contains)
                                ?? anchorOrder.prefix(index).reversed().first(where: available.contains)
                        }
                        if let target = available.contains(anchor) ? anchor : next { proxy.scrollTo(target, anchor: .center) }
                    }
                }
            }
        }
        if model.relatedTarget == nil, !items.isEmpty || !state.loading && !state.failed {
            Text("Писем: \(items.count)").font(.caption).foregroundStyle(Palette.secondaryText)
        }
    }

    @ViewBuilder private func phoneList(_ filter: DashboardFilter) -> some View {
        let query = model.dashboardSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = calls(for: filter).filter { call in
            query.isEmpty || call.number.localizedCaseInsensitiveContains(query) ||
                phone.book.displayName(for: call.number, fallback: call.name).localizedCaseInsensitiveContains(query)
        }
        let shown = model.dashboardAscending ? Array(matching.reversed()) : matching
        if shown.isEmpty {
            EmptyState(symbol: "phone.arrow.down.left", text: query.isEmpty ? String(localized: "Пропущенных нет") : String(localized: "Ничего не найдено"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: Space.xs) {
                    ForEach(shown) { call in
                        let name = phone.book.displayName(for: call.number, fallback: call.name)
                        HStack(spacing: Space.md) {
                            Image(systemName: "phone.arrow.down.left")
                                .foregroundStyle(Palette.dangerText)
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(name).font(.callout.weight(.semibold))
                                if name != call.number {
                                    Text(call.number).font(.caption).foregroundStyle(Palette.secondaryText)
                                }
                            }
                            Spacer()
                            Text(PhoneFormat.when(call.start, now: model.now))
                                .font(.caption).foregroundStyle(Palette.secondaryText)
                            Button {
                                model.show(.phone, restore: false)
                                phone.dialed = call.number
                                phone.dial(call.number)
                            } label: {
                                Label("Перезвонить", systemImage: "phone")
                            }
                            .disabled(!phone.isRegistered || phone.inCall || PhoneNumber.dialable(call.number).isEmpty)
                        }
                        .padding(Space.md)

                    }
                }
            }
        }
        Text("Звонков: \(shown.count)").font(.caption).foregroundStyle(Palette.secondaryText)
    }

}

private struct DashboardFilterEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var phone: PhoneService
    let width: CGFloat
    @ViewState private var filter: DashboardFilter
    @ViewState private var scopeExpanded = false
    @ViewState private var advancedExpanded = false
    @ViewState private var showCardOptions = false
    @ViewState private var senderText = ""
    @ViewState private var previewItems: [TimelineItem]?
    @ViewState private var previewFailed = false

    private struct PreviewKey: Equatable {
        let folder: String?
        let days: Int
        let isPhone: Bool
    }

    init(filter: DashboardFilter, phone: PhoneService, width: CGFloat) {
        _filter = ViewState(wrappedValue: filter)
        self.phone = phone
        self.width = width
    }

    private var phoneSource: Binding<Bool> {
        Binding(get: { filter.isPhone }, set: { phone in
            guard phone != filter.isPhone else { return }
            filter.condition = phone ? .missedCalls : .all
            filter.extraConditions = nil
            filter.matchAny = nil
            filter.cardAppearance = nil
            filter.accountID = nil
            filter.folderID = nil
            filter.labelID = nil
            filter.priorityID = nil
            filter.query = ""
            filter.senders = nil
            senderText = ""
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Настройка фильтра").font(.title2.weight(.semibold))
                    Text("Выберите одно или несколько условий для счётчика.")
                        .font(.callout).foregroundStyle(Palette.secondaryText)
                }
                Spacer()
                CapsulePicker("Источник", selection: phoneSource, values: [false, true]) { value in
                    switch value {
                    case false: Label("Почта", systemImage: "envelope")
                    case true: Label("Телефон", systemImage: "phone")
                    }
                }
                .frame(width: 230)
            }

            if width < 750 {
                CapsulePicker("", selection: $showCardOptions, values: [false, true]) { card in
                    if card {
                        Text("Карточка")
                    } else {
                        Text("Условия")
                    }
                }
            }
            ScrollView {
                let compact = width < 750
                let layout = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xl))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: Space.xxl))
                layout {
                    if !compact || !showCardOptions {
                    VStack(alignment: .leading, spacing: Space.lg) {
                        Text("Условия").font(.headline)
                        if filter.isPhone {
                            VStack(alignment: .leading, spacing: Space.sm) {
                                Label(DashboardFilter.Condition.missedCalls.title, systemImage: DashboardFilter.Condition.missedCalls.symbol)
                                    .font(.headline)
                                Text(DashboardFilter.Condition.missedCalls.explanation)
                                    .font(.callout).foregroundStyle(Palette.secondaryText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(Space.xl)
                            .background(Fill.accentFaint, in: RoundedRectangle(cornerRadius: Radius.md))
                        } else {
                            if conflictingConditions {
                                Label("Условия исключают друг друга. Выберите любое условие или измените выбор.", systemImage: "exclamationmark.triangle")
                                    .font(.callout).foregroundStyle(Palette.warningText)
                            }
                            if filter.conditions.count > 1 {
                                CapsulePicker("Совпадение", selection: Binding(get: { filter.matchAny ?? false }, set: { filter.matchAny = $0 }), values: [false, true]) { value in
                                    switch value {
                                    case false: Text("Все условия")
                                    case true: Text("Любое условие")
                                    }
                                }
                            }
                            ForEach(conditionGroups, id: \.title) { group in
                                Text(group.title).font(.caption.weight(.semibold)).foregroundStyle(Palette.secondaryText)
                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: Space.sm) {
                                    ForEach(group.conditions, id: \.self) { condition in conditionRow(condition) }
                                }
                            }
                            if filter.conditions == [.all] {
                                Text("Без условий показываются все письма выбранной папки.")
                                    .font(.caption).foregroundStyle(Palette.secondaryText)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !compact || showCardOptions {
                    VStack(alignment: .leading, spacing: Space.xl) {
                        Text("Карточка").font(.headline)
                        Text("Название").font(.callout.weight(.medium))
                        TextField("Название", text: $filter.name, prompt: Text(filter.primaryCondition.title))
                            .textFieldStyle(GlassTextFieldStyle())
                        Text("Период").font(.callout.weight(.medium))
                        CapsulePicker("Период", selection: $filter.days, values: [1, 7, 30]) { value in
                            switch value {
                            case 1: Text("1 день")
                            case 7: Text("7 дней")
                            case 30: Text("30 дней")
                            default: Text("30 дней")
                            }
                        }
                        .disabled(filter.conditions == [.snoozed])
                        if !filter.isPhone {
                            Text("Отправители").font(.callout.weight(.medium))
                            PeopleField(people: Binding(get: { filter.senders ?? [] }, set: { filter.senders = $0 }),
                                        text: $senderText, placeholder: String(localized: "имя или адрес"),
                                        preferredSuggestions: (previewItems ?? []).compactMap { $0.mail?.from })
                            if unresolvedSender {
                                Text("Выберите отправителя из списка").font(.caption).foregroundStyle(Palette.secondaryText)
                            }
                            DisclosureGroup(isExpanded: $scopeExpanded) {
                                VStack(alignment: .leading, spacing: Space.md) {
                                    GlassPicker("Ящик", selection: $filter.accountID) {
                                        Text("Все ящики").tag(String?.none)
                                        ForEach(model.accounts) { account in
                                            Text(account.email).tag(Optional(account.id))
                                        }
                                    }
                                    GlassPicker("Папка", selection: $filter.folderID) {
                                        Text("Входящие").tag(String?.none)
                                        ForEach(model.orderedFolders.filter { $0.role != .inbox || $0.accountName != nil }) { folder in
                                            Text(folder.path + (folder.accountName.map { " · " + $0 } ?? "")).tag(Optional(folder.id))
                                        }
                                    }
                                    .disabled(filter.conditions == [.snoozed])
                                }
                                .padding(.top, Space.sm)
                            } label: {
                                VStack(alignment: .leading, spacing: Space.xxs) {
                                    Text("Ящик и папка").font(.callout.weight(.medium))
                                    Text(scopeTitle).font(.caption).foregroundStyle(Palette.secondaryText)
                                }
                            }
                        }
                        DisclosureGroup(isExpanded: $advancedExpanded) {
                            advanced
                        } label: {
                            Text("Дополнительно").font(.callout.weight(.medium))
                        }
                    }
                    .frame(width: compact ? nil : 265, alignment: .leading)
                    .frame(maxWidth: compact ? .infinity : nil, alignment: .leading)
                    .padding(Space.xl)
                    }
                }
            }
            .id(showCardOptions)

            Divider()
            HStack(spacing: Space.md) {
                Image(systemName: filter.primaryCondition.symbol)
                    .foregroundStyle(filter.primaryCondition.tint)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(filter.title).font(.headline)
                    Text(filter.ruleTitle + " · " + filter.periodTitle + (filter.isPhone ? "" : " · " + scopeTitle))
                        .font(.caption).foregroundStyle(Palette.secondaryText)
                        .lineLimit(2)
                }
                Spacer()
                preview
                Button("Отмена") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Сохранить") { save() }.keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(unresolvedSender)
            }
        }
        .padding(Space.page)
        .frame(width: width, height: 610)
        .task {
            if model.options.demo, model.options.dashboardPreview == "senders" {
                try? await Task.sleep(for: .milliseconds(300))
                senderText = "a.koz"
            }
        }
        .task(id: PreviewKey(folder: filter.folderID, days: filter.days, isPhone: filter.isPhone)) {
            previewItems = nil
            previewFailed = false
            guard !filter.isPhone else { return }
            do {
                let items = try await model.dashboardPreviewSource(for: filter)
                guard !Task.isCancelled else { return }
                previewItems = items
            } catch {
                guard !Task.isCancelled else { return }
                previewFailed = true
            }
        }
    }

    private var conditionGroups: [(title: String, conditions: [DashboardFilter.Condition])] {
        [(String(localized: "Прочитанность"), [.unread, .read]),
         (String(localized: "Адресация"), [.direct, .onlyMe, .copy]),
         (String(localized: "Ответ"), [.answer, .answered]),
         (String(localized: "Другие условия"), [.important, .snoozed, .attachments])]
    }

    private var conflictingConditions: Bool {
        guard filter.matchAny != true else { return false }
        let conditions = filter.conditions
        return (conditions.contains(.read) && conditions.contains(.unread))
            || (conditions.contains(.answer) && conditions.contains(.answered))
    }

    private var scopeTitle: String {
        let account = model.accounts.first { $0.id == filter.accountID }?.email ?? String(localized: "Все ящики")
        let folder = model.folders.first { $0.id == filter.folderID }?.path
            ?? (filter.folderID == nil ? String(localized: "Входящие") : String(localized: "Папка недоступна"))
        return account + " · " + folder
    }

    private func conditionRow(_ condition: DashboardFilter.Condition) -> some View {
        let selected = filter.conditions.contains(condition)
        return Button {
            guard !filter.isPhone else { return }
            var choices = filter.conditions.filter { $0 != .all }
            if selected { choices.removeAll { $0 == condition } }
            else { choices.append(condition) }
            filter.condition = choices.first ?? .all
            filter.extraConditions = choices.count > 1 ? Array(choices.dropFirst()) : nil
            if filter.conditions == [.snoozed] { filter.folderID = nil }
        } label: {
            HStack(alignment: .top, spacing: Space.sm) {
                GlassCheckmark(selected: selected)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Label(condition.title, systemImage: condition.symbol)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Text(condition.explanation)
                        .font(.caption)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(Space.md)
            .frame(maxWidth: .infinity, minHeight: 65, alignment: .topLeading)
            .contentShape(RoundedRectangle(cornerRadius: Radius.md))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var advanced: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            TextField(filter.isPhone ? String(localized: "Имя или номер") : String(localized: "Тема или отправитель"), text: $filter.query)
                .textFieldStyle(GlassTextFieldStyle())
            if !filter.isPhone {
                GlassPicker("Приоритет", selection: $filter.priorityID) {
                    Text("Любой приоритет").tag(Int?.none)
                    ForEach(Priority.allCases) { priority in
                        Text(priority.title).tag(Optional(priority.rawValue))
                    }
                }
                GlassPicker("Метка", selection: $filter.labelID) {
                    Text("Любая метка").tag(String?.none)
                    ForEach(MailLabel.allCases) { label in
                        Text(label.title).tag(Optional(label.rawValue))
                    }
                }
                Text("Метки задаются вручную, правилами или ИИ, если он включён.")
                    .font(.caption).foregroundStyle(Palette.secondaryText)
                GlassPicker("Значок и цвет", selection: $filter.cardAppearance) {
                    Text("По условию").tag(DashboardFilter.Condition?.none)
                    ForEach(DashboardFilter.Condition.allCases.filter { $0 != .missedCalls }, id: \.self) { condition in
                        Label(condition.title, systemImage: condition.symbol).tag(Optional(condition))
                    }
                }
            }
        }
        .padding(.top, Space.sm)
    }

    private var unresolvedSender: Bool {
        !filter.isPhone && !senderText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !Person.parseList(senderText).contains { $0.address?.contains("@") == true }
    }

    private var configuredFilter: DashboardFilter {
        var result = filter
        if !filter.isPhone { result.senders = PeopleField.merged(filter.senders ?? [], typed: senderText) }
        return result
    }

    @ViewBuilder private var preview: some View {
        if filter.isPhone {
            let count = phone.book.calls.filter {
                filter.matchesCall($0, displayName: phone.book.displayName(for: $0.number, fallback: $0.name), now: model.now)
            }.count
            Text("Звонков: \(count)").font(.callout.weight(.semibold))
        } else if let previewItems {
            Text("Писем: \(model.dashboardItems(for: configuredFilter, source: previewItems).count)")
                .font(.callout.weight(.semibold))
        } else if previewFailed {
            Label("Предпросмотр недоступен", systemImage: "exclamationmark.triangle")
                .font(.caption).foregroundStyle(Palette.warningText)
        } else {
            ProgressView().controlSize(.small)
        }
    }

    private func save() {
        guard !unresolvedSender else { return }
        filter = configuredFilter
        if filter.isPhone || filter.conditions == [.snoozed] { filter.folderID = nil }
        if let index = model.dashboardFilters.firstIndex(where: { $0.id == filter.id }) {
            model.dashboardFilters[index] = filter
        } else {
            model.dashboardFilters.append(filter)
        }
        model.openDashboardFilter(filter.id)
        Task { await model.updateDashboardFilters() }
        dismiss()
    }
}
