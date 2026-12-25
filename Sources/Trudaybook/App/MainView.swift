import SwiftUI
import AppKit
import TrudaybookCore
import TrudaybookMail

/// Окно по макету: слева панель действий, таймлайн и нижняя полоса
/// («Не разобрано» + месяц), справа — выбранное письмо или событие.
struct MainView: View {
    @EnvironmentObject private var model: AppModel
    /// Ширина правой панели. Запоминается: растянули — так и останется.
    @AppStorage("inspectorWidth") private var inspectorWidth: Double = MainView.defaultInspectorWidth
    /// Насколько таймлайн выше обычного — тянется ручкой под ним.
    @AppStorage("timelineExtra") private var timelineExtra: Double = 0
    /// Доля чата с ассистентом в правой колонке, когда под ним открыто письмо.
    @AppStorage("assistantShare") private var assistantShare: Double = 0.5
    /// Таймлайн тащат за ручку — насколько он сдвинут сейчас.
    @ViewState private var timelineDrag: Double = 0
    @ViewState private var compactTimelineExtras = false
    @ViewState private var compactSummaryOpen = false
    @ViewState private var timelineCompactMode: Bool?

    static let defaultInspectorWidth: Double = 640
    static let minInspectorWidth: Double = 380
    /// Таймлайну и нижнему ряду («Не разобрано» + месяц) нужно не меньше.
    static let minTimelineWidth: Double = 900
    /// Промежуток между панелями и от панелей до края окна — везде один.
    static let gap: Double = 8
    /// Панель действий — вровень с кнопками окна: заголовок высотой 52,
    /// кнопки по его центру (26), значит панель при отступе 8 — высотой 36.
    static let barHeight: Double = 44
    /// Слева в панели действий — место для кнопок окна (закрыть, свернуть,
    /// во весь экран) и зазор после них: при 70 первая кнопка стояла в 5 точках
    /// от зелёной и сливалась с ними.
    static let windowButtonsWidth: Double = 82

    /// Панель действий и строка раздела начинаются правее панели разделов,
    /// но первая кнопка — всё там же, после кнопок окна.
    static let barLeading: Double = max(0, windowButtonsWidth - SectionSidebar.column)

    /// Домашняя: таймлайн, список, месяц и заметка слева, справа — чат
    /// и выбранное.
    private var home: some View {
        GeometryReader { geometry in
            let preferredCompact = geometry.size.width < Self.minTimelineWidth + Self.minInspectorWidth + Self.gap
            if timelineCompactMode ?? preferredCompact {
                compactHome(height: geometry.size.height)
            } else {
                VStack(spacing: Self.gap) {
                    ActionBar()
                        .tourSpot(.actionBar)
                        .padding(.horizontal, Self.gap)
                        .padding(.top, Self.gap)
                        .zIndex(2)
                    GeometryReader { content in
                        let limit = max(Self.minInspectorWidth, content.size.width - Self.minTimelineWidth - Self.gap)
                        let draftOnly = model.draft != nil && preferredCompact
                        let width = draftOnly ? content.size.width - Self.gap : min(max(inspectorWidth, Self.minInspectorWidth), limit)
                        let columnWidth = max(0, content.size.width - width - Self.gap)
                        HStack(spacing: 0) {
                            timelineColumn(height: content.size.height)
                                .frame(width: columnWidth)
                                .opacity(draftOnly ? 0 : 1)
                                .accessibilityHidden(draftOnly)
                            ResizeHandle(value: $inspectorWidth, current: width, range: Self.minInspectorWidth...limit, dimension: .width,
                                         growsTowardStart: true, reset: Self.defaultInspectorWidth, name: String(localized: "ширина правой панели"))
                                .opacity(draftOnly ? 0 : 1)
                                .allowsHitTesting(!draftOnly)
                            rightColumn(height: content.size.height - Self.gap)
                                .frame(width: width - Self.gap)
                                .frame(maxHeight: .infinity)
                                .tourSpot(.inspector)
                                .padding([.trailing, .bottom], Self.gap)
                        }
                    }
                }
            }
            Color.clear.frame(width: 0, height: 0)
                .onAppear { timelineCompactMode = preferredCompact }
                .onChange(of: preferredCompact) { _, value in if model.draft == nil { timelineCompactMode = value } }
                .onChange(of: model.draft == nil) { _, empty in if empty { timelineCompactMode = preferredCompact } }
        }
    }

