import SwiftUI
import TrudaybookCore

/// Кнопка верхней панели. Какие показывать и в каком порядке — в настройках
/// («Оформление → Кнопки панели»); «Создать» стоит отдельно, справа.
enum ToolbarButton: String, CaseIterable, Identifiable {
    // Действия над выбранным — на них же бросают письмо перетаскиванием.
    case archive, reply, replyAll, reschedule, decline
    // Остальное — только нажатием.
    case forward, meeting, openWindow, saveLetter, trash, priority, today, note

    var id: String { rawValue }

    /// Действие над элементом: у таких кнопок есть ещё и перетаскивание.
    var action: ItemAction? { ItemAction(rawValue: rawValue) }

    var title: String {
        if let action { return action.title }
        switch self {
        case .forward: return String(localized: "Переслать")
        case .meeting: return String(localized: "Встреча по письму")
        case .openWindow: return String(localized: "В окне")
        case .saveLetter: return String(localized: "Сохранить письмо")
        case .trash: return String(localized: "В корзину")
        case .priority: return String(localized: "Приоритет")
        case .today: return String(localized: "Сегодня")
        case .note: return String(localized: "Заметка")
        default: return rawValue
        }
    }

    var symbol: String {
        if let action { return action.symbol }
        switch self {
        case .forward: return ForwardButton.symbol
        case .meeting: return "calendar.badge.plus"
        case .openWindow: return "arrow.up.left.and.arrow.down.right"
        case .saveLetter: return "square.and.arrow.down"
        case .trash: return "trash"
        case .priority: return "flag"
        case .today: return "calendar.circle"
        case .note: return "note.text"
        default: return "questionmark"
        }
    }

    /// Как было до настройки — действия над выбранным и «Переслать».
    static let defaults: [ToolbarButton] = [.archive, .reply, .replyAll, .forward, .reschedule, .decline]

    static let orderKey = "toolbarOrder"
    static let hiddenKey = "toolbarHidden"

    /// Порядок из настроек; кнопки, которых тогда ещё не было, — в конце.
    static func savedOrder() -> [ToolbarButton] {
        let saved = (UserDefaults.standard.stringArray(forKey: orderKey) ?? []).compactMap(ToolbarButton.init(rawValue:))
        var base = saved.isEmpty ? defaults : saved
        // «Переслать» появилась позже — у настроенной панели встаёт за «Ответить всем».
        if !base.contains(.forward), let index = base.firstIndex(of: .replyAll) { base.insert(.forward, at: index + 1) }
        return base + allCases.filter { !base.contains($0) }
    }

    /// Скрытые; по умолчанию — всё, чего не было в панели раньше.
    static func savedHidden() -> Set<ToolbarButton> {
        guard let saved = UserDefaults.standard.stringArray(forKey: hiddenKey) else {
            return Set(allCases.filter { !defaults.contains($0) })
        }
        return Set(saved.compactMap(ToolbarButton.init(rawValue:)))
    }
}

extension AppModel {
    /// Кнопки панели — видимые, в выбранном порядке.
    var toolbarButtons: [ToolbarButton] {
        toolbarOrder.filter { !toolbarHidden.contains($0) }
    }

    func isShown(_ button: ToolbarButton) -> Bool { !toolbarHidden.contains(button) }

    func setShown(_ button: ToolbarButton, _ shown: Bool) {
        if shown { toolbarHidden.remove(button) } else { toolbarHidden.insert(button) }
    }

    func moveToolbarButtons(from source: IndexSet, to destination: Int) {
        toolbarOrder.move(fromOffsets: source, toOffset: destination)
    }

    func resetToolbar() {
        toolbarOrder = ToolbarButton.defaults + ToolbarButton.allCases.filter { !ToolbarButton.defaults.contains($0) }
        toolbarHidden = Set(ToolbarButton.allCases.filter { !ToolbarButton.defaults.contains($0) })
    }

    /// Выбранное письмо — для кнопок «про письмо».
    var selectedLetter: TimelineItem? {
        guard multiSelection.isEmpty, let item = selectedItem, item.kind == .mail else { return nil }
        return item
    }
}

// MARK: - Кнопки

/// Кнопка панели, которая не действие над элементом: нажатие, без
/// перетаскивания. Неприменимая к выбранному — бледная, с причиной.
struct ToolbarExtraButton: View {
    @EnvironmentObject private var model: AppModel
    let button: ToolbarButton
    var compact = true
    @ViewState private var isHovered = false

    var body: some View {
        if button == .priority {
            priorityMenu
        } else {
            Button(action: perform) {
                HoverLabel(title: button.title, symbol: button.symbol, expanded: !compact || isHovered)
                    .modifier(GlassButtonSurface(hovered: isHovered))
                    .contentShape(Rectangle())
            }
            .buttonStyle(ToolbarPressStyle())
            .keyboardFocusRing()
            .onHover { inside in withAnimation(HoverMotion.animation) { isHovered = inside } }
            .opacity(problem == nil ? 1 : 0.45)
            .help(problem ?? help)
        }
    }

