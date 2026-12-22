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

private struct WorkspaceHeightsKey: PreferenceKey {
    static let defaultValue: [WorkspaceWidget: CGFloat] = [:]
    static func reduce(value: inout [WorkspaceWidget: CGFloat], nextValue: () -> [WorkspaceWidget: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Домашняя страница с выборками почты и текущим календарём.
struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var phone: PhoneService
    @ViewState private var editing: DashboardFilter?
    @AppStorage("workspaceLayout") private var workspaceData = Data()
    @ViewState private var cachedLayout = WorkspaceLayout()
    @ViewState private var layoutLoaded = false
    @ViewState private var editingWorkspace = false
    @ViewState private var galleryOpen = false
    @Namespace private var widgetMotion
    @ViewState private var dropWidget: WorkspaceWidget?
    @ViewState private var draggedWidget: WorkspaceWidget?
    @ViewState private var dragPoint: CGPoint?
    @ViewState private var widgetFrames: [WorkspaceWidget: CGRect] = [:]
    private static let workspaceSpace = "workspaceWidgets"
    @ViewState private var widgetHeights: [WorkspaceWidget: CGFloat] = [:]
    private final class HeightUpdate { var task: Task<Void, Never>? }
    @ViewState private var heightUpdate = HeightUpdate()

    private var layout: WorkspaceLayout {
        get { layoutLoaded ? cachedLayout : model.options.demo ? WorkspaceLayout() : WorkspaceLayout.decode(workspaceData) }
        nonmutating set {
            cachedLayout = newValue
            if !layoutLoaded { layoutLoaded = true }
            if !model.options.demo, let data = try? JSONEncoder().encode(newValue) { workspaceData = data }
        }
    }
    @ViewState private var showAllReminders = false
    @ViewState private var filterEditorWidth: CGFloat = 850
    @ViewState private var listAnchor: String?
    @AppStorage("dashboardRightWidth") private var preferredRightWidth: Double = 0
    @ViewState private var calendarItems: [TimelineItem] = []
    @FocusState private var focusSearch: Bool

    private struct AgendaKey: Equatable {
        let day: Date
        let endDay: Date
        let revision: Int
    }

    var body: some View {
        VStack(spacing: MainView.gap) {
            header
                .padding(.bottom, CreateButton.labelInset(model.createActionsExpanded))
                .zIndex(2)
            GeometryReader { geometry in
                let compact = geometry.size.width < 780
                let rightLimit = max(340, geometry.size.width - 210 - MainView.gap)
                let requested = preferredRightWidth > 0 ? preferredRightWidth : geometry.size.width * 0.48
                let rightWidth = min(max(requested, 340), rightLimit)
                let leftWidth = geometry.size.width - rightWidth - MainView.gap
                HStack(alignment: .top, spacing: 0) {
                    overview(width: leftWidth, height: geometry.size.height, compact: compact || leftWidth < 320)
                        .frame(width: leftWidth)
                        .disabled(model.draft != nil)
                        .tourSpot(.widgets)
                        .clipped()
                    ResizeHandle(value: $preferredRightWidth, current: rightWidth, range: 340...rightLimit,
                                 dimension: .width, growsTowardStart: true, reset: 0,
                                 name: String(localized: "ширина правой панели"))
                    right.frame(width: rightWidth)
                        .frame(maxHeight: .infinity, alignment: .topLeading)
                        .tourSpot(.inspector)
                }
            }
        }
        .padding(MainView.gap)
        .onGeometryChange(for: CGFloat.self) {
            min(850, max(560, (($0.size.width - Space.page) / 32).rounded(.down) * 32))
        } action: { filterEditorWidth = $0 }
        .onAppear {
            if !layoutLoaded { cachedLayout = model.options.demo ? WorkspaceLayout() : WorkspaceLayout.decode(workspaceData); layoutLoaded = true }
        }
        .onChange(of: workspaceData) { _, data in
            guard !model.options.demo else { return }
            let decoded = WorkspaceLayout.decode(data)
            if cachedLayout != decoded { cachedLayout = decoded }
        }
        .onDisappear { heightUpdate.task?.cancel(); model.deactivateDashboard() }
        .task {
            await model.loadDashboardFolders()
            if model.options.demo {
                switch model.options.dashboardPreview {
                case "workspace": editingWorkspace = true
                case "gallery": editingWorkspace = true; galleryOpen = true
                case "widgets":
                    layout.order = [.mail, .calls, .meeting, .reminders, .timeline, .counters, .note]
                    layout.halfWidth = [.mail, .calls, .meeting, .reminders]
                case "editor": editing = model.dashboardFilters.first { $0.condition == .direct }
                case "senders": editing = DashboardFilter(name: "", condition: .all)
                case "calls":
                    if let filter = model.dashboardFilters.first(where: { $0.isPhone }) { model.openDashboardFilter(filter.id) }
                default: break
                }
            }
        }
        .task(id: AgendaKey(day: model.calendar.startOfDay(for: model.now), endDay: model.calendar.startOfDay(for: model.now.addingTimeInterval(10800)), revision: model.calendarRevision)) {
            let today = await model.dayCalendarItems(on: model.now)
            let end = model.now.addingTimeInterval(3 * 3600)
            let nextDay = model.calendar.isDate(end, inSameDayAs: model.now) ? [] : await model.dayCalendarItems(on: end)
            guard !Task.isCancelled else { return }
            var seen = Set<String>()
            calendarItems = (today + nextDay).filter { seen.insert($0.id).inserted }
            model.registerDashboardAgenda(calendarItems)
        }
        .onChange(of: model.selectedID) { _, id in
            if let id { listAnchor = id }
        }
        .onChange(of: model.dashboardSelectedFilter) { listAnchor = nil }
        .onChange(of: model.dashboardAllUnread) { listAnchor = nil }
        .onChange(of: editingWorkspace) { _, editing in
            if !editing { draggedWidget = nil; dragPoint = nil; dropWidget = nil }
        }
        .sheet(isPresented: $galleryOpen) {
            WorkspaceWidgetGallery(available: WorkspaceWidget.allCases.filter { !layout.order.contains($0) }) { widget in
                withAnimation(Motion.move) { if !layout.order.contains(widget) { layout.order.append(widget) } }
                galleryOpen = false
            }
        }
        .sheet(item: $editing) { filter in
            DashboardFilterEditor(filter: filter, phone: phone, width: filterEditorWidth)
        }
    }

    private func overview(width: CGFloat, height: CGFloat, compact: Bool) -> some View {
        let rows = layout.rows(wide: width >= 580)
        let autoHeight = timelineHeight(height, rows: rows)
        let measureHeights = layout.order.contains(.timeline) && layout.heights[WorkspaceWidget.timeline.rawValue] == nil
        return ScrollView {
            VStack(spacing: MainView.gap) {
                if editingWorkspace { workspaceTools }
                ForEach(rows, id: \.self) { row in
                    let half = width >= 580 && row.first.map { layout.halfWidth?.contains($0) == true } == true
                    let available = width - Space.xs * 2
                    let blockWidth = half ? (available - MainView.gap) / 2 : available
                    HStack(alignment: .top, spacing: MainView.gap) {
                        ForEach(row) { widget in
                            measuredWidget(widget, width: blockWidth, timelineHeight: autoHeight,
                                           compact: compact || half, measureHeight: measureHeights && widget != .timeline)
                        }
                        if half && row.count == 1 { Spacer(minLength: 0) }
                    }
                }
                if layout.order.isEmpty {
                    if editingWorkspace {
                        Button { galleryOpen = true } label: {
                            Label("Добавить виджет", systemImage: "plus")
                                .frame(maxWidth: .infinity, minHeight: 100)
                                .background(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(Fill.stroke, style: StrokeStyle(lineWidth: 1, dash: [4])))
                        }.buttonStyle(.plain)
                    } else {
                        Button("Добавить виджет") { editingWorkspace = true; galleryOpen = true }.padding(Space.xl)
                    }
                }
            }
            .padding(Space.xs)
        }
        .coordinateSpace(name: Self.workspaceSpace)
        .onPreferenceChange(WorkspaceHeightsKey.self) { heights in
            guard widgetHeights != heights else { return }
            heightUpdate.task?.cancel()
            // Изменение высоты таймлайна запускает ещё один проход раскладки.
            // Дождаться остановки изменения размеров, чтобы не делать его на каждом кадре.
            heightUpdate.task = Task {
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
                if widgetHeights != heights { widgetHeights = heights }
            }
        }
        .overlay(alignment: .topLeading) {
            if let widget = draggedWidget, let point = dragPoint {
                WorkspaceWidgetPreview(widget: widget)
                    .frame(width: 210, height: 130)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.lg))
                    .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(Fill.accentStrong))
                    .position(x: max(105, min(width - 105, point.x + 95)), y: max(65, point.y + 35))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .background(Panel())
    }

    @ViewBuilder private func measuredWidget(_ widget: WorkspaceWidget, width: CGFloat, timelineHeight: CGFloat,
                                             compact: Bool, measureHeight: Bool) -> some View {
        let block = workspaceBlock(widget, width: width, timelineHeight: timelineHeight, compact: compact)
            .frame(width: width)
            .background {
                if measureHeight {
                    GeometryReader { proxy in
                        Color.clear.preference(key: WorkspaceHeightsKey.self,
                                               value: [widget: (proxy.size.height / 2).rounded(.up) * 2])
                    }
                }
            }
        if editingWorkspace {
            block.matchedGeometryEffect(id: widget, in: widgetMotion)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.workspaceSpace)) } action: {
                    if widgetFrames[widget] != $0 { widgetFrames[widget] = $0 }
                }
        } else {
            block
        }
    }

    private func workspaceBlock(_ widget: WorkspaceWidget, width: CGFloat, timelineHeight: CGFloat, compact: Bool) -> some View {
        VStack(spacing: Space.xs) {
            if editingWorkspace { widgetControls(widget) }
            widgetContent(widget, width: width, timelineHeight: timelineHeight, compact: compact)
            if editingWorkspace && (widget == .timeline || widget == .note) {
                let defaultHeight = widget == .timeline ? timelineHeight : 220
                ResizeHandle(value: widgetHeight(widget, defaultHeight: defaultHeight),
                             current: layout.heights[widget.rawValue] ?? defaultHeight,
                             range: 180...900, dimension: .height, reset: 0,
                             name: String(localized: "Высота виджета"), alwaysVisible: true)
            }
        }
        .padding(editingWorkspace ? Space.xs : 0)
        .background(RoundedRectangle(cornerRadius: Radius.lg).fill(dropWidget == widget ? Fill.accentFaint : .clear))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(dropWidget == widget ? Color.accentColor : .clear, lineWidth: 2).allowsHitTesting(false))
        .opacity(draggedWidget == widget ? 0.45 : 1)
        .animation(Motion.move, value: draggedWidget)
    }

    private func timelineHeight(_ height: CGFloat, rows: [[WorkspaceWidget]]) -> Double {
        let otherRows = rows.filter { !$0.contains(.timeline) }
        let occupied = otherRows.reduce(0.0) { total, row in
            total + (row.compactMap { widgetHeights[$0] }.max() ?? 100) + MainView.gap
        }
        return max(180, height - occupied - Space.xs * 2)
    }

    private func widgetHeight(_ widget: WorkspaceWidget, defaultHeight: Double) -> Binding<Double> {
        Binding(get: { layout.heights[widget.rawValue] ?? defaultHeight }, set: { value in
            if value == 0 { layout.heights.removeValue(forKey: widget.rawValue) }
            else { layout.heights[widget.rawValue] = value }
        })
    }

    private var workspaceTools: some View {
        HStack {
            Button { galleryOpen = true } label: { Label("Добавить виджет", systemImage: "plus") }
                .buttonStyle(.borderedProminent)
            Spacer(minLength: 0)
            Button("Восстановить раскладку") { withAnimation(Motion.move) { layout = WorkspaceLayout() } }
        }.padding(Space.sm)
    }

    private func widgetControls(_ widget: WorkspaceWidget) -> some View {
        HStack(spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Image(systemName: "line.3.horizontal").padding(Space.sm)
                Text(widget.title).font(.caption.weight(.semibold)).lineLimit(1)
            }
            .contentShape(Rectangle())
            .help("Перетащите для изменения порядка")
            .gesture(DragGesture(minimumDistance: Space.xs, coordinateSpace: .named(Self.workspaceSpace))
                .onChanged { value in
                    draggedWidget = widget
                    dragPoint = value.location
                    let target = layout.order.first { $0 != widget && widgetFrames[$0]?.contains(value.location) == true }
                    if dropWidget != target { withAnimation(Motion.move) { dropWidget = target } }
                }
                .onEnded { _ in
                    withAnimation(Motion.move) {
                        if let target = dropWidget { layout.place(widget, at: target) }
                        dragPoint = nil
                        draggedWidget = nil
                        dropWidget = nil
                    }
                })
            Spacer(minLength: 0)
            if widget == .counters { filterAddButton }
            Button { moveWidget(widget, by: -1) } label: { Image(systemName: "chevron.up") }
                .labelHelp(String(localized: "Переместить вверх"))
                .disabled(layout.order.first == widget)
            Button { moveWidget(widget, by: 1) } label: { Image(systemName: "chevron.down") }
                .labelHelp(String(localized: "Переместить вниз"))
                .disabled(layout.order.last == widget)
            Button {
                var half = layout.halfWidth ?? []
                if half.contains(widget) { half.remove(widget) } else { half.insert(widget) }
                layout.halfWidth = half
            } label: { Image(systemName: layout.halfWidth?.contains(widget) == true ? "rectangle.split.2x1" : "rectangle") }
                .labelHelp(String(localized: "Изменить ширину виджета"))
            Button { layout.order.removeAll { $0 == widget } } label: { Image(systemName: "xmark.circle") }
                .labelHelp(String(localized: "Убрать виджет"))
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, Space.xs)

    }

    private func moveWidget(_ widget: WorkspaceWidget, by step: Int) {
        guard let index = layout.order.firstIndex(of: widget), layout.order.indices.contains(index + step) else { return }
        withAnimation(Motion.move) { layout.order.swapAt(index, index + step) }
    }

    @ViewBuilder private func widgetContent(_ widget: WorkspaceWidget, width: CGFloat, timelineHeight: CGFloat, compact: Bool) -> some View {
        switch widget {
        case .counters:
            VStack(spacing: Space.xs) {
                if !editingWorkspace {
                    HStack {
                        Text("Фильтры").font(.headline)
                        Spacer()
                        filterAddButton
                    }.padding(.horizontal, Space.xs)
                }
                cards(width: width, compact: compact)
            }.tourSpot(.mailList)
        case .meeting: nearestMeeting
        case .timeline:
            DayCalendarPanel(embedded: true)
                .frame(height: min(900, max(180, layout.heights[widget.rawValue] ?? timelineHeight)))
                .tourSpot(.timeline)
        case .reminders: remindersPanel(compact: compact)
        case .mail: mailWidget
        case .calls: missedWidget
        case .note: DayNotePanel().frame(height: min(900, max(180, layout.heights[widget.rawValue] ?? 220)))
        }
    }

    private var mailWidget: some View {
        let filters = model.dashboardFilters.filter { !$0.isPhone }
        let filter = filters.first { $0.id == layout.mailFilter }
        let items = (filter.map { model.dashboardItems(for: $0) } ?? model.inboxUnread).sorted { $0.time > $1.time }
        return VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                if !editingWorkspace { Text("Список писем").font(.headline) }
                Spacer(minLength: 0)
                Button("Все") { if let filter { model.openDashboardFilter(filter.id) } else { model.openDashboardUnread() } }
            }
            if editingWorkspace {
                Picker("Фильтр", selection: Binding(get: { layout.mailFilter }, set: { layout.mailFilter = $0 })) {
                    Text("Все непрочитанные").tag(UUID?.none)
                    ForEach(filters) { Text($0.title).tag(Optional($0.id)) }
                }
            }
            Text(filter?.title ?? String(localized: "Все непрочитанные")).font(.caption).foregroundStyle(Palette.secondaryText)
            ForEach(items.prefix(4)) { item in
                ItemRow(item: item, onSelect: { model.assistantOpen = false })
            }
            if items.isEmpty { Text("Нет писем по фильтру").foregroundStyle(Palette.secondaryText) }
        }.padding(Space.lg)
    }

    private var missedWidget: some View {
        let days = layout.callDays ?? 7
        let filter = DashboardFilter(name: "", condition: .missedCalls, days: days)
        let calls = calls(for: filter)
        return VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                if !editingWorkspace { Text("Пропущенные звонки").font(.headline) }
                Spacer(minLength: 0)
                Tag(text: String(calls.count), tint: .secondary, style: .neutral, size: .compact)
                Button("Все") {
                    model.openDashboardMissedCalls(days: days)
                }
            }
            if editingWorkspace {
                Picker("Период", selection: Binding(get: { layout.callDays ?? 7 }, set: { layout.callDays = $0 })) {
                    Text("За день").tag(1)
                    Text("За 7 дней").tag(7)
                    Text("За 30 дней").tag(30)
                }
            }
            Text(filter.periodTitle).font(.caption).foregroundStyle(Palette.secondaryText)
            ForEach(calls.prefix(4)) { call in
                Button {
                    model.phoneOpen = true
                    phone.dialed = call.number
                } label: {
                    HStack {
                        Image(systemName: "phone.arrow.down.left").foregroundStyle(Palette.dangerText)
                        Text(phone.book.displayName(for: call.number, fallback: call.name)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(Format.time(call.start)).font(.caption).foregroundStyle(Palette.secondaryText)
                    }
                }.buttonStyle(.plain)
            }
            if calls.isEmpty { Text("Нет пропущенных звонков").foregroundStyle(Palette.secondaryText) }
        }.padding(Space.lg)
    }

    private var header: some View {
        headerContents
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, MainView.barLeading + Space.sm)
        .padding(.trailing, Space.sm)
        .frame(height: MainView.barHeight)
        .background(Color.clear.windowDragArea())
    }

    private var headerContents: some View {
        HStack(spacing: Space.lg) {
            HomeScreenSwitcher()
            if !model.createActionsExpanded {
                Text(Format.dayTitle(model.now)).foregroundStyle(Palette.secondaryText).font(.callout).lineLimit(1)
            }
            Spacer(minLength: Space.xs)
            Button { editingWorkspace.toggle() } label: {
                Image(systemName: editingWorkspace ? "checkmark" : "slider.horizontal.3")
            }
            .labelHelp(editingWorkspace ? String(localized: "Готово") : String(localized: "Настроить рабочее пространство"))
            .tourSpot(.workspace)
            if !model.createActionsExpanded { MailStatus().glassCapsule() }
            CreateButton().tourSpot(.create)
        }
    }

    private var filterAddButton: some View {
        BarIconButton(symbol: "plus", tint: Color.accentColor, help: String(localized: "Добавить фильтр")) {
            editing = DashboardFilter(name: "", condition: .all)
        }
        .focusEffectDisabled()
    }

    private func cards(width: CGFloat, compact: Bool) -> some View {
        let count = compact ? 1 : max(1, min(3, Int(width / 172)))
        let columns = Array(repeating: GridItem(.flexible(), spacing: Space.md), count: count)
        return LazyVGrid(columns: columns, spacing: compact ? Space.xs : Space.md) {
            ForEach(model.dashboardFilters) { filter in
                card(filter, compact: compact || width < 360)
            }
            if model.dashboardFilters.isEmpty {
                Button { editing = DashboardFilter(name: "", condition: .all) } label: {
                    Label("Добавить фильтр", systemImage: "plus.circle")
                }
                .padding(Space.xxl)
                .background(Panel())
            }
        }
        .padding(Space.xs)
    }

    private func card(_ filter: DashboardFilter, compact: Bool) -> some View {
        let selected = model.dashboardListOpen && !model.dashboardAllUnread && model.relatedTarget == nil && model.dashboardFilter?.id == filter.id
        let count = filter.isPhone ? calls(for: filter).count : model.dashboardItems(for: filter).count
        let failed = !filter.isPhone && (filter.folderID.map { model.dashboardFolderErrors.contains($0) } ?? (model.dashboardNeedsHistory(filter) && model.dashboardHistoryError))
        let pending = !filter.isPhone && (filter.folderID.map { model.dashboardFolderItems[$0] == nil } ?? (model.isAwaitingFirstMail || (model.dashboardNeedsHistory(filter) && model.dashboardFolderLoading)))
        return Button {
            model.openDashboardFilter(filter.id)
        } label: {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .center, spacing: Space.sm) {
                    Image(systemName: (filter.cardAppearance ?? filter.primaryCondition).symbol)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(filter.cardAppearance?.tint ?? (filter.primaryCondition == .unread ? Color.accentColor : filter.primaryCondition == .important || filter.isPhone ? Palette.danger : Color.secondary))
                    Text(filter.title)
                        .font(.callout.weight(.semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                    Spacer(minLength: Space.xxs)
                    if failed { Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.warningText) }
                    Text(pending ? "—" : String(count))
                        .font(.system(compact ? .headline : .title2, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .fixedSize()
                }
                if !compact {
                    Text(filter.ruleTitle)
                        .font(.caption)
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                }
                Text(filter.conditions == [.snoozed] ? cardScope(filter) : cardScope(filter) + " · " + filter.periodTitle)
                    .lineLimit(1)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
            }
            .padding(compact ? Space.xs : Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: compact ? 44 : 76)
            .overlay(alignment: .leading) {
                if selected { Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, Space.sm).allowsHitTesting(false) }
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.lg))
        }
        .help(filter.detailTitle + " " + cardScope(filter) + " · " + filter.periodTitle)
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("Изменить фильтр") { editing = filter }
            Button("Переместить влево") { move(filter, by: -1) }
            Button("Переместить вправо") { move(filter, by: 1) }
            Button("Удалить фильтр", role: .destructive) {
                model.dashboardFilters.removeAll { $0.id == filter.id }
                Task { await model.loadDashboardFolders() }
            }
        }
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
                    .labelHelp(model.relatedTarget == nil ? String(localized: "Дашборд") : String(localized: "Назад"))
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
                ListSearchField(text: $model.dashboardSearch, focus: $focusSearch)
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
        if model.relatedTarget == nil, let folder = model.dashboardFilter?.folderID {
            if model.dashboardFolderErrors.contains(folder) {
                Label("Папка не обновилась", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Palette.warningText)
            } else if model.dashboardFolderLoading {
                ProgressView().controlSize(.small)
            }
        }
        let items = model.dashboardVisibleItems
        if items.isEmpty {
            EmptyState(symbol: "tray", text: model.dashboardSearch.isEmpty ? String(localized: "Нет писем по фильтру") : String(localized: "Ничего не найдено"),
                       loading: model.relatedLoading || (model.relatedTarget == nil && (model.dashboardFolderLoading || model.isAwaitingFirstMail)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: Space.xxs) {
                        ForEach(model.rows(of: model.dashboardThreads)) { entry in
                            ItemRow(item: entry.item, thread: entry.isMember ? nil : entry.thread, isMember: entry.isMember)
                                .id(entry.item.id)
                        }
                    }
                }
                .task {
                    if let anchor = listAnchor, items.contains(where: { $0.id == anchor }) {
                        proxy.scrollTo(anchor, anchor: .center)
                    }
                }
            }
        }
        if model.relatedTarget == nil {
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
                                phone.dialed = call.number
                                model.phoneOpen = true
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

    @ViewBuilder private var right: some View {
        if model.assistantOpen {
            AssistantChatView(session: model.assistant, ai: model.ai)
                .background(Panel())
        } else if model.phoneOpen {
            PhonePanel(phone: model.phone)
                .background(Panel())
        } else if model.dayCalendarOpen {
            DayCalendarPanel()
                .background(Panel())
        } else if model.dashboardListOpen && !model.inspectorHasContent {
            letters
                .frame(maxHeight: .infinity, alignment: .topLeading)
        } else {
            InspectorView()
                .clipShape(RoundedRectangle(cornerRadius: Panel.radius))
        }
    }

    private var nearestMeeting: some View {
        let meetings = calendarItems.filter {
            $0.kind == .event && $0.event?.isCancelled != true && $0.event?.myResponse != .declined && !model.status(of: $0).isDone
        }
        let next = NearestMeeting.pick(meetings, now: model.now, needsLink: false)
        return VStack(alignment: .leading, spacing: Space.md) {
            if !editingWorkspace { Label("Ближайшая встреча", systemImage: "calendar.badge.clock").font(.headline) }
            if let next {
                Button { model.assistantOpen = false; model.selectedID = next.id } label: {
                    Text(next.title).font(.title3.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain)
                Text(Format.range(next.time, next.end) + " · " + meetingCountdown(next)).foregroundStyle(Palette.secondaryText)
                if let link = next.event?.link {
                    Button { if !model.options.demo { MeetingOpener.open(link) } } label: {
                        Label("Подключиться", systemImage: "video").frame(maxWidth: .infinity)
                    }.modifier(MeetingJoinStyle(imminent: next.time.timeIntervalSince(model.now) <= 600))
                }
            } else { Text("Встреч больше нет").foregroundStyle(Palette.secondaryText) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.xxl)
    }

    private func remindersPanel(compact: Bool) -> some View {
        let reminders = calendarItems.filter { $0.kind == .reminder && !model.status(of: $0).isDone }
        let limit = compact ? 2 : 3
        return VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                if !editingWorkspace { Text("Напоминания").font(.headline) }
                Tag(text: "\(reminders.count)", tint: .secondary, style: .neutral, size: .compact)
                Spacer(minLength: 0)
                if reminders.count > limit {
                    Button { showAllReminders.toggle() } label: {
                        if showAllReminders {
                            Text("Свернуть")
                        } else {
                            Text("Все")
                        }
                    }.buttonStyle(.borderless)
                }
            }
            if reminders.isEmpty {
                Text("Нет напоминаний").foregroundStyle(Palette.secondaryText)
            } else {
                ForEach(reminders.prefix(showAllReminders ? reminders.count : limit)) { reminder in
                    agendaRow(reminder, compact: compact)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(compact ? Space.lg : Space.xl)
    }

    private func meetingCountdown(_ item: TimelineItem) -> String {
        let minutes = Int(ceil(item.time.timeIntervalSince(model.now) / 60))
        if minutes <= 0 { return String(localized: "Идёт сейчас") }
        return String(localized: "Через \(minutes) мин.")
    }

    private func agendaRow(_ item: TimelineItem, compact: Bool) -> some View {
        Button {
            model.assistantOpen = false
            model.selectedID = item.id
        } label: {
            HStack(spacing: Space.md) {
                if !compact {
                    Text(item.isAllDay ? String(localized: "Весь день") : Format.time(item.time))
                        .font(.caption.monospacedDigit()).foregroundStyle(Palette.secondaryText)
                        .frame(width: 72, alignment: .leading)
                }
                RoundedRectangle(cornerRadius: Radius.xs)
                    .fill(item.swiftUIColor)
                    .frame(width: Space.xs, height: 22)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(item.title).font(.callout.weight(.medium)).lineLimit(2)
                    if compact { Text(item.isAllDay ? String(localized: "Весь день") : Format.time(item.time)).font(.caption).foregroundStyle(Palette.secondaryText) }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Palette.secondaryText)
            }
            .padding(.vertical, Space.xxs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct MeetingJoinStyle: ViewModifier {
    let imminent: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if imminent { content.buttonStyle(.borderedProminent) }
        else { content.buttonStyle(.bordered) }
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