    private func compactHome(height: CGFloat) -> some View {
        VStack(spacing: Self.gap) {
            HStack(spacing: Space.sm) {
                HomeScreenSwitcher()
                Spacer(minLength: 0)
                CreateButton().tourSpot(.create)
            }
            .controlGlassGroup()
            .padding(.leading, Self.barLeading)
            .padding(.trailing, Space.sm)
            .frame(height: Self.barHeight)
            .zIndex(2)
            GeometryReader { geometry in
                let single = geometry.size.width < 990
                let toolOpen = model.assistantOpen || model.phoneOpen || model.dayCalendarOpen
                let showRight = !single || toolOpen || model.inspectorHasContent || compactSummaryOpen
                let rightWidth = single ? geometry.size.width : max(340, min(inspectorWidth, geometry.size.width * 0.48))
                let leftWidth = single ? geometry.size.width : max(0, geometry.size.width - rightWidth - Self.gap)
                ZStack(alignment: .trailing) {
                    ScrollView {
                        VStack(spacing: Self.gap) {
                            if single {
                                Button { compactSummaryOpen = true } label: { Label("Сводка дня", systemImage: "calendar.badge.clock") }
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                            if model.timelineAtBottom { MailListPanel().frame(height: 300) }
                            if leftWidth < 430 {
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    HStack(spacing: Space.sm) {
                                        compactDayNavigation
                                        Spacer(minLength: 0)
                                        compactSpanPicker
                                    }
                                    Text(model.showsWeek ? Format.weekTitle(model.weekDays) : Format.dayTitle(model.day))
                                        .font(.headline).lineLimit(1)
                                }
                            } else {
                                HStack(spacing: Space.sm) {
                                    compactDayNavigation
                                    Text(model.showsWeek ? Format.weekTitle(model.weekDays) : Format.dayTitle(model.day)).font(.headline).lineLimit(1)
                                    Spacer(minLength: 0)
                                    compactSpanPicker
                                }
                            }
                            Group { if model.showsWeek { WeekView() } else { VerticalTimelineView() } }
                                .frame(height: 300)
                                .environment(\.timelineMetrics, TimelineMetrics.standard)
                            if !model.timelineAtBottom { MailListPanel().frame(height: 340) }
                            DisclosureGroup(isExpanded: $compactTimelineExtras) {
                                HStack(alignment: .top, spacing: Self.gap) {
                                    MonthCalendarView().frame(width: 270)
                                    DayNotePanel().frame(minHeight: 180)
                                }
                            } label: { Text("Месяц и заметка").font(.headline) }
                            .padding(Space.sm)
                        }
                    }.frame(width: leftWidth).clipped()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .opacity(single && showRight ? 0 : 1)
                        .accessibilityHidden(single && showRight)
                        .allowsHitTesting(!single || !showRight)
                    VStack(spacing: Space.xs) {
                        if single && !toolOpen && model.inspectorHasContent && model.draft == nil {
                            Button { model.showDayOverview() } label: { Label("К таймлайну", systemImage: "chevron.left") }
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else if single && compactSummaryOpen && !toolOpen && !model.inspectorHasContent {
                            Button { compactSummaryOpen = false } label: { Label("К таймлайну", systemImage: "chevron.left") }
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        rightColumn(height: geometry.size.height)
                    }
                        .frame(width: rightWidth, alignment: .top)
                        .frame(maxHeight: .infinity)
                        .opacity(showRight ? 1 : 0)
                        .allowsHitTesting(showRight)
                        .accessibilityHidden(!showRight)
                        .tourSpot(.inspector)
                }
            }
        }
        .padding(Self.gap)
    }

    private var compactDayNavigation: some View {
        HStack(spacing: Space.xs) {
            Button { model.shiftDay(-1) } label: { Image(systemName: "chevron.left") }
                .labelHelp(String(localized: "Предыдущий день"))
            Button("Сегодня") { model.showToday() }.fixedSize()
            Button { model.shiftDay(1) } label: { Image(systemName: "chevron.right") }
                .labelHelp(String(localized: "Следующий день"))
        }.fixedSize()
    }

    private var compactSpanPicker: some View {
        CapsulePicker("", selection: $model.timelineSpan, values: [AppModel.TimelineSpan.day, .week]) { span in
            if span == .day {
                Text("День")
            } else {
                Text("Неделя")
            }
        }.fixedSize()
    }

    private var minimumMainWidth: CGFloat {
        720
    }

    private func updateWindowMinimum() {
        guard let window = NSApp.windows.first(where: { $0 is MainWindow }) else { return }
        let width = minimumMainWidth
        window.minSize = NSSize(width: width, height: 640)
        if window.frame.width < width {
            var frame = window.frame
            frame.size.width = width
            if let visible = window.screen?.visibleFrame {
                frame.origin.x = min(max(frame.minX, visible.minX), max(visible.minX, visible.maxX - width))
            }
            window.setFrame(frame, display: true)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            SectionSidebar()
            // Раздел собирается заново при переходе: спрятанная домашняя
            // держала бы фокус и колёсико у невидимых полей.
            ZStack {
                switch model.section {
                case .home:
                    if model.dashboardHome {
                        TodayView(phone: model.phone).transition(.opacity)
                    } else {
                        home.transition(.opacity)
                    }
                case .calendar:
                    CalendarSectionView().transition(.opacity)
                case .mail:
                    if model.savedFiltersOpen {
                        SavedFiltersView(phone: model.phone).transition(.opacity)
                    } else {
                        MailSectionView().transition(.opacity)
                    }
                case .notes:
                    NotesSectionView(state: model.notesSectionState).transition(.opacity)
                case .phone:
                    PhoneSectionView().transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Место заголовка окна — тоже наше (см. `applicationDidFinishLaunching`).
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: minimumMainWidth)
        .task(id: model.sentRequest) { await model.loadConversationSent() }
        .onAppear { updateWindowMinimum() }
        .onChange(of: model.dashboardHome) { updateWindowMinimum() }
        .onChange(of: model.section) { updateWindowMinimum() }
        // Свой фон (цвет, градиент, картинка, сияние) и под него — светлое
        // или тёмное окно.
        .background {
            AppBackgroundView()
                .background(WindowAppearanceSetter(appearance: model.windowAppearance))
        }
        .environment(\.auroraTheme, model.customBackground)
        // После архива и корзины — «Отменить» внизу окна. Только пока есть
        // что показать: пустой слой поверх окна забирал фокус у поля ответа.
        .overlay(alignment: .bottom) {
            if let notice = model.undoNotice {
                UndoBanner(notice: notice)
            }
        }
        // Снимок обзора года: окошко popover в захват своего окна не
        // попадает, поэтому для `--year` он рисуется поверх окна.
        .overlay {
            if model.options.year, model.options.snapshotPath != nil {
                YearCalendarView {}
                    .background(RoundedRectangle(cornerRadius: Radius.lg).fill(.regularMaterial))
            }
        }
        .sheet(item: $model.rescheduleTarget) { item in
            RescheduleSheet(item: item)
        }
        .confirmationDialog(model.declineTarget.map { model.declineDescription($0).title } ?? "",
                            isPresented: Binding(get: { model.declineTarget != nil },
                                                 set: { if !$0 { model.declineTarget = nil } }),
                            presenting: model.declineTarget) { item in
            Button(model.declineDescription(item).button, role: .destructive) { model.confirmDecline(item) }
        } message: { item in
            Text(model.declineDescription(item).message)
        }
        // Перенос встречи с участниками перетаскиванием — сначала вопрос.
        .confirmationDialog(model.pendingMove.map { String(localized: "Перенести встречу «\($0.item.title)»?") } ?? "",
                            isPresented: Binding(get: { model.pendingMove != nil },
                                                 set: { if !$0 { model.pendingMove = nil } }),
                            presenting: model.pendingMove) { _ in
            Button("Перенести") { model.confirmMove() }
            Button("Не переносить", role: .cancel) { model.pendingMove = nil }
        } message: { move in
            Text(Self.moveMessage(move))
        }
        // Удаление встречи из меню правой кнопки: у серии — эту или все.
        .confirmationDialog(model.deleteEventTarget.map { $0.event?.isRecurring == true
                                ? String(localized: "Удалить повторяющуюся встречу")
                                : String(localized: "Удалить встречу «\($0.title)»?") } ?? "",
                            isPresented: Binding(get: { model.deleteEventTarget != nil },
                                                 set: { if !$0 { model.deleteEventTarget = nil } }),
                            presenting: model.deleteEventTarget) { item in
            if item.event?.isRecurring == true {
                ForEach(RecurrenceScope.allCases, id: \.self) { scope in
                    Button(scope.title, role: .destructive) { model.deleteEvent(item, scope: scope) }
                }
            } else {
                Button("Удалить", role: .destructive) { model.deleteEvent(item, scope: .thisEvent) }
            }
        } message: { item in
            if let info = item.event, info.attendees.contains(where: { !$0.isMe }) {
                Text(info.canEdit ? String(localized: "Участники получат отмену встречи.") : String(localized: "Встреча удалится только из вашего календаря."))
            }
        }
        .sheet(item: $model.forwardEventTarget) { item in
            ForwardEventSheet(item: item).environmentObject(model)
        }
        // Редактор встречи — своим окном (`EventEditorWindow`): лист не двигается.
        .alert("Не получилось", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    /// «Было — стало» и кто узнает: день пишется, только если он меняется.
    static func moveMessage(_ move: AppModel.PendingMove) -> String {
        let item = move.item
        let length = (item.end ?? item.time.addingTimeInterval(1800)).timeIntervalSince(item.time)
        let newEnd = move.date.addingTimeInterval(length)
        let sameDay = Calendar.current.isDate(item.time, inSameDayAs: move.date)
        let before = Format.range(item.time, item.end)
        let after = sameDay ? Format.range(move.date, newEnd) : "\(Format.dayTitle(move.date)), \(Format.range(move.date, newEnd))"
        let guests = item.event?.attendees.filter { !$0.isMe }.count ?? 0
        if move.allDay {
            let whole = sameDay ? String(localized: "весь день") : String(localized: "весь день, \(Format.dayTitle(move.date))")
            return String(localized: "Было: \(before). Станет: \(whole). Участники (\(guests)) получат обновлённое приглашение.")
        }
        return String(localized: "Было: \(before). Станет: \(after). Участники (\(guests)) получат обновлённое приглашение.")
    }

    /// Нижнему ряду (список, месяц, заметка) нужно не меньше — иначе
    /// календарь месяца обрезается.
    static let minBottomHeight: Double = 300
    /// Строка дня над таймлайном.
    static let dayHeaderHeight: Double = 30

    /// Сколько можно прибавить таймлайну при этой высоте окна.
    private func maxTimelineExtra(_ height: Double) -> Double {
        let fixed = Self.gap * 4 + Self.dayHeaderHeight
            + Double(TimelineMetrics.standard.panelHeight) + Self.minBottomHeight
        return max(0, height - fixed)
    }

    /// Части колонки — сверху вниз, в порядке на экране.
    private enum ColumnPart: Hashable { case timeline, handle, panels }

    /// Левая часть: действия, таймлайн со строкой дня, список писем, месяц
    /// и заметка. Вертикальный таймлайн — в той же панели и того же размера:
    /// остальное от него не двигается.
    private func timelineColumn(height: Double) -> some View {
        let limit = maxTimelineExtra(height)
        let metrics = TimelineMetrics(extra: CGFloat(min(timelineExtra, limit)))
        let atBottom = model.timelineAtBottom
        // Высоты частей — чтобы, пока таймлайн тащат, знать, куда ему ехать
        // и где поднять список ему навстречу.
        let inner = height - Self.gap * 2
        let timelineHeight = Self.dayHeaderHeight + Self.gap + Double(metrics.panelHeight)
        let travel = max(0, inner - timelineHeight)
        let swapAt = TimelineMoveHandle.swapPoint(travel: travel)
        // Протянули дальше середины — список уже встаёт на место таймлайна,
        // не дожидаясь, пока отпустят: видно, чем кончится перетаскивание.
        let swapping = abs(timelineDrag) > swapAt
        let panelsShift = swapping ? (atBottom ? 1 : -1) * (timelineHeight + Self.gap) : 0
        let parts: [ColumnPart] = atBottom ? [.panels, .handle, .timeline] : [.timeline, .handle, .panels]
        return VStack(spacing: Self.gap) {
            // Таймлайн со строкой дня — сверху или, по настройке, внизу окна:
            // тогда список писем, месяц и заметка над ним, ближе к панели.
            // Ручка между ними — промежуток высотой `gap`. `ForEach`, а не
            // `if`: части сохраняют себя при перестановке — таймлайн доезжает
            // на новое место, а не появляется там заново.
            VStack(spacing: 0) {
                ForEach(parts, id: \.self) { part in
                    switch part {
                    case .timeline:
                        timelineBlock(metrics: metrics, travel: travel, swapAt: swapAt)
                            // Поднятый таймлайн — на своей подложке: строка дня
                            // лежит не на панели, и без неё дата наезжала бы
                            // на строки списка, над которыми едет.
                            .background {
                                if timelineDrag != 0 {
                                    RoundedRectangle(cornerRadius: Panel.radius + Space.xs, style: .continuous)
                                        .fill(Color(nsColor: .windowBackgroundColor))
                                        .padding(-Space.xs)
                                }
                            }
                            .offset(y: timelineDrag)
                            .zIndex(1)
                    case .handle:
                        ResizeHandle(value: $timelineExtra, current: Double(metrics.extra), range: 0...limit, dimension: .height,
                                     growsTowardStart: atBottom, reset: 0, name: String(localized: "высота таймлайна"))
                            .opacity(timelineDrag == 0 ? 1 : 0)
                    case .panels:
                        panelsRow
                            .offset(y: panelsShift)
                            .animation(Motion.move, value: swapping)
                    }
                }
            }
        }
        .padding([.leading, .bottom], Self.gap)
        .frame(minWidth: Self.minTimelineWidth, maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if model.options.demo, let drag = model.options.timelineDrag {
                timelineDrag = atBottom ? max(-drag, -travel) : min(drag, travel)
            }
        }
    }

    /// Строка дня и сам таймлайн (или неделя).
    private func timelineBlock(metrics: TimelineMetrics, travel: Double, swapAt: Double) -> some View {
        VStack(spacing: Self.gap) {
            HStack(spacing: Space.xs) {
                TimelineMoveHandle(drag: $timelineDrag, travel: travel, swapAt: swapAt)
                DayHeader()
            }
            .frame(height: Self.dayHeaderHeight)
            Group {
                if model.showsWeek {
                    WeekView()
                } else {
                    VerticalTimelineView()
                }
            }
            .frame(height: metrics.panelHeight)
            .environment(\.timelineMetrics, metrics)
            .tourSpot(.timeline)
        }
    }

    /// Список писем, месяц и заметка — забирают всё оставшееся по высоте место.
    private var panelsRow: some View {
        HStack(alignment: .top, spacing: Self.gap) {
            MailListPanel()
                .tourSpot(.mailList)
            VStack(spacing: Self.gap) {
                MonthCalendarView()
                    .fixedSize(horizontal: false, vertical: true)
                    .tourSpot(.month)
                DayNotePanel()
                    .tourSpot(.note)
            }
            .frame(width: model.showWeekNumbers ? 290 : 270)
        }
        .frame(minHeight: Self.minBottomHeight, maxHeight: .infinity)
    }
}

/// Ручка слева от строки дня: таймлайн перетаскивают вниз — под список
/// писем, месяц и заметку, — или обратно наверх. Пока тянут, таймлайн едет
/// за мышью, а за серединой пути список встаёт на его место; отпустили
/// там — переезжает, раньше — возвращается.
/// То же, что «Таймлайн в окне» в настройках и ⌥⌘B.
struct TimelineMoveHandle: View {
    @EnvironmentObject private var model: AppModel
    @Binding var drag: Double
    /// Сколько ехать таймлайну до другого края: высота списка с промежутком.
    let travel: Double
    /// С какого сдвига список уже поменялся местами с таймлайном.
    let swapAt: Double
    @ViewState private var hovering = false

    /// Середина пути, но не меньше 90: короткого рывка мало, чтобы
    /// таймлайн переехал случайно.
    static func swapPoint(travel: Double) -> Double {
        max(90, travel / 2)
    }

    var body: some View {
        let atBottom = model.timelineAtBottom
        Image(systemName: "line.3.horizontal")
            .font(.app(.text, weight: .semibold))
            .foregroundStyle(hovering || drag != 0 ? Color.accentColor : Color.secondary)
            .frame(width: 18, height: 26)
            .contentShape(Rectangle())
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { value in
                    // Тянуть можно только туда, куда таймлайн может уехать,
                    // и не дальше другого края.
                    let height = value.translation.height
                    drag = atBottom ? max(min(height, 0), -travel) : min(max(height, 0), travel)
                }
                .onEnded { _ in
                    // Решает то, что уже на экране: список встал на место
                    // таймлайна — значит, переезд.
                    let swap = abs(drag) > swapAt
                    withAnimation(Motion.move) {
                        if swap { model.timelineAtBottom.toggle() }
                        drag = 0
                    }
                })
            .help(atBottom ? String(localized: "Потяните вверх — таймлайн встанет над списком писем (⌥⌘B)")
                           : String(localized: "Потяните вниз — таймлайн встанет под списком писем (⌥⌘B)"))
    }
}

extension MainView {
    /// Чату и письму под ним — не меньше этого: иначе ни ответа, ни письма не прочесть.
    static let minSplitPart: Double = 180

    /// Правая колонка. Сверху всегда чат с ассистентом: свёрнутый — одно
    /// поле вопроса над письмом или встречей, раскрытый — разговор. Есть что
    /// показать под ним (письмо, встреча, ответ, выделение) — чат сверху,
    /// выбранное снизу, между ними ручка; нечего — чат на всю высоту.
    ///
    /// Свёрнутое поле и раскрытый чат — один и тот же вид: при раскрытии
    /// письмо плавно уезжает вниз, а разговор вырастает над полем, и
    /// набранное в нём никуда не девается.
    func rightColumn(height: Double) -> some View {
        let open = model.assistantOpen
        let split = model.inspectorHasContent && height - Self.gap > Self.minSplitPart * 2
        let total = height - Self.gap
        let upper = total - Self.minSplitPart
        let chat = split ? min(max(total * assistantShare, Self.minSplitPart), upper) : height
        // Телефон занимает колонку целиком — на месте письма или встречи.
        // Календарь дня — тоже: он заменяет и чат, и телефон, они его закрывают.
        return ZStack(alignment: .top) {
            if model.dayCalendarOpen {
                panelCard(DayCalendarPanel()
                    .background(Panel()))
                    .transition(.opacity)
            } else if model.phoneOpen {
                panelCard(PhonePanel(phone: model.phone)
                    .background(Panel()))
                    .tourSpot(.phone)
                    .transition(.opacity)
            } else {
                chatAndInspector(open: open, split: split, total: total, upper: upper, chat: chat)
                    .transition(.opacity)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        // Телефон — сразу: пружина в треть секунды читалась как задержка.
        .animation(Motion.quick, value: model.phoneOpen)
        .animation(Motion.quick, value: model.dayCalendarOpen)
    }

    private func chatAndInspector(open: Bool, split: Bool, total: Double, upper: Double, chat: Double) -> some View {
        VStack(spacing: 0) {
            assistantCard
                .frame(height: open ? chat : nil, alignment: .top)
                .tourSpot(.assistant)
            if open, split {
                ResizeHandle(value: Binding(get: { assistantShare * total }, set: { assistantShare = $0 / total }),
                             current: chat, range: Self.minSplitPart...upper, dimension: .height,
                             reset: total / 2, name: String(localized: "высота чата с ассистентом"))
                    .transition(.opacity)
            } else if !open {
                Color.clear.frame(height: Self.gap)
            }
            if !open || split {
                // Под чатом — сколько осталось: приглашение со шкалой дня выше
                // остатка и иначе раздвигало всё окно — панель действий
                // уезжала вниз, низ окна обрезался.
                panelCard(InspectorView().frame(minHeight: 0, maxHeight: .infinity, alignment: .top))
                    .transition(.opacity)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .animation(Motion.move, value: open)
    }

    private var assistantCard: some View {
        panelCard(AssistantChatView(session: model.assistant, ai: model.ai)
            .background(Panel()))
    }

    private func panelCard(_ content: some View) -> some View {
        content.clipShape(RoundedRectangle(cornerRadius: Panel.radius, style: .continuous))
    }
}

/// «Телефон»: открывает набор номера справа. Во время разговора — зелёная
/// с временем, у пропущенных — их число.
struct PhoneButton: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var phone: PhoneService

    var body: some View {
        Button {
            withAnimation(Motion.quick) { model.phoneOpen.toggle() }
        } label: {
            HStack(spacing: Space.sm) {
                Image(systemName: phone.inCall ? "phone.connection.fill" : "phone.fill")
                    .foregroundStyle(phone.inCall || model.phoneOpen ? Palette.success : Color.primary)
                if let call = phone.call, call.state == .active {
                    SwiftUI.TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(PhoneFormat.duration(context.date.timeIntervalSince(call.answered ?? call.started)))
                            .monospacedDigit()
                            .foregroundStyle(Palette.successText)
                    }
                } else if phone.unseenMissed > 0 {
                    Text("\(phone.unseenMissed)")
                        .font(.app(.label, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, Space.sm)
                        .background(Capsule().fill(Palette.danger))
                }
            }
        }
        .buttonStyle(ToolbarPressStyle())
        .glassCapsule()
        .labelHelp(phone.unseenMissed > 0 ? String(localized: "Телефон: пропущенных — \(phone.unseenMissed) (⌥⌘P)")
                                         : String(localized: "Телефон (⌥⌘P)"))
    }
}

/// Оба вида главного экрана используют одну сохранённую настройку.
struct HomeScreenSwitcher: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        CapsulePicker("Главный экран", selection: $model.dashboardHome, values: [true, false], glass: true) { dashboard in
            if dashboard {
                Text("Сегодня")
            } else {
                Text("Таймлайн дня")
            }
        }
        .fixedSize()
        .disabled(model.draft != nil)
        .help(model.draft == nil ? String(localized: "Главный экран")
              : String(localized: "Сохраните или завершите письмо перед сменой главного экрана"))
    }
}

/// Панель действий. Кнопки работают и как цели перетаскивания: элемент
/// с таймлайна или из списка бросают прямо на «В архив» или «Перенести».
struct ActionBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: Space.lg) {
            HomeScreenSwitcher()
            Group {
                // Только значки: подпись — при наведении. Кнопки — одной стеклянной
                // капсулой, как группа в панели инструментов macOS 26.
                buttons(compact: true)
                    .glassBar()
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if let problem = model.accessProblem, !model.options.demo {
                    InlineNotice(problem)
                        .font(.callout)
                        .help("Разрешите доступ в Системных настройках → Конфиденциальность и безопасность")
                }
                UpdateCapsule(updates: model.updates)
                MailStatus()
                    .glassCapsule()
                if model.phone.enabled {
                    PhoneButton(phone: model.phone)
                        .tourSpot(.phoneButton)
                }
            }
            // «Создать» — отдельно от действий над выбранным, в правом краю.
            CreateButton()
                .tourSpot(.create)
        }
        .controlGlassGroup()
        .padding(.horizontal, Space.sm)
        .padding(.leading, MainView.barLeading)
        .frame(height: MainView.barHeight)
        // Пустые места панели двигают окно — как заголовок, которого больше нет.
        .background(Color.clear.windowDragArea())
    }

    private func buttons(compact: Bool) -> some View {
        // Набор и порядок — из настроек («Оформление → Кнопки панели»).
        HStack(spacing: 0) {
            ForEach(model.toolbarButtons) { button in
                if let action = button.action {
                    ActionDropButton(action: action, compact: compact)
                } else {
                    ToolbarExtraButton(button: button, compact: compact)
                }
            }
        }
        .fixedSize()
    }
}

/// Какая почта и как у неё дела: адрес (или число ящиков), время
/// обновления или ошибка.
struct MailStatus: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: Space.sm) {
            if !model.recoverableDrafts.isEmpty {
                Menu {
                    ForEach(model.recoverableDrafts) { record in
                        Button(record.mail.subject.isEmpty ? String(localized: "Письмо без темы") : record.mail.subject) {
                            model.recoverDraft(record)
                        }
                    }
                } label: {
                    Label("\(model.recoverableDrafts.count)", systemImage: "doc.badge.clock")
                        .foregroundStyle(Palette.warningText)
                }
                .labelHelp(String(localized: "Восстановить черновики"))
                .fixedSize()
            }
            connection
        }
    }