    /// Приоритет — меню выбора у выбранного элемента.
    private var priorityMenu: some View {
        let current = model.selectedItem.map { model.priority(of: $0) } ?? .none
        return Menu {
            if let item = model.selectedItem, model.multiSelection.isEmpty {
                PriorityPicker(id: item.id, current: current)
            } else {
                Text("Сначала выберите письмо или событие")
            }
        } label: {
            HoverLabel(title: button.title, symbol: current == .none ? "flag" : current.symbol,
                       expanded: !compact || isHovered, tint: current == .none ? nil : current.color)
                .modifier(GlassButtonSurface(hovered: isHovered))
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { inside in withAnimation(HoverMotion.animation) { isHovered = inside } }
        .help(String(localized: "Приоритет выбранного: ⌘1 высокий, ⌘2 средний, ⌘3 низкий, ⌘0 снять"))
    }

    /// Почему кнопка сейчас ничего не сделает; `nil` — сделает.
    private var problem: String? {
        switch button {
        case .forward:
            if model.selectedItem.map(model.canForwardEvent) == true { return nil }
            return model.selectedLetter == nil ? String(localized: "Сначала выберите письмо или встречу") : nil
        case .meeting, .openWindow:
            return model.selectedLetter == nil ? String(localized: "Сначала выберите письмо") : nil
        case .saveLetter:
            if model.selectedLetter == nil { return String(localized: "Сначала выберите письмо") }
            return model.body == nil ? String(localized: "Письмо ещё загружается") : nil
        case .trash:
            return model.trashTargets.isEmpty ? String(localized: "Сначала выберите письмо") : nil
        default:
            return nil
        }
    }

    private var help: String {
        switch button {
        case .forward: String(localized: "Переслать выбранное письмо или встречу · ⇧⌘F")
        case .meeting: String(localized: "Назначить встречу с участниками выбранного письма")
        case .openWindow: String(localized: "Открыть выбранное письмо в отдельном окне · ⌥⌘O")
        case .saveLetter: String(localized: "Сохранить выбранное письмо файлом · ⇧⌘S")
        case .trash: String(localized: "Выбранные письма — в «Корзину» ящика · ⌫")
        case .today: String(localized: "К сегодняшнему дню · ⌘T")
        case .note: String(localized: "Заметка дня в окне · ⌘J")
        default: button.title
        }
    }

    private func perform() {
        guard problem == nil else { return }
        switch button {
        case .forward:
            if let item = model.selectedLetter {
                model.startForward(of: item)
            } else if let item = model.selectedItem, model.canForwardEvent(item) {
                model.forwardEventTarget = item
            }
        case .meeting: if let item = model.selectedLetter { model.startMeeting(with: item) }
        case .openWindow: if let item = model.selectedLetter { LetterWindow.show(item, model: model) }
        case .saveLetter:
            if let item = model.selectedLetter, let body = model.body { LetterFileButton.save(item, body) }
        case .trash: model.trash(model.trashTargets)
        case .today: model.showToday()
        case .note: NoteWindow.show(model: model)
        default: break
        }
    }
}

/// Общая кнопка создания во всех разделах. Действия раскрываются под шапкой.
struct CreateButton: View {
    @EnvironmentObject private var model: AppModel
    private static let actionSize = SectionCapsule.button
    private static let actionOrder: [Kind] = [.note, .phone, .reminder, .event, .mail]
    // Наведение не должно обновлять все списки, подписанные на AppModel.
    @ViewState private var expanded = false
    @ViewState private var hoveredKind: Kind?
    @ViewState private var hoverTask: Task<Void, Error>?
    @ViewState private var pulse = 0
    @FocusState private var keyboardFocused: Bool
    @ObservedObject private var keyboardInteraction = KeyboardInteraction.shared
    @Environment(\.controlActiveState) private var controlActiveState
    @ViewState private var keyboardKind: Kind?

    enum Kind: String, CaseIterable {
        case mail, event, reminder, phone, note
        var title: String {
            switch self {
            case .mail: String(localized: "Новое письмо")
            case .event: String(localized: "Новая встреча")
            case .reminder: String(localized: "Новое напоминание")
            case .phone: String(localized: "Новый звонок")
            case .note: String(localized: "Новая заметка")
            }
        }
        var symbol: String {
            switch self {
            case .mail: "envelope"
            case .event: "calendar.badge.plus"
            case .reminder: "bell.badge"
            case .phone: "phone"
            case .note: "note.text"
            }
        }
        var dragURL: URL { URL(string: "trudaybook://create/" + rawValue)! }
        static func from(_ url: NSURL) -> Kind? {
            guard url.scheme == "trudaybook", url.host == "create" else { return nil }
            return Kind(rawValue: url.lastPathComponent ?? "")
        }
    }