    @ViewBuilder private var connection: some View {
        // `--showcase` — снимки для README: тестовые данные без таблички.
        if model.options.demo, model.accounts.isEmpty, model.options.showcase {
            EmptyView()
        } else if model.options.demo, model.accounts.isEmpty {
            Label("Тестовый режим", systemImage: "testtube.2")
                .lineLimit(1)
                .fixedSize()
                .font(.callout)
                .foregroundStyle(Palette.secondaryText)
        } else if !model.accounts.isEmpty {
            let status = model.mailStatus
            let icon = model.accounts.count > 1 ? "tray.2" : "tray"
            let details = [model.mailName, status?.error ?? status?.lastSync.map { String(localized: "обновлено в \(Format.time($0))") }]
                .compactMap { $0 }.joined(separator: " · ")
            // Места мало — сначала уходит «обновлено в …», потом адрес;
            // всё это остаётся в подсказке. Переносов по буквам не бывает.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.md) {
                    Label(model.mailName, systemImage: icon).fixedSize()
                    SyncStatusText(status: status).lineLimit(1).fixedSize()
                    refreshButton(status)
                }
                HStack(spacing: Space.md) {
                    Label(model.mailName, systemImage: icon).fixedSize()
                    if status?.error != nil {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.warningText)
                    }
                    refreshButton(status)
                }
                HStack(spacing: Space.sm) {
                    Image(systemName: status?.error != nil ? "exclamationmark.triangle.fill" : icon)
                        .foregroundStyle(status?.error != nil ? Palette.warning : .secondary)
                    refreshButton(status)
                }
            }
            .help(boxesHelp.isEmpty ? details : boxesHelp)
            .font(.callout)
            .foregroundStyle(Palette.secondaryText)
        } else {
            HStack(spacing: Space.md) {
                Text("Письма тестовые")
                    .lineLimit(1)
                    .fixedSize()
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
                Button("Подключить почту…") { SettingsWindow.show(model: model, tab: .mail) }
            }
        }
    }

    private func refreshButton(_ status: MailSyncStatus?) -> some View {
        Button { model.refreshMail() } label: {
            if status?.isSyncing == true {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "arrow.clockwise")
            }
        }
        .buttonStyle(.borderless)
        .labelHelp(String(localized: "Проверить почту сейчас"))
        .disabled(status?.isSyncing == true)
    }

    /// Подсказка со списком ящиков — когда их несколько.
    private var boxesHelp: String {
        guard model.accounts.count > 1 else { return "" }
        return model.accounts.map { account in
            let status = model.syncStatuses[account.id]
            let state = status?.error ?? status?.lastSync.map { String(localized: "обновлено в \(Format.time($0))") } ?? String(localized: "ещё не обновлялось")
            return "\(account.email) — \(state)"
        }.joined(separator: "\n")
    }
}

struct ActionDropButton: View {
    @EnvironmentObject private var model: AppModel
    let action: ItemAction
    /// Только значок — когда подписи не помещаются.
    var compact = false
    @ViewState private var isTargeted = false
    /// Под курсором — кнопка раздвигается и показывает подпись.
    @ViewState private var isHovered = false

    private var expanded: Bool {
        !compact || isHovered || isTargeted || model.options.hoverAction == action.rawValue
    }

    private var availability: Availability? {
        model.selectedItem.map { model.listAvailability(of: action, for: $0) }
    }

    var body: some View {
        Button {
            // Выделено несколько строк — пачкой только архив.
            if !model.multiSelection.isEmpty {
                if action == .archive { model.archiveSelection() }
            } else {
                model.performSelectedAction(action)
            }
        } label: {
            // Что сюда можно бросить письмо — в подсказке; над целью
            // кнопка подсвечивается акцентом.
            HoverLabel(title: action.title, symbol: action.symbol, expanded: expanded)
                .modifier(GlassButtonSurface(hovered: isHovered, targeted: isTargeted))
                .scaleEffect(isTargeted ? 1.05 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(ToolbarPressStyle())
        .onHover { inside in withAnimation(HoverMotion.animation) { isHovered = inside } }
        .opacity(availability?.isEnabled == false ? 0.45 : 1)
        .help(helpText)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            model.performListAction(action, on: id)
            return true
        } isTargeted: { inside in withAnimation(HoverMotion.animation) { isTargeted = inside } }
    }

    private var helpText: String {
        if case .disabled(let reason) = availability { return reason }
        return String(localized: "\(action.title) — перетащите сюда элемент или нажмите \(action.shortcut)")
    }
}

/// Дата, листание дней, вид и масштаб.
struct DayHeader: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let week = model.showsWeek
        HStack(spacing: Space.md) {
            HStack(spacing: Space.md) {
                Text(week ? Format.weekTitle(model.weekDays) : Format.dayTitle(model.day))
                    .font(.title3.weight(.semibold))
                    .fixedSize()
                if !week { WeatherChip(day: model.day) }
            }
            .fixedSize(horizontal: true, vertical: false)

            // События на весь день — в полосе над колонками дня (в неделе —
            // в шапках дней), а не здесь.
            Spacer(minLength: Space.md)

            // Листание — одной группой, как в Календаре: «‹ Сегодня ›».
            // «Сегодня» не гаснет и на сегодня: тогда возвращает шкалу к «сейчас».
            HStack(spacing: 0) {
                BarIconButton(symbol: "chevron.left",
                              help: week ? String(localized: "Предыдущая неделя (⌘[)") : String(localized: "Предыдущий день (⌘[)")) {
                    model.shiftDay(-1)
                }
                BarTextButton(title: String(localized: "Сегодня"),
                              help: String(localized: "К сегодняшнему дню и текущему времени (⌘T)")) {
                    model.showToday()
                }
                BarIconButton(symbol: "chevron.right",
                              help: week ? String(localized: "Следующая неделя (⌘])") : String(localized: "Следующий день (⌘])")) {
                    model.shiftDay(1)
                }
            }
            .glassBar(height: Self.barHeight)

            // Словами, а не значками «1» и «7»: их принимали за даты.
            CapsulePicker("", selection: $model.timelineSpan, values: [AppModel.TimelineSpan.day, AppModel.TimelineSpan.week], glass: true) { value in
                switch value {
                case AppModel.TimelineSpan.day: Text("День")
                case AppModel.TimelineSpan.week: Text("Неделя")
                }
            }
            .fixedSize()
            .help(week ? String(localized: "Неделя — переключить на день (⌥⌘1)") : String(localized: "День — переключить на неделю (⌥⌘2)"))

            HStack(spacing: 0) {
                // Разобранные письма — прятать с таймлайна или показывать с галочкой.
                BarIconButton(symbol: model.hideResolvedMail ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle",
                              tint: model.hideResolvedMail ? Color.accentColor : nil,
                              help: model.hideResolvedMail
                                ? String(localized: "Разобранные письма скрыты — показать (⇧⌘H)")
                                : String(localized: "Скрыть разобранные письма с таймлайна (⇧⌘H)")) {
                    withAnimation(HoverMotion.animation) { model.hideResolvedMail.toggle() }
                }
                BarIconButton(symbol: "calendar.badge.checkmark", help: String(localized: "Какие календари показывать")) {
                    SettingsWindow.show(model: model, tab: .calendars)
                }
                BarIconButton(symbol: "minus.magnifyingglass", help: String(localized: "Мельче (⌘−)")) {
                    model.zoom(by: 0.8)
                }
                BarIconButton(symbol: "plus.magnifyingglass", help: String(localized: "Крупнее (⌘=)")) {
                    model.zoom(by: 1.25)
                }
            }
            .glassBar(height: Self.barHeight)
        }
        .controlGlassGroup()
    }

    /// Строка дня ниже панели действий — и капсулы ниже.
    static let barHeight: CGFloat = 28
}