    private var defaultKind: Kind {
        switch model.section {
        case .home, .mail: .mail
        case .calendar: .event
        case .phone: .phone
        case .notes: .note
        }
    }

    var body: some View {
        HStack(spacing: Space.xs) {
            PlusButton(help: String(localized: "Создать — наведите для выбора") + " (⌃⌘N)", draggable: true, pulse: pulse) {
                pulse += 1
                perform(defaultKind)
            }
            .onHover(perform: hover)
            Menu {
                ForEach(Kind.allCases, id: \.self) { kind in
                    Button { perform(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                }
            } label: {
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                    .frame(width: Space.xxl)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .labelHelp(String(localized: "Показать варианты создания"))
            .fixedSize()
        }
        .fixedSize()
        .overlay(alignment: .topTrailing) {
            ZStack(alignment: .topTrailing) {
                if expanded {
                    // Свой контейнер масштабирует стекло вместе со значками.
                    choices.controlGlassGroup()
                        .transition(Motion.menuTransition(anchor: Self.menuAnchor))
                }
            }
            .offset(y: SectionCapsule.button + Space.sm)
            .animation(expanded ? Motion.menuOpen : Motion.quick, value: expanded)
        }
        .focusable()
        .focused($keyboardFocused)
        .focusEffectDisabled()
        .overlay(alignment: .trailing) {
            if keyboardFocused && keyboardKind == nil && keyboardInteraction.showsFocus && controlActiveState == .key {
                RoundedRectangle(cornerRadius: Radius.sm)
                    .strokeBorder(Palette.controlBorder, style: StrokeStyle(lineWidth: 2, dash: [3, 2]))
                    .frame(height: SectionCapsule.button)
                    .allowsHitTesting(false)
            }
        }
        .onKeyPress(.return) { perform(keyboardKind ?? defaultKind); return .handled }
        .onKeyPress(.space) { if expanded { perform(keyboardKind ?? defaultKind) } else { openKeyboardChoices() }; return .handled }
        .onKeyPress(.downArrow) { openKeyboardChoices(); return .handled }
        .onKeyPress(.leftArrow) { moveKeyboardChoice(-1); return .handled }
        .onKeyPress(.rightArrow) { moveKeyboardChoice(1); return .handled }
        .onKeyPress(.escape) { dismiss(); return .handled }
        .onChange(of: keyboardFocused) { _, focused in
            model.createKeyboardFocused = focused && (keyboardInteraction.showsFocus || expanded)
            // После ⌃⌘N курсор может быть далеко от кнопки, тогда выхода мыши не будет.
            if !focused && keyboardKind != nil { dismiss() }
        }
        .onChange(of: keyboardInteraction.showsFocus) { _, visible in
            if keyboardFocused { model.createKeyboardFocused = visible }
        }
        .onChange(of: model.createFocusRequest) { _, _ in
            keyboardFocused = true
            model.createKeyboardFocused = true
            openKeyboardChoices()
        }
        .onChange(of: model.selectedID) { _, _ in
            keyboardFocused = false
        }
        .onAppear {
            if model.options.demo, let preview = model.options.hoverAction, preview.hasPrefix("create") {
                DispatchQueue.main.async {
                    reveal()
                    if preview.hasPrefix("create-") { hoveredKind = Kind(rawValue: String(preview.dropFirst(7))) }
                }
            }
        }
        .contextMenu {
            ForEach(Kind.allCases, id: \.self) { kind in
                Button { perform(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
            }
        }
        .accessibilityAction(named: Text("Показать варианты создания")) {
            if expanded { dismiss() } else { reveal() }
        }
        .zIndex(10)
        .onDisappear { dismiss(); model.createKeyboardFocused = false }
    }

    /// Верхняя кромка под центром плюса. Справа от него остаётся стрелка меню.
    private static var menuAnchor: UnitPoint {
        let width = CGFloat(actionOrder.count) * (actionSize + Space.xxs) - Space.xxs + SectionCapsule.inset * 2
        let inset = SectionCapsule.button / 2 + Space.xs + Space.xxl
        return UnitPoint(x: 1 - inset / width, y: 0)
    }

    private var choices: some View {
        HStack(spacing: Space.xxs) {
            ForEach(Self.actionOrder, id: \.self) { kind in action(kind) }
        }
        .padding(SectionCapsule.inset)
        .fixedSize()
        .controlGlass(in: Capsule())
        .contentShape(Rectangle())
        .onHover(perform: hover)
        .overlay(alignment: .top) {
            if let kind = keyboardKind ?? hoveredKind {
                Text(kind.title).font(.caption).fixedSize()
                    .padding(.horizontal, Space.lg).padding(.vertical, Space.xs)
                    .controlGlass(in: Capsule())
                    .frame(maxWidth: .infinity, alignment: labelAlignment(kind))
                    .offset(y: SectionCapsule.height + Space.xs)
                    .allowsHitTesting(false)
            }
        }
    }

    private func labelAlignment(_ kind: Kind) -> Alignment {
        switch kind {
        case .note, .phone: .leading
        case .reminder: .center
        case .event, .mail: .trailing
        }
    }

    @ViewBuilder private func action(_ kind: Kind) -> some View {
        let icon = Image(systemName: kind.symbol)
            .font(.body.weight(.medium))
            .frame(width: Self.actionSize, height: Self.actionSize)
            .modifier(GlassButtonSurface(hovered: hoveredKind == kind || keyboardKind == kind))
            .overlay { if keyboardKind == kind { RoundedRectangle(cornerRadius: Radius.sm).strokeBorder(Palette.controlBorder, style: StrokeStyle(lineWidth: 2, dash: [3, 2])) } }
            .contentShape(Capsule())
            .onHover { inside in
                withAnimation(Motion.quick) {
                    if inside { hoveredKind = kind }
                    else if hoveredKind == kind { hoveredKind = nil }
                }
            }
        if kind == .event || kind == .reminder {
            icon.onTapGesture { perform(kind) }
                .actsAsButton(kind.title) { perform(kind) }
                .draggable(kind.dragURL) { NewItemDragPreview(title: kind.title, symbol: kind.symbol) }
                .focusable()
                .keyboardFocusRing()
                .onKeyPress(.return) { perform(kind); return .handled }
                .onKeyPress(.space) { perform(kind); return .handled }
                .help(kind.title)
        } else {
            Button { perform(kind) } label: { icon }
                .buttonStyle(ToolbarPressStyle())
                .labelHelp(kind.title)
        }
    }

    private func hover(_ inside: Bool) {
        hoverTask?.cancel()
        if inside {
            guard !expanded else { return }
            hoverTask = Task { @MainActor in
                try await Task.sleep(for: Motion.createDwell)
                pulse += 1
                try await Task.sleep(for: .seconds(Motion.pressDuration))
                reveal()
            }
        } else if expanded && keyboardKind == nil {
            // Оставляем время пересечь зазор между плюсом и панелью.
            hoverTask = Task { @MainActor in
                try await Task.sleep(for: .milliseconds(350))
                dismiss()
            }
        }
    }

    private func reveal() {
        hoverTask?.cancel()
        expanded = true
    }

    private func dismiss() {
        hoverTask?.cancel()
        keyboardKind = nil
        hoveredKind = nil
        expanded = false
    }

    private func openKeyboardChoices() {
        reveal()
        keyboardKind = defaultKind
    }

    private func moveKeyboardChoice(_ step: Int) {
        if keyboardKind == nil { openKeyboardChoices() }
        guard let current = keyboardKind, let index = Self.actionOrder.firstIndex(of: current) else { return }
        keyboardKind = Self.actionOrder[min(max(index + step, 0), Self.actionOrder.count - 1)]
    }

    private func perform(_ kind: Kind) {
        dismiss()
        keyboardFocused = false
        model.createKeyboardFocused = false
        model.create(kind)
    }
}

// MARK: - Настройки

/// «Кнопки панели»: какие показывать и в каком порядке.
struct ToolbarSettingsCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        // Свёрнута: настраивают её редко, а список длинный.
        CollapsibleSettingsCard(title: String(localized: "Кнопки панели"), icon: "rectangle.topthird.inset.filled",
                                summary: String(localized: "видно: \(model.toolbarButtons.count) из \(model.toolbarOrder.count)")) {
            List {
                ForEach(model.toolbarOrder) { button in
                    HStack(spacing: Space.md) {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                        Toggle(isOn: Binding(get: { model.isShown(button) }, set: { model.setShown(button, $0) })) {
                            EmptyView()
                        }
                        .toggleStyle(GlassCheckboxStyle())
                        Image(systemName: button.symbol).foregroundStyle(Palette.secondaryText).frame(width: 18)
                        Text(button.title)
                        Spacer()
                        if button.action != nil {
                            Text("можно бросить письмо").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, Space.xxs)
                }
                .onMove(perform: model.moveToolbarButtons)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .frame(height: CGFloat(model.toolbarOrder.count) * 30 + 8)
            HStack {
                SettingsHint(String(localized: "Галочка — кнопка в панели над таймлайном; перетащите строку, чтобы поменять порядок. «Создать» всегда справа."))
                Button("Как было") { model.resetToolbar() }
                    .controlSize(.small)
            }
        }
    }
}