/// Кнопка-значок в стеклянной группе (`glassBar`): место для нажатия —
/// во всю высоту группы, под курсором — подсветка.
struct BarIconButton: View {
    let symbol: String
    var tint: Color?
    let help: String
    let action: () -> Void
    @ViewState private var hovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(tint ?? Color.primary)
                .frame(width: GlassBar.itemHeight, height: GlassBar.itemHeight)
                .modifier(GlassButtonSurface(hovered: hovered && isEnabled))
                .contentShape(Capsule())
        }
        .buttonStyle(ToolbarPressStyle())
        .keyboardFocusRing()
        .onHover { hovered = $0 }
        .labelHelp(help)
    }
}

/// Кнопка-слово в стеклянной группе — «Сегодня».
struct BarTextButton: View {
    let title: String
    let help: String
    let action: () -> Void
    @ViewState private var hovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.medium))
                .padding(.horizontal, Space.md)
                .frame(height: GlassBar.itemHeight)
                .modifier(GlassButtonSurface(hovered: hovered && isEnabled))
                .contentShape(Capsule())
        }
        .buttonStyle(ToolbarPressStyle())
        .keyboardFocusRing()
        .onHover { hovered = $0 }
        .help(help)
    }
}

struct AllDayChip: View {
    @EnvironmentObject private var model: AppModel
    let item: TimelineItem

    var body: some View {
        let done = model.status(of: item).isDone
        HStack(spacing: Space.xs) {
            // Напоминание на весь день отмечается тут же, кружком.
            if item.kind == .reminder {
                ReminderCheckbox(item: item, size: 12)
            } else {
                Image(systemName: "sun.max")
            }
            Text(item.title).strikethrough(done && item.kind == .reminder)
        }
            .font(.callout)
            .lineLimit(1)
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xxs)
            .background(Capsule().fill(item.swiftUIColor.opacity(Alpha.tint)))
            .overlay(Capsule().strokeBorder(model.selectedID == item.id ? Color.accentColor : .clear, lineWidth: 2))
            .opacity(done ? 0.5 : 1)
            .contentShape(Capsule())
            .help("\(item.title)\n\(Format.when(item))")
            .onTapGesture { model.selectTimelineItem(item) }
            .actsAsButton { model.selectTimelineItem(item) }
            .focusable()
            .keyboardFocusRing()
            .onKeyPress(.space) { model.selectTimelineItem(item); return .handled }
            .draggable(item.id)
    }
}

/// Даже если полосе тесно, все события можно прочесть и открыть из меню.
struct AllDayBand: View {
    @EnvironmentObject private var model: AppModel
    let items: [TimelineItem]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.sm) {
                chips
                Spacer(minLength: 0)
            }
            HStack(spacing: Space.xs) {
            ScrollView(.horizontal) {
                HStack(spacing: Space.sm) {
                    chips
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .scrollIndicators(.never)
            if !items.isEmpty {
                Menu {
                    ForEach(items) { item in Button(item.title) { model.selectTimelineItem(item) } }
                } label: { Label("\(items.count)", systemImage: "list.bullet") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden)
                    .labelHelp(String(localized: "События на весь день"))
                    .fixedSize()
            }
            }
        }
    }

    private var chips: some View {
        ForEach(items) { item in AllDayChip(item: item).fixedSize(horizontal: true, vertical: false) }
    }
}

/// Подложка блоков окна.
extension View {
    /// Взялся за пустое место — тянешь окно.
    func windowDragArea() -> some View {
        contentShape(Rectangle())
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents(true)
    }
}

/// Фон окна — «сияние»: панели полупрозрачные, чтобы его было видно.
/// Ключом, а не `@Entry`: макросы SwiftUI без Xcode недоступны.
private struct AuroraThemeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var auroraTheme: Bool {
        get { self[AuroraThemeKey.self] }
        set { self[AuroraThemeKey.self] = newValue }
    }
}

struct Panel: View {
    /// Одно скругление на все панели окна.
    static let radius = Radius.lg
    @Environment(\.auroraTheme) private var aurora

    var body: some View {
        // Liquid Glass на macOS 26+, прежняя подложка — на старых системах.
        if aurora { GlassPanelBackground(cornerRadius: Self.radius) } else { Color.clear }
    }
}

extension TimelineItem {
    var swiftUIColor: Color {
        guard let color else {
            switch kind {
            case .mail: return .accentColor
            case .event: return Palette.info
            case .reminder: return Palette.reminder
            }
        }
        return Color(red: color.red, green: color.green, blue: color.blue)
    }

    var symbol: String {
        switch kind {
        case .mail: return "envelope"
        case .event: return "calendar"
        case .reminder: return "bell"
        }
    }
}

enum Format {
    /// По-русски — заданный формат, на других языках — системный шаблон.
    private static func formatter(_ format: String, _ template: String) -> DateFormatter {
        AppLanguage.formatter(ru: format, template: template)
    }

    private static let day = formatter("EEEE, d MMMM", "EEEEdMMMM")
    private static let dayYear = formatter("EEEE, d MMMM yyyy", "EEEEdMMMMyyyy")
    private static let time = formatter("HH:mm", "HHmm")
    private static let short = formatter("d MMM, HH:mm", "dMMMHHmm")
    private static let weekdayTime = formatter("EE, HH:mm", "EEHHmm")
    private static let month = formatter("LLLL yyyy", "LLLLyyyy")
    private static let monthOnly = formatter("LLLL", "LLLL")

    static func dayTitle(_ date: Date) -> String {
        let sameYear = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
        let text = (sameYear ? day : dayYear).string(from: date)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    static func time(_ date: Date) -> String { time.string(from: date) }

    private static let shortDay = formatter("EE, d MMM", "EEdMMM")

    /// «Чт, 24 сент.» — над колонкой дня, где длинная дата не помещается.
    static func shortDayTitle(_ date: Date) -> String {
        let text = shortDay.string(from: date)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private static let dayMonth = formatter("d MMMM", "dMMMM")
    private static let dayOnly = formatter("d", "d")

    /// «21 – 27 сентября», «28 сентября – 4 октября».
    static func weekTitle(_ days: [Date]) -> String {
        guard let first = days.first, let last = days.last else { return "" }
        let sameMonth = Calendar.current.isDate(first, equalTo: last, toGranularity: .month)
        return "\((sameMonth ? dayOnly : dayMonth).string(from: first)) – \(dayMonth.string(from: last))"
    }

    /// «Сентябрь» — без года, для года целиком.
    static func monthName(_ date: Date) -> String {
        let text = monthOnly.string(from: date)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    static func month(_ date: Date) -> String {
        let text = month.string(from: date)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// «14:02», «вчера, 14:02», «пн, 14:02», «3 сент., 14:02».
    static func relative(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return time.string(from: date) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return String(localized: "вчера, ") + time.string(from: date)
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "завтра, ") + time.string(from: date)
        }
        if abs(date.timeIntervalSince(now)) < 6 * 86_400 { return weekdayTime.string(from: date) }
        return short.string(from: date)
    }

    static func range(_ start: Date, _ end: Date?) -> String {
        guard let end else { return time(start) }
        return "\(time(start))–\(time(end))"
    }

    /// Когда идёт встреча. Многодневная — с первым и последним днём:
    /// у отпуска на неделю «весь день» одного дня вводил бы в заблуждение.
    static func when(_ item: TimelineItem) -> String {
        let calendar = Calendar.current
        // Конец не включается: событие на весь день кончается в полночь следующего.
        let last = (item.end ?? item.time).addingTimeInterval(-1)
        let manyDays = last > item.time && !calendar.isDate(last, inSameDayAs: item.time)
        if item.isAllDay {
            let days = manyDays ? weekTitle([item.time, last]) : dayTitle(item.time)
            return String(localized: "\(days), весь день")
        }
        if manyDays, let end = item.end {
            return "\(short.string(from: item.time)) – \(short.string(from: end))"
        }
        return "\(dayTitle(item.time)), \(range(item.time, item.end))"
    }
}
