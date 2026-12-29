import SwiftUI
import AppKit
import Contacts
import TrudaybookCore
import TrudaybookMail

/// Окно настроек: слева разделы, справа настройки выбранного раздела. Одно на приложение, открывается ⌘,
/// кнопкой «Подключить почту» или кнопкой календарей.
@MainActor
enum SettingsWindow {
    enum Tab: String, CaseIterable, Identifiable {
        case general, capture, appearance, updates, mail, autoReply, notifications, calendars, notes, phone, ai, mcp, trunook
        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: String(localized: "Основные")
            case .notes: String(localized: "Заметки")
            case .mail: String(localized: "Почта")
            case .autoReply: String(localized: "Автоответ")
            case .calendars: String(localized: "Календари")
            case .notifications: String(localized: "Уведомления")
            case .capture: String(localized: "Захват текста")
            case .phone: String(localized: "Телефон")
            case .ai: String(localized: "ИИ")
            case .mcp: String(localized: "Интеграции MCP")
            case .trunook: "Trunook"
            case .appearance: String(localized: "Оформление")
            case .updates: String(localized: "Обновления")
            }
        }

        var icon: String {
            switch self {
            case .general: "gearshape.fill"
            case .notes: "note.text"
            case .mail: "envelope.fill"
            case .autoReply: "airplane"
            case .calendars: "calendar"
            case .notifications: "bell.badge.fill"
            case .capture: "text.viewfinder"
            case .phone: "phone.fill"
            case .ai: "sparkles"
            case .mcp: "link"
            case .trunook: "rectangle.topthird.inset.filled"
            case .appearance: "paintpalette.fill"
            case .updates: "arrow.down.circle.fill"
            }
        }
    }

    static let focusSearch = Notification.Name("Trudaybook.settingsSearch")

    /// Окно не растёт под содержимое, как раньше, а прокручивает его: разделы
    /// разной высоты, и прыгающее при каждом щелчке окно мешало.
    static let size = CGSize(width: 780, height: 640)

    private static var window: NSWindow?

    /// Открытое окно настроек — для отладочного снимка.
    static var current: NSWindow? { window?.isVisible == true ? window : nil }

    static func show(model: AppModel, tab: Tab? = nil) {
        // Повторное ⌘, сохраняет незавершённую форму и место в настройках.
        if tab == nil, let window, window.isVisible || window.isMiniaturized {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let window = self.window ?? makeWindow()
        let available = (window.screen ?? NSScreen.main)?.visibleFrame.size ?? size
        let titleBar = window.frame.height - window.contentLayoutRect.height
        // При замене contentViewController AppKit сжимает окно до размера
        // двух пустых прокруток. Меняем только вид, сохраняя рамку пользователя.
        // SwiftUI сам прибавит высоту заголовка к минимуму содержимого.
        let hosting = NSHostingView(rootView: SettingsView(initialTab: tab ?? .general)
            .environmentObject(TourWindow.owner(model))
            .glassControls()
            .frame(minWidth: min(size.width, available.width),
                   minHeight: max(0, min(560, available.height) - titleBar)))
        hosting.sizingOptions = .minSize
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        self.window = window
    }

    private static func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = String(localized: "Настройки")
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // Светлое или тёмное — как главное окно, по фону (`WindowAppearanceSetter`).
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var tab: SettingsWindow.Tab
    @ViewState private var settingsSearch = ""
    @FocusState private var settingsSearchFocused: Bool
    @ViewState private var settingsAnchor: String?

    init(initialTab: SettingsWindow.Tab) {
        _tab = ViewState(wrappedValue: initialTab)
    }

    static let sidebarWidth: CGFloat = 200

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().ignoresSafeArea()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.xxl) {
                        Text(tab.title)
                            .font(.app(.title, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                            .id("settings-top")
                        switch tab {
                        case .general: GeneralSettingsView()
                        case .notes: NoteSettingsView()
                        case .mail: AccountSettingsView()
                        case .autoReply: AutoReplySettingsView()
                        case .calendars: CalendarSettingsView()
                        case .notifications: NotificationSettingsView(notifier: model.notifier)
                        case .capture:
                            if let sources = CaptureSources.current { CaptureSettingsView(sources: sources) }
                        case .phone: PhoneSettingsView(phone: model.phone)
                        case .ai: AISettingsView(ai: model.ai)
                        case .mcp: MailMCPSettingsView()
                        case .trunook: TrunookSettingsView(bridge: model.trunook)
                        case .appearance: AppearanceSettingsView()
                        case .updates: UpdateSettingsView(updates: model.updates)
                        }
                    }
                    .padding(.horizontal, Space.page)
                    .padding(.top, Space.md)
                    .padding(.bottom, Space.page)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(height: 1).id("settings-bottom")
                }
                .scrollContentBackground(.hidden)
                .task(id: settingsAnchor) {
                    guard let target = settingsAnchor else { return }
                    try? await Task.sleep(for: .milliseconds(100))
                    guard !Task.isCancelled else { return }
                    if target == "settings-top" {
                        proxy.scrollTo(target, anchor: .top)
                    } else {
                        withAnimation(Motion.quick) { proxy.scrollTo(target, anchor: .top) }
                    }
                    settingsAnchor = nil
                }
                .task {
                    guard model.options.demo, let setting = model.options.settings else { return }
                    try? await Task.sleep(for: .milliseconds(300))
                    switch setting {
                    case "mail-reading": proxy.scrollTo("mail-reading", anchor: .top)
                    case "folders": proxy.scrollTo(String(localized: "Папки в списке писем"), anchor: .top)
                    case _ where setting.hasSuffix("-bottom"): proxy.scrollTo("settings-bottom", anchor: .bottom)
                    default: break
                    }
                }
            }
            .padding(.top, Space.hairline)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Тот же фон, что у главного окна, и карточки-стекло на нём.
        .background {
            AppBackgroundView()
                .background(WindowAppearanceSetter(appearance: model.windowAppearance))
        }
        .environment(\.auroraTheme, model.customBackground)
    }

    private var results: [SettingsResult] {
        SettingsResult.find(settingsSearch, hasAccounts: !model.accounts.isEmpty,
                            currentShortcut: CaptureSources.current?.shortcut)
    }

    private func select(_ result: SettingsResult) {
        settingsSearchFocused = false
        settingsSearch = ""
        tab = result.tab
        settingsAnchor = result.card ?? "settings-top"
        if model.options.demo && model.options.keyProbe != nil {
            DebugLog.write("проба настроек: \(tab.rawValue) / \(result.title)")
        }
    }

    private var sidebar: some View {
        VStack(spacing: Space.sm) {
            ListSearchField(text: $settingsSearch, focus: $settingsSearchFocused, prompt: "Поиск настроек") {
                if let first = results.first { select(first) }
            }
            .onExitCommand { settingsSearch = ""; settingsSearchFocused = false }
            .onReceive(NotificationCenter.default.publisher(for: SettingsWindow.focusSearch)) { _ in
                settingsSearchFocused = true
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    if settingsSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        group(String(localized: "Приложение"), [.general, .capture, .appearance, .updates])
                        group(String(localized: "Разделы"), [.mail, .autoReply, .notifications, .calendars, .notes, .phone])
                        group(String(localized: "Интеграции"), [.ai, .mcp, .trunook])
                    } else {
                        let found = results
                        if found.isEmpty {
                            Text("Ничего не нашлось").font(.app(.label)).foregroundStyle(Palette.secondaryText)
                                .padding(Space.md)
                        }
                        ForEach(found) { result in
                            Button { select(result) } label: {
                                VStack(alignment: .leading, spacing: Space.xxs) {
                                    Text(result.title).font(.app(.text, weight: .medium))
                                        .fixedSize(horizontal: false, vertical: true)
                                    if result.card != nil {
                                        Text(result.tab.title).font(.app(.label)).foregroundStyle(Palette.secondaryText)
                                    }
                                }
                                .padding(Space.md)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(result.id == found.first?.id ? Fill.accentSoft : .clear,
                                            in: RoundedRectangle(cornerRadius: Radius.md))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, Space.md)
            }
            .scrollIndicators(.visible)
        }
        .padding(.horizontal, Space.lg)
        .padding(.top, Space.md)
        .frame(width: Self.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(GlassPanelBackground(cornerRadius: 0).ignoresSafeArea())
    }

    @ViewBuilder private func group(_ name: String, _ items: [SettingsWindow.Tab]) -> some View {
        Text(name)
            .font(.app(.label, weight: .semibold))
            .foregroundStyle(Palette.secondaryText)
            .padding(.horizontal, Space.md)
            .padding(.top, Space.md)
            .padding(.bottom, Space.xs)
            .accessibilityAddTraits(.isHeader)
        ForEach(items) { item in
            Button { select(SettingsResult(tab: item, card: nil)) } label: {
                HStack(spacing: Space.md) {
                    Image(systemName: item.icon)
                        .font(.app(.label, weight: .medium))
                        .foregroundStyle(tab == item ? Color.accentColor : Palette.secondaryText)
                        .frame(width: Space.section, height: Space.section)
                    Text(item.title).font(.app(.body, weight: tab == item ? .semibold : .regular))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.xs)
                .background(Capsule().fill(tab == item ? Fill.accentSoft : .clear))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(tab == item ? .isSelected : [])
        }
    }
}

/// Почта начинается с ящиков, сюда же ведут подсказки подключения.
struct AccountSettingsView: View {
    @AppStorage("mailListDensity") private var mailDensity: MailListDensity = .normal
    @EnvironmentObject private var model: AppModel
    @ViewState private var adding = false

    private func swipeRow(_ title: String, systemImage: String, selection: Binding<SwipeAction>) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer(minLength: 12)
            GlassPicker("", selection: selection) {
                ForEach(SwipeAction.allCases) { action in
                    Label(action.title, systemImage: action.symbol).tag(action)
                }
            }
            .labelsHidden()
            .frame(maxWidth: 260)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            if model.accounts.isEmpty {
                SettingsCard(title: String(localized: "Подключить почту"), icon: "plus.circle") {
                    ConnectAccountForm()
                }
            } else {
                SettingsCard(title: String(localized: "Почтовые ящики"), icon: "tray.2") {
                    ForEach(Array(model.accounts.enumerated()), id: \.element.id) { index, account in
                        if index > 0 { Divider() }
                        AccountRow(account: account)
                    }
                    Divider()
                    HStack {
                        Button {
                            adding = true
                        } label: {
                            Label("Добавить ящик…", systemImage: "plus")
                        }
                        .disabled(adding)
                        Spacer()
                        if model.accounts.count > 1 {
                            Button("Обновить все") { model.refreshMail() }
                        }
                    }
                }
                if adding {
                    SettingsCard(title: String(localized: "Ещё один ящик"), icon: "plus.circle") {
                        ConnectAccountForm(onDone: { adding = false })
                    }
                }
            }
            SettingsSectionTitle(String(localized: "Просмотр и действия"))
            SettingsCard(title: String(localized: "Вид почты"), icon: "bubble.left.and.bubble.right") {
                Toggle("Почта как в мессенджере", isOn: $model.mailMessenger)
                    .toggleStyle(GlassSwitchStyle())
                SettingsHint(String(localized: "В разделе «Почта» каждая переписка занимает одну строку. Входящие сообщения видны слева, ваши ответы — справа."))
                if model.mailMessenger {
                    Toggle("Группировать письма по собеседникам", isOn: $model.groupMailByPerson)
                        .toggleStyle(GlassSwitchStyle())
                    SettingsHint(String(localized: "Письма с одного адреса и ваши ответы собраны в один чат независимо от темы. У каждого ящика свои чаты."))
                    ChatSignaturePicker()
                }
            }
            SettingsCard(title: String(localized: "Список писем"), icon: "tray.full") {
                HStack {
                    Text("Плотность списка")
                    Spacer(minLength: Space.sm)
                    CapsulePicker("Плотность списка", selection: $mailDensity, values: MailListDensity.allCases) { mode in Text(mode.title) }
                }
                Toggle("Разделы по датам: Сегодня, Вчера, дни недели, старше 7 и 30 дней", isOn: $model.groupByDate)
                    .toggleStyle(GlassSwitchStyle())
                    .frame(maxWidth: .infinity, alignment: .leading)
                SettingsHint(String(localized: "Во Входящих, в других папках и в найденном. Разделы сворачиваются щелчком по заголовку."))
                Divider()
                Toggle("Группировать диалоги в обычном списке писем", isOn: $model.groupThreads)
                    .toggleStyle(GlassSwitchStyle())
                    .frame(maxWidth: .infinity, alignment: .leading)
                SettingsHint(String(localized: "Ответы собираются под самым свежим письмом переписки; стрелка слева раскрывает весь диалог."))
                Divider()
                Toggle("Отмечать «Мне» и «Копия»", isOn: $model.showRecipientMarks)
                    .toggleStyle(GlassSwitchStyle())
                    .frame(maxWidth: .infinity, alignment: .leading)
                SettingsHint(String(localized: "Метки показывают адресацию: «Мне», «Только мне» или «Копия»."))
            }
            SettingsCard(title: String(localized: "Счётчики папок"), icon: "folder") {
                CapsulePicker("Счётчики папок", selection: $model.mailFolderCountMode, values: MailFolderCountMode.allCases) { mode in
                    switch mode {
                    case .unread: Text("Непрочитанные")
                    case .total: Text("Все письма")
                    }
                }
            }
            SettingsCard(title: String(localized: "Прочитанность писем"), icon: "envelope.open") {
                CapsulePicker("Режим прочтения", selection: $model.mailReadMode,
                              values: [MailReadMode.selection, .manual, .delay], axis: .vertical) { value in
                    switch value {
                    case .selection: Text("При выборе письма")
                    case .manual: Text("Вручную по значку конверта")
                    case .delay: Text("Помечать элементы как прочтенные при просмотре в области чтения")
                    }
                }
                if model.mailReadMode == .delay {
                    HStack {
                        Text("Через")
                        TextField("Секунды", value: $model.mailReadDelay, format: .number)
                            .textFieldStyle(GlassTextFieldStyle()).frame(width: 64)
                        Text("секунд")
                        Stepper("Секунды", value: $model.mailReadDelay, in: 1...3600).labelsHidden()
                    }
                }
                SettingsHint(String(localized: "Щелчок по конверту переключает прочитанность в любом режиме."))
            }
            .id("mail-reading")
            SettingsCard(title: String(localized: "Свайпы в списке писем"), icon: "hand.draw") {
                swipeRow(String(localized: "Свайп влево"), systemImage: "arrow.left", selection: $model.swipeLeft)
                Divider()
                swipeRow(String(localized: "Свайп вправо"), systemImage: "arrow.right", selection: $model.swipeRight)
                SettingsHint(String(localized: "Двумя пальцами по трекпаду по строке письма. Короткий свайп показывает кнопку, длинный — сразу выполняет. Повторный свайп приоритета снимает его."))
            }
            if !model.accounts.isEmpty {
                SettingsSectionTitle(String(localized: "Отправка и папки"))
                SettingsCard(title: String(localized: "Новые письма и ответы"), icon: "square.and.pencil") {
                    if model.accounts.count > 1 {
                        HStack {
                            Text("Новые письма — с ящика")
                            Spacer()
                            GlassPicker("", selection: Binding(get: { model.newMailAccountID }, set: { model.defaultAccountID = $0 })) {
                                ForEach(model.accounts) { Text($0.email).tag(Optional($0.id)) }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    Toggle("Добавлять подпись и в ответы", isOn: $model.signatureInReplies)
                        .toggleStyle(GlassSwitchStyle())
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack {
                        Text("Новое письмо")
                        Spacer()
                        CapsulePicker("", selection: $model.composeInWindow, values: [false, true]) { value in
                            if value {
                                Text("В отдельном окне")
                            } else {
                                Text("В панели справа")
                            }
                        }
                        .fixedSize()
                    }
                    SettingsHint(String(localized: "Письма всех ящиков — на одном таймлайне. Ответ уходит с того ящика, куда пришло письмо."))
                }
                FolderOrderCard()
                SettingsCard(title: String(localized: "Кнопка «В архив»"), icon: "archivebox") {
                    ForEach(Array(model.accounts.enumerated()), id: \.element.id) { index, account in
                        if index > 0 { Divider() }
                        ArchiveFolderPicker(account: account)
                    }
                    SettingsHint(String(localized: "Куда переносить письмо кнопкой «В архив» (E) и перетаскиванием. Эта же папка открывается вкладкой «Архив». «Автоматически» — папка с отметкой архива на сервере или «Архив» / «Archive»."))
                }
            }
            SettingsSectionTitle(String(localized: "Системные настройки"))
            SettingsCard(title: String(localized: "Почта по умолчанию"), icon: "envelope.open") {
                DefaultAppRow(role: .mail)
            }
        }
    }
}

/// Папка архива одного ящика: «Автоматически» или любая папка ящика.
private struct ArchiveFolderPicker: View {
    @EnvironmentObject private var model: AppModel
    let account: MailAccount
    @ViewState private var folders: [MailFolder] = []

    var body: some View {
        HStack {
            Label(account.email, systemImage: "envelope")
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 12)
            GlassPicker("", selection: Binding(
                get: { account.archiveFolder },
                set: { value in Task { await model.setArchiveFolder(value, for: account.id) } }
            )) {
                Text("Автоматически").tag(String?.none)
                Divider()
                // Входящие и Отправленные архивом не бывают.
                ForEach(folders.filter { $0.role != .inbox && $0.role != .sent }) { folder in
                    Text(folder.path).tag(Optional(folder.id))
                }
            }
            .labelsHidden()
            .frame(maxWidth: 300)
        }
        .task(id: account.archiveFolder) { folders = await model.folders(ofAccount: account.id) }
    }
}

/// Порядок папок в списке писем и какие из них — вкладками.
private struct FolderOrderCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        SettingsCard(title: String(localized: "Папки в списке писем"), icon: "folder") {
            let folders = model.orderedFolders
            if folders.isEmpty {
                Text("Папки появятся после первой синхронизации").foregroundStyle(Palette.secondaryText).font(.callout)
            } else {
                List {
                    ForEach(folders) { folder in
                        HStack(spacing: Space.md) {
                            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                            Toggle(isOn: Binding(get: { model.isTab(folder) }, set: { model.setTab(folder, $0) })) {
                                EmptyView()
                            }
                            .toggleStyle(GlassCheckboxStyle())
                            .help("Показывать вкладкой; остальные — в меню «Ещё»")
                            Image(systemName: icon(folder.role)).foregroundStyle(Palette.secondaryText).frame(width: 16)
                            Text(folder.path).lineLimit(1)
                            Spacer()
                            if let box = folder.accountName {
                                Text(box).font(.caption).foregroundStyle(Palette.secondaryText).lineLimit(1)
                            }
                        }
                        .padding(.vertical, Space.xxs)
                    }
                    .onMove(perform: model.moveFolders)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .frame(height: min(CGFloat(folders.count) * 30 + 8, 330))
                HStack {
                    SettingsHint(String(localized: "Перетащите строку, чтобы поменять порядок. Галочка — папка вкладкой над списком писем, без галочки — в меню «Ещё»."))
                    Button("Как было") { model.resetFolderOrder() }
                        .controlSize(.small)
                }
            }
        }
    }

    private func icon(_ role: MailFolder.Role) -> String {
        switch role {
        case .inbox: "tray"
        case .sent: "paperplane"
        case .archive: "archivebox"
        case .drafts: "doc"
        case .trash: "trash"
        case .junk: "xmark.bin"
        case .other: "folder"
        }
    }
}

/// Какие календари и списки напоминаний показывать на таймлайне
/// и куда по умолчанию попадают новые.
struct CalendarSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            if let problem = model.accessProblem, !model.options.demo {
                InlineNotice(String(localized: "\(problem). Разрешите доступ: Системные настройки → Конфиденциальность и безопасность."))
                    .font(.callout)
            }
            SettingsCard(title: String(localized: "Календари на таймлайне"), icon: "calendar") {
                CalendarCheckboxes(kind: .events)
                SettingsHint(String(localized: "Кружок с цветом — сменить цвет календаря. Только в Trudaybook: в самом календаре и у других людей цвет прежний."))
            }
            SettingsCard(title: String(localized: "Напоминания на таймлайне"), icon: "checklist") {
                CalendarCheckboxes(kind: .reminders)
            }
            SettingsHint(String(localized: "«Напрямую» — ящик Exchange, подключённый в Trudaybook. «Через macOS» — учётные записи из Системных настроек → Учётные записи интернета. Новые календари, добавленные в системе, появятся сами."))
            SettingsCard(title: String(localized: "Новые встречи и напоминания"), icon: "star") {
                defaultRow(String(localized: "Новые встречи"), selection: Binding(get: { model.newEventCalendarID },
                                                               set: { model.defaultCalendarID = $0 }),
                           choices: model.eventCalendars)
                Divider()
                defaultRow(String(localized: "Новые напоминания"), selection: Binding(get: { model.newReminderListID },
                                                                   set: { model.defaultReminderListID = $0 }),
                           choices: model.reminderLists)
                Divider()
                HStack {
                    Text("Длительность новой встречи")
                    Spacer(minLength: 12)
                    GlassPicker("", selection: $model.newEventMinutes) {
                        ForEach([15, 30, 45, 60, 90, 120], id: \.self) { minutes in
                            Text(minutes < 60 ? String(localized: "\(minutes) мин") : minutes == 60 ? String(localized: "1 час") : minutes == 90 ? String(localized: "1,5 часа") : String(localized: "2 часа"))
                                .tag(minutes)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 160)
                }
                SettingsHint(String(localized: "Подставляются первыми, когда создаёте встречу или напоминание; в самом окне создания можно выбрать другой. Встречу можно создать и на самом календаре: перетащите «+» на нужное время или зажмите мышь на пустом месте."))
            }
            SettingsSectionTitle(String(localized: "Отображение"))
            TimelineSettingsCard()
            MenuBarSettingsCard()
            WeatherSettingsCard(weather: model.directWeather)
            SettingsSectionTitle(String(localized: "Видеовстречи"))
            AutoJoinSettingsCard()
            SettingsCard(title: String(localized: "Телемост"), icon: "video") {
                TelemostConnectionView(service: model.telemost)
            }
            OwnMeetingLinksCard()
            SettingsSectionTitle(String(localized: "Системные настройки"))
            SettingsCard(title: String(localized: "Календарь по умолчанию"), icon: "calendar.badge.checkmark") {
                DefaultAppRow(role: .calendar)
            }
        }
        .onAppear { model.loadCalendarSources() }
    }

    /// Строка «подпись — список»: список справа, подпись всегда видна.
    private func defaultRow(_ title: String, selection: Binding<String?>, choices: [CalendarSourceInfo]) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            GlassPicker("", selection: selection) {
                ForEach(choices) { CalendarChoiceLabel(source: $0).tag(Optional($0.id)) }
            }
            .labelsHidden()
            .frame(maxWidth: 360)
        }
    }
}

/// Календари и списки напоминаний галочками по учётным записям: какие
/// показывать; у календаря встреч кружок — меню цвета (только в Trudaybook).
/// Одни и те же — в настройках и в панели раздела «Календарь».
struct CalendarCheckboxes: View {
    @EnvironmentObject private var model: AppModel
    let kind: CalendarSourceInfo.Kind

    private func grouped(_ kind: CalendarSourceInfo.Kind) -> [(group: String, items: [CalendarSourceInfo])] {
        let items = model.calendarSources.filter { $0.kind == kind }
        // Порядок учётных записей: свои напрямую, iCloud, Exchange через macOS, остальное.
        func rank(_ group: String) -> Int {
            if group.hasPrefix("Exchange напрямую") { return 0 }
            if group == "iCloud" { return 1 }
            if group.hasPrefix("Exchange через macOS · учётная") { return 2 }
            if group.hasPrefix("Exchange через macOS") { return 3 }
            if group == "На этом Mac" { return 5 }
            return 4
        }
        return Dictionary(grouping: items, by: \.group)
            .map { ($0.key, $0.value.sorted { $0.title < $1.title }) }
            .sorted { (rank($0.group), $0.group) < (rank($1.group), $1.group) }
    }

    var body: some View {
        let groups = grouped(kind)
        if groups.isEmpty {
            Text("Нет доступных").foregroundStyle(Palette.secondaryText).font(.callout)
        }
        ForEach(Array(groups.enumerated()), id: \.element.group) { index, group in
            if index > 0 { Divider() }
            VStack(alignment: .leading, spacing: Space.xs) {
                Label(group.items.first?.displayGroup ?? group.group, systemImage: group.items.first?.groupSymbol ?? "calendar")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.secondaryText)
                ForEach(group.items) { source in
                    Toggle(isOn: Binding(
                        get: { !model.hiddenCalendars.contains(source.id) },
                        set: { model.setCalendar(source.id, visible: $0) }
                    )) {
                        HStack(spacing: Space.sm) {
                            // Кружок встреч — меню цвета всего календаря.
                            if kind == .events {
                                Menu {
                                    CalendarColorChoices(calendarID: source.id)
                                } label: {
                                    Image(nsImage: EventPalette.swatch(source.color ?? RGB(0.0, 0.48, 1.0), size: 11))
                                }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.visible)
                                .fixedSize()
                                .labelHelp(String(localized: "Цвет календаря — только в Trudaybook"))
                            } else {
                                Circle()
                                    .fill(source.color.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? .accentColor)
                                    .frame(width: 9, height: 9)
                            }
                            Text(source.title)
                        }
                    }
                    .toggleStyle(GlassCheckboxStyle())
                }
            }
        }
    }
}

struct GeneralSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            SettingsCard(title: String(localized: "Главный экран"), icon: "house") {
                CapsulePicker("", selection: $model.dashboardHome, values: [true, false]) { value in
                    switch value {
                    case true: Text("Сегодня")
                    case false: Text("Таймлайн дня")
                    }
                }
                .disabled(model.draft != nil)
                .help(model.draft == nil ? String(localized: "Главный экран")
                      : String(localized: "Сохраните или завершите письмо перед сменой главного экрана"))
                Toggle("Показывать совет дня в «Сегодня»", isOn: $model.todayGuide.tipsEnabled)
                    .toggleStyle(GlassSwitchStyle())
            }
            SettingsCard(title: String(localized: "Язык"), icon: "globe") {
                HStack {
                    Text("Язык приложения")
                    Spacer(minLength: 12)
                    GlassPicker("", selection: $model.appLanguage) {
                        Text("Как в системе").tag(AppModel.systemLanguage)
                        // Названия языков — на самих языках: так их найдут.
                        Text(verbatim: "Русский").tag("ru")
                        Text(verbatim: "English").tag("en")
                        Text(verbatim: "中文（简体）").tag("zh-Hans")
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                }
                if model.appLanguage != model.launchLanguage {
                    HStack {
                        SettingsHint(String(localized: "Язык сменится после перезапуска."))
                        Button("Перезапустить") { model.relaunch() }
                    }
                }
            }
            SettingsCard(title: String(localized: "Обучение"), icon: "graduationcap") {
                HStack {
                    Text("Попробуйте поиск, чаты и захват текста на тестовых данных.")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Button("Пройти обучение") { TourWindow.show(main: model) }
                }
            }
            SettingsCard(title: String(localized: "Сочетания клавиш"), icon: "keyboard") {
                HStack {
                    Text("Найти или создать")
                    Spacer()
                    Text(verbatim: "⌘O").foregroundStyle(Palette.secondaryText)
                }
                Divider()
                HStack {
                    Button("Настроить захват текста…") { SettingsWindow.show(model: model, tab: .capture) }
                    Spacer()
                    if let sources = CaptureSources.current {
                        Text(verbatim: sources.shortcut.combo.display).foregroundStyle(Palette.secondaryText)
                    }
                }
                HStack {
                    Button("Все сочетания клавиш…") { ShortcutsWindow.show() }
                    Spacer()
                    Text(verbatim: "⌘/").foregroundStyle(Palette.secondaryText)
                }
            }
        }
    }
}

struct AppearanceSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("interfaceTextSize") private var interfaceSize: InterfaceTextSize = .standard

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            SettingsCard(title: String(localized: "Размер интерфейса"), icon: "textformat.size") {
                CapsulePicker("Размер интерфейса", selection: $interfaceSize, values: InterfaceTextSize.allCases) { Text($0.title) }
                SettingsHint(String(localized: "Шрифт интерфейса и списка увеличивается. Плотность почты настраивается отдельно."))
            }
            SettingsCard(title: String(localized: "Фон приложения"), icon: "photo.on.rectangle") {
                CapsulePicker("", selection: $model.background, values: AppBackground.allCases) { Text($0.shortTitle).help($0.title) }
                .frame(maxWidth: .infinity)
                details
                if model.background == .sky {
                    SkyWeatherPrompt(weather: model.directWeather)
                    Toggle("Времена года: осенью листопад, зимой иней на стекле, весной цветущие деревья, летом цветы", isOn: $model.skySeasons)
                        .toggleStyle(GlassSwitchStyle())
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if model.skySeasons {
                        GlassPicker("Сезон", selection: $model.skySeasonChoice) {
                            Text("По календарю (сейчас — \(model.currentSeasonTitle(auto: true)))").tag(SkyScene.Season?.none)
                            ForEach(SkyScene.Season.allCases, id: \.self) { season in
                                Text(season.title).tag(Optional(season))
                            }
                        }
                        .frame(maxWidth: 360, alignment: .leading)
                    }
                }
                if model.background == .aurora || model.background == .sky {
                    Toggle(model.background == .sky ? String(localized: "Облака плывут, идёт дождь и снег") : String(localized: "Пятна света плывут"),
                           isOn: $model.themeAnimated)
                        .toggleStyle(GlassSwitchStyle())
                        .frame(maxWidth: .infinity, alignment: .leading)
                    SettingsHint(String(localized: "Выключено — фон замирает на одном кадре и не тратит процессор. Касается и этого окна. При «Уменьшить движение» в Универсальном доступе фон стоит всегда."))
                }
                SettingsHint(String(localized: "Панели — стекло (Liquid Glass): фон просвечивает сквозь них. Окно само становится светлым или тёмным — по яркости фона."))
            }
            WidgetSettingsCard()
            // Свёрнута и в самом низу: настраивают редко, список длинный.
            ToolbarSettingsCard()
        }
    }

    /// «Сейчас: день, дождь».
    private var skyNow: String {
        let scene = model.skyScene
        let time = switch scene.daylight {
        case ..<0.15: String(localized: "ночь")
        case ..<0.85: scene.twilight > 0 && scene.sun.map({ $0.x < 0.5 }) == true ? String(localized: "рассвет") : String(localized: "сумерки")
        default: String(localized: "день")
        }
        let weather = model.weekWeather.flatMap { $0.isFresh(at: model.now) ? $0 : nil } == nil && model.options.skyWeather == nil
            ? String(localized: "погоды нет")
            : WeekWeather.title(SkyRules.code(for: scene.weather)).lowercased()
        return String(localized: "Сейчас: \(time), \(weather)")
    }

    @ViewBuilder
    private var details: some View {
        switch model.background {
        case .system:
            SettingsHint(String(localized: "Цвет окна как у системы — светлый или тёмный по настройке macOS."))
        case .sky:
            SettingsHint(skyNow)
            SettingsHint(String(localized: "Ночью — тёмное окно, луна и звёзды; днём — светлое и солнце. Облака, дождь, снег, туман и гроза — по погоде из Trunook или Open-Meteo; без погоды — только время суток."))
        case .aurora:
            SettingsHint(String(localized: "Тёмное окно с плывущими пятнами света — как настройки и знакомство в Trunook."))
        case .color:
            HStack(spacing: Space.lg) {
                ColorPicker("Цвет", selection: colorBinding(\.backgroundColor1), supportsOpacity: false)
                ForEach(GradientPreset.all) { preset in
                    swatch(preset.from.color, selected: model.backgroundColor1 == preset.from) {
                        model.backgroundColor1 = preset.from
                    }
                    .help(preset.name)
                }
            }
        case .gradient:
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.md), count: 5), spacing: Space.md) {
                ForEach(GradientPreset.all) { preset in
                    Button { model.applyGradient(preset) } label: {
                        VStack(spacing: Space.xs) {
                            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                .fill(LinearGradient(colors: [preset.from.color, preset.to.color],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(height: 44)
                                .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                    .strokeBorder(isCurrent(preset) ? Color.accentColor : Fill.stroke,
                                                  lineWidth: isCurrent(preset) ? 2 : 1))
                            Text(preset.name).font(.caption)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: Space.xl) {
                ColorPicker("Первый цвет", selection: colorBinding(\.backgroundColor1), supportsOpacity: false)
                ColorPicker("Второй цвет", selection: colorBinding(\.backgroundColor2), supportsOpacity: false)
            }
        case .image:
            // Готовые текстуры — спокойные, под ними текст читается.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.md), count: 4), spacing: Space.md) {
                ForEach(BackgroundTexture.all) { texture in
                    let current = model.backgroundImageName == texture.settingName
                    Button { model.applyTexture(texture) } label: {
                        VStack(spacing: Space.xs) {
                            ZStack {
                                Fill.subtle
                                if let thumbnail = texture.thumbnail {
                                    Image(nsImage: thumbnail).resizable().scaledToFill()
                                }
                            }
                            .frame(height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                                .strokeBorder(current ? Color.accentColor : Fill.stroke,
                                              lineWidth: current ? 2 : 1))
                            Text(texture.name).font(.caption)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: Space.xl) {
                let custom = model.backgroundImage != nil && BackgroundTexture.named(model.backgroundImageName) == nil
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Fill.subtle)
                    if custom, let image = model.backgroundImage {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo").foregroundStyle(Palette.secondaryText)
                    }
                }
                .frame(width: 120, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(custom ? Color.accentColor : .clear, lineWidth: 2))
                VStack(alignment: .leading, spacing: Space.sm) {
                    Button(custom ? String(localized: "Другая своя картинка…") : String(localized: "Своя картинка…")) {
                        model.chooseBackgroundImage()
                    }
                    HStack {
                        Text("Затемнение")
                        Slider(value: $model.backgroundDim, in: 0...0.7)
                            .frame(width: 160)
                    }
                    .font(.callout)
                }
            }
            SettingsHint(String(localized: "Картинка копируется в папку Trudaybook (уменьшенной); исходный файл можно удалить или переместить. Доступа к нему приложение не сохраняет."))
        }
    }

    private func isCurrent(_ preset: GradientPreset) -> Bool {
        model.backgroundColor1 == preset.from && model.backgroundColor2 == preset.to
    }

    private func colorBinding(_ key: ReferenceWritableKeyPath<AppModel, RGB>) -> Binding<Color> {
        Binding(get: { model[keyPath: key].color }, set: { model[keyPath: key] = RGB($0) })
    }

    private func swatch(_ color: Color, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle()
                .fill(color)
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(selected ? Color.accentColor : Fill.strong, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
    }
}

/// Ящик в списке: адрес, серверы, состояние, «Обновить» и «Отключить».
private struct AccountRow: View {
    @EnvironmentObject private var model: AppModel
    let account: MailAccount
    @ViewState private var confirmDisconnect = false
    /// Смена пароля: развёрнуто ли поле и что набрано.
    @ViewState private var changingPassword = false
    @ViewState private var newPassword = ""
    @ViewState private var checkingPassword = false
    @ViewState private var passwordError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline) {
                Label(account.email, systemImage: "envelope.circle.fill")
                    .font(.headline)
                Spacer()
                Button("Обновить") { model.refreshMail(account.id) }
                    .controlSize(.small)
                    .disabled(model.syncStatuses[account.id]?.isSyncing == true)
                // Пароль сменили на сервере — вводим новый здесь же: повторное
                // подключение ящика задумано под это, но найти его нельзя.
                Button("Сменить пароль…") {
                    withAnimation(Motion.quick) { changingPassword.toggle() }
                    if !changingPassword { closePasswordForm() }
                }
                .controlSize(.small)
                Button("Отключить…", role: .destructive) { confirmDisconnect = true }
                    .controlSize(.small)
            }
            Text(account.serverSummary)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
                .lineLimit(1)
                .truncationMode(.middle)
            SyncStatusText(status: model.syncStatuses[account.id])
                .font(.callout)
                .foregroundStyle(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if changingPassword { passwordForm }
            SignatureEditor(accountID: account.id)
        }
        .padding(Space.xl)
        .confirmationDialog("Отключить \(account.email)?", isPresented: $confirmDisconnect) {
            Button("Отключить", role: .destructive) {
                Task { await model.disconnect(account.id) }
            }
        } message: {
            Text("Пароль удалится из Связки ключей, а скачанные письма — с этого Mac. На сервере ничего не изменится.")
        }
    }

    /// Поле нового пароля: проверяется входом на сервер, сохраняется
    /// в Связку ключей; ящик перезапускается с ним (`AppModel.connect`
    /// заменяет ящик с тем же адресом — письма и отметки остаются).
    private var passwordForm: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                SecureField(String(localized: "Новый пароль"), text: $newPassword)
                    .textFieldStyle(GlassTextFieldStyle())
                    .disabled(checkingPassword)
                    .onSubmit(savePassword)
                if checkingPassword {
                    ProgressView().controlSize(.small)
                } else {
                    Button(String(localized: "Проверить и сохранить"), action: savePassword)
                        .disabled(newPassword.isEmpty)
                    Button("Отмена", action: closePasswordForm)
                }
            }
            .controlSize(.small)
            if let passwordError {
                InlineNotice(passwordError).font(.callout)
            }
            SettingsHint(String(localized: "Пароль проверяется на сервере и сохраняется в Связке ключей — письма и отметки остаются. Поле не показывает набранное; ошибка входа — значит, пароль не подошёл."))
        }
    }

    private func savePassword() {
        guard !newPassword.isEmpty, !checkingPassword else { return }
        checkingPassword = true
        passwordError = nil
        Task {
            do {
                try await model.connect(account, password: newPassword)
                closePasswordForm()
            } catch {
                passwordError = MailAccounts.describe(error)
            }
            checkingPassword = false
        }
    }

    private func closePasswordForm() {
        changingPassword = false
        newPassword = ""
        passwordError = nil
    }
}

struct SyncStatusText: View {
    let status: MailSyncStatus?

    var body: some View {
        if let status {
            if status.isSyncing {
                HStack(spacing: Space.sm) {
                    ProgressView().controlSize(.small)
                    Text("обновляю…")
                }
            } else if let error = status.error {
                InlineNotice(error)
            } else if let last = status.lastSync {
                Text("обновлено в \(Format.time(last))")
            } else {
                Text("ещё не обновлялось")
            }
        } else {
            Text("—")
        }
    }
}

private struct ConnectAccountForm: View {
    @EnvironmentObject private var model: AppModel
    /// Когда ящик уже есть: закрыть форму после подключения или по «Отмене».
    var onDone: (() -> Void)?
    @ViewState private var preset: MailPreset = .iCloud
    @ViewState private var email = ""
    @ViewState private var name = ""
    @ViewState private var password = ""
    @ViewState private var manual = false
    @ViewState private var imapHost = ""
    @ViewState private var imapPort = "993"
    @ViewState private var imapUser = ""
    @ViewState private var smtpHost = ""
    @ViewState private var smtpPort = ""
    @ViewState private var smtpTLS = false
    @ViewState private var smtpUser = ""
    /// Exchange: сервер и имя входа, если оно не совпадает с адресом.
    @ViewState private var exchangeServer = ""
    @ViewState private var exchangeLogin = ""
    @ViewState private var checking = false
    @ViewState private var error: String?
    @ViewState private var attempt: Task<Void, Never>?
    /// Откуда подставлен адрес — показывается под полем.
    @ViewState private var autofillNote: String?

    /// Настройки, которые уйдут на проверку: из готовых или поправленные руками.
    private var candidate: MailAccount {
        let address = email.trimmingCharacters(in: .whitespaces)
        if preset == .exchange {
            return MailAccount.exchange(email: address, name: name, server: exchangeServer, login: exchangeLogin)
                ?? preset.account(email: address, name: name)
        }
        var account = preset.account(email: address, name: name)
        guard manual else { return account }
        account.imapHost = imapHost
        account.imapPort = Int(imapPort) ?? 993
        account.imapUser = imapUser
        account.smtpHost = smtpHost
        account.smtpPort = Int(smtpPort) ?? 587
        account.smtpSecurity = smtpTLS ? .tls : .startTLS
        account.smtpUser = smtpUser
        return account
    }

    private var canConnect: Bool {
        let serverReady = preset != .exchange
            || MailAccount.exchange(email: email, name: name, server: exchangeServer, login: exchangeLogin) != nil
        return email.contains("@") && serverReady && !MailPreset.cleanPassword(password).isEmpty && !checking
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            if onDone == nil {
                Text("Пока ящик не подключён, на таймлайне тестовые письма.")
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
            }

            CapsulePicker("Сервис", selection: $preset, values: MailPreset.allCases) { Text($0.title) }
            .frame(maxWidth: .infinity)

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.lg, verticalSpacing: Space.md) {
                GridRow {
                    Text("Адрес").foregroundStyle(Palette.secondaryText)
                    TextField("name@icloud.com", text: $email)
                        .onSubmit { if preset == .custom { preset = MailPreset.guess(for: email) } }
                }
                GridRow {
                    Text("Имя").foregroundStyle(Palette.secondaryText)
                    TextField("как подписывать письма", text: $name)
                }
                if preset == .exchange {
                    GridRow {
                        Text("Сервер").foregroundStyle(Palette.secondaryText)
                        TextField("post.company.ru", text: $exchangeServer)
                    }
                    GridRow {
                        Text("Логин").foregroundStyle(Palette.secondaryText)
                        TextField("как адрес или ДОМЕН\\имя", text: $exchangeLogin)
                    }
                }
                GridRow {
                    Text("Пароль").foregroundStyle(Palette.secondaryText)
                    SecureField(preset == .exchange ? String(localized: "пароль учётной записи") : String(localized: "пароль приложения"), text: $password)
                }
            }
            .textFieldStyle(GlassTextFieldStyle())

            if let autofillNote {
                Label(autofillNote, systemImage: "person.crop.circle.badge.checkmark")
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
            }

            HStack(alignment: .top, spacing: Space.sm) {
                Image(systemName: "key.fill").foregroundStyle(Palette.secondaryText)
                Text(preset.passwordHint)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if let page = preset.appPasswordPage {
                    Button("Создать пароль приложения") { NSWorkspace.shared.open(page) }
                        .controlSize(.small)
                        .fixedSize()
                }
            }

            if preset == .iCloud, !MailPreset.cleanPassword(password).isEmpty,
               !MailPreset.looksLikeAppleAppPassword(MailPreset.cleanPassword(password)) {
                InlineNotice(String(localized: "Это не похоже на пароль приложения (вида abcd-efgh-ijkl-mnop). Обычный пароль Apple ID iCloud по почте не примет."))
                    .font(.caption)
            }

            if preset == .exchange {
                Text("Сервер — тот же, что в адресе веб-почты (Outlook Web). Логин можно не заполнять: подойдёт адрес. Если сервер его не примет — «ДОМЕН\\имя», как при входе в рабочий компьютер.")
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Group {
                // У Exchange всё задаётся сервером и логином выше.
                if preset != .exchange {
                    manualServers
                }
            }
            .onChange(of: email) { _, value in
                let guessed = MailPreset.guess(for: value)
                if guessed != .custom { preset = guessed }
            }
            .onAppear(perform: autofill)
            .onChange(of: manual) { _, expanded in
                // Раскрыли — подставляем то, что предлагает выбранный сервис.
                guard expanded else { return }
                let suggested = preset.account(email: email, name: name)
                imapHost = suggested.imapHost
                imapPort = String(suggested.imapPort)
                imapUser = suggested.imapUser
                smtpHost = suggested.smtpHost
                smtpPort = String(suggested.smtpPort)
                smtpTLS = suggested.smtpSecurity == .tls
                smtpUser = suggested.smtpUser
            }

            if let error {
                InlineNotice(error)
                    .font(.callout)
            }

            HStack {
                if checking {
                    ProgressView().controlSize(.small)
                    Text("Проверяю вход…").font(.callout).foregroundStyle(Palette.secondaryText)
                    Button("Отмена", action: cancel)
                }
                Spacer()
                if let onDone, !checking {
                    Button("Отмена", action: onDone)
                        .keyboardShortcut(.cancelAction)
                }
                Button("Подключить", action: connect)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canConnect)
            }
        }
    }

    /// Серверы IMAP и SMTP руками — когда готовые настройки не подошли.
    private var manualServers: some View {
        DisclosureGroup("Серверы вручную", isExpanded: $manual) {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.md, verticalSpacing: Space.sm) {
                    GridRow {
                        Text("IMAP").foregroundStyle(Palette.secondaryText)
                        TextField("сервер", text: $imapHost)
                        TextField("порт", text: $imapPort).frame(width: 60)
                    }
                    GridRow {
                        Text("Вход").foregroundStyle(Palette.secondaryText)
                        TextField("имя входа", text: $imapUser).gridCellColumns(2)
                    }
                    GridRow {
                        Text("SMTP").foregroundStyle(Palette.secondaryText)
                        TextField("сервер", text: $smtpHost)
                        TextField("порт", text: $smtpPort).frame(width: 60)
                    }
                    GridRow {
                        Text("Вход").foregroundStyle(Palette.secondaryText)
                        TextField("имя входа", text: $smtpUser)
                        Toggle("TLS сразу", isOn: $smtpTLS).toggleStyle(GlassCheckboxStyle())
                    }
                }
                .textFieldStyle(GlassTextFieldStyle())
                .padding(.top, Space.sm)
        }
    }

    /// Имя — из учётной записи Mac, адрес — из карточки «Я» в Контактах:
    /// первый, который ещё не подключён. Системные настройки адрес Apple ID
    /// наружу не отдают, а в карточке «Я» он обычно есть: её заполняет сам iCloud.
    private func autofill() {
        // Отладочный снимок формы Exchange: `--settings exchange`.
        if model.options.settings == "exchange" {
            preset = .exchange
            email = "name@company.test"
            exchangeServer = "post.company.test"
        }
        if name.isEmpty { name = model.accounts.first?.displayName ?? NSFullUserName() }
        guard email.isEmpty, !model.options.demo else { return }
        let connected = Set(model.accounts.map { $0.email.lowercased() })
        Task {
            let found = await MeCard.lookup()
            guard email.isEmpty,
                  let address = found.emails.first(where: { !connected.contains($0.lowercased()) }) else { return }
            email = address
            if let fullName = found.name, name == NSFullUserName() { name = fullName }
            autofillNote = String(localized: "Адрес взят из вашей карточки в Контактах — поправьте, если нужен другой")
        }
    }

    private func connect() {
        let account = candidate
        let secret = MailPreset.cleanPassword(password)
        checking = true
        error = nil
        attempt = Task {
            defer { checking = false }
            do {
                try await model.connect(account, password: secret)
                password = ""
                onDone?()
            } catch is CancellationError {
                // Отменил сам человек — ошибку не показываем.
            } catch {
                guard !Task.isCancelled else { return }
                self.error = MailAccounts.describe(error)
            }
        }
    }

    private func cancel() {
        attempt?.cancel()
        attempt = nil
        checking = false
    }
}

/// Адрес почты из карточки «Я» в Контактах.
enum MeCard {
    static let appleDomains: Set<String> = ["icloud.com", "me.com", "mac.com"]

    /// Адреса (сначала iCloud) и имя. Доступ к Контактам спрашивается один раз;
    /// без него — ничего не подставляем, вводится руками.
    static func lookup() async -> (emails: [String], name: String?) {
        let store = CNContactStore()
        guard (try? await store.requestAccess(for: .contacts)) == true else { return ([], nil) }
        // Чтение карточки синхронное — не на главном потоке.
        return await Task.detached {
            let keys = [CNContactEmailAddressesKey, CNContactGivenNameKey, CNContactFamilyNameKey] as [CNKeyDescriptor]
            guard let me = try? store.unifiedMeContactWithKeys(toFetch: keys) else { return ([], nil) }
            let emails = me.emailAddresses.map { String($0.value) }
            let isApple = { (email: String) in appleDomains.contains(email.split(separator: "@").last?.lowercased() ?? "") }
            let name = [me.givenName, me.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            return (emails.filter(isApple) + emails.filter { !isApple($0) }, name.isEmpty ? nil : name)
        }.value
    }
}

/// Настройки своих окон для встреч и уведомлений о новых письмах.
struct NotificationSettingsView: View {
    @ObservedObject var notifier: MailNotifier

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            MeetingAlertSettingsCard()
            SettingsCard(title: String(localized: "Новые письма"), icon: "envelope.badge") {
                Toggle("Сообщать о новых письмах", isOn: $notifier.isEnabled)
                    .toggleStyle(GlassSwitchStyle())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onChange(of: notifier.isEnabled) { _, on in
                        if on, notifier.toMac { Task { await notifier.requestMacPermission() } }
                    }
                SettingsHint(String(localized: "Сообщается о новых непрочитанных письмах во Входящих — не о своих и не о старых, которые догрузились при листании дней. Щелчок по уведомлению открывает письмо."))
            }

            Group {
                SettingsCard(title: String(localized: "Куда отправлять уведомления"), icon: "bell") {
                    Toggle("Во всплывающем окне Trudaybook", isOn: $notifier.toPopup)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Toggle("В Центре уведомлений macOS", isOn: $notifier.toMac)
                            .onChange(of: notifier.toMac) { _, on in
                                if on { Task { await notifier.requestMacPermission() } }
                            }
                        if notifier.toMac { macStatus }
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack(spacing: Space.lg) {
                            Toggle("В вырезе Trunook", isOn: $notifier.toTrunook)
                            Spacer()
                            if MailNotifier.trunookURL == nil {
                                Button("Скачать Trunook") { NSWorkspace.shared.open(MailNotifier.trunookDownload) }
                                    .controlSize(.small)
                            } else {
                                Button("Открыть Trunook") {
                                    if let url = MailNotifier.trunookURL { NSWorkspace.shared.open(url) }
                                }
                                .controlSize(.small)
                            }
                        }
                        if notifier.toTrunook {
                            TrunookStatus()
                            Toggle("Кнопки «Открыть» и «Показать превью» на плашке", isOn: $notifier.trunookButtons)
                                .font(.callout)
                        }
                    }
                }
                SettingsCard(title: String(localized: "Содержание и звук"), icon: "text.bubble") {
                    Toggle("Показывать отправителя и тему", isOn: $notifier.showPreview)
                    Toggle("Со звуком", isOn: $notifier.playSound)
                        .disabled(!notifier.toMac && !notifier.toPopup)
                    HStack {
                        Button("Прислать пробное") { notifier.sendTest() }
                            .disabled(!notifier.toMac && !notifier.toPopup && !notifier.toTrunook)
                        Spacer()
                    }
                    SettingsHint(String(localized: "«Ответить» в уведомлении macOS отправляет ответ, не открывая окна."))
                }
            }
            .toggleStyle(GlassCheckboxStyle())
            .disabled(!notifier.isEnabled)
        }
        .task { await notifier.refreshMacStatus() }
    }

    @ViewBuilder
    private var macStatus: some View {
        switch notifier.macStatus {
        case .denied:
            HStack(spacing: Space.sm) {
                InlineNotice(String(localized: "Уведомления Trudaybook выключены в системе"))
                Button("Открыть настройки") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.link)
            }
            .font(.caption)
        case .authorized, .provisional:
            Label("Разрешено", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Palette.successText)
        default:
            Text("macOS спросит разрешение при включении")
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
        }
    }
}

/// Подпись ящика: свёрнута в строку «Подпись: …», раскрывается для правки —
/// с оформлением (шрифт, размер, цвет) и картинкой (логотип).
private struct SignatureEditor: View {
    @EnvironmentObject private var model: AppModel
    let accountID: String
    @ViewState private var open = false
    @StateObject private var editor = RichTextController()

    var body: some View {
        let current = model.signature(for: accountID).trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: Space.sm) {
            Button {
                open.toggle()
            } label: {
                HStack(spacing: Space.xs) {
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(.caption2)
                    Text("Подпись:").foregroundStyle(Palette.secondaryText)
                    Text(current.isEmpty ? String(localized: "нет") : current.replacingOccurrences(of: "\n", with: " · "))
                        .lineLimit(1)
                        .foregroundStyle(current.isEmpty ? .tertiary : .primary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(.callout)
            if open {
                RichFormatControls(editor: editor, images: true)
                .buttonStyle(.borderless)
                RichTextEditorView(controller: editor)
                    .frame(height: 140)
                    .glassFieldSurface(multiline: true)
                    .onAppear(perform: loadEditor)
                Text("Вставляется в конец нового письма (и ответа, если включено ниже). Меняется ящик «от» — меняется и подпись. Картинка уходит в письме вместе с текстом.")
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Поле появляется чуть позже вида — подпись загружается после него.
    private func loadEditor() {
        DispatchQueue.main.async {
            let stored = model.richSignature(for: accountID) ?? NoteRichText.plain(model.signature(for: accountID))
            editor.load(stored)
            editor.onChange = { model.setSignature(rich: editor.attributed, for: accountID) }
        }
    }
}

/// Значок календаря в строке меню и ⌃⌥⌘J.
private struct MenuBarSettingsCard: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var shortcuts = SystemHotKeys.shared

    var body: some View {
        SettingsCard(title: String(localized: "Строка меню"), icon: "menubar.rectangle") {
            Toggle("Значок календаря в строке меню", isOn: $model.menuBarIcon)
                .toggleStyle(GlassSwitchStyle())
                .frame(maxWidth: .infinity, alignment: .leading)
            SettingsHint(String(localized: "На значке — сегодняшнее число; по нажатию — месяц и встречи дня с кнопкой «Подключиться»."))
            Toggle(String(localized: "Подключаться к ближайшей встрече по \(MeetingHotKey.title)"), isOn: $model.joinHotKey)
                .toggleStyle(GlassSwitchStyle())
                .frame(maxWidth: .infinity, alignment: .leading)
            if shortcuts.conflicts.contains(.join) {
                InlineNotice(String(localized: "Не удалось назначить ⌃⌥⌘J. Проверьте сочетания клавиш в других программах."))
            }
            SettingsHint(String(localized: "Из любой программы: идущая или ближайшая сегодня онлайн-встреча открывается в Zoom, Teams, Телемосте… Подключаться не к чему — откроется окошко с днём."))
        }
    }
}

private struct MeetingAlertSettingsCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        SettingsCard(title: String(localized: "Уведомления о встречах"), icon: "bell.badge") {
            Toggle("Показывать уведомления о встречах", isOn: $model.meetingAlertSettings.enabled)
                .toggleStyle(GlassSwitchStyle())
            VStack(alignment: .leading, spacing: Space.xl) {
                Picker("Напомнить заранее", selection: $model.meetingAlertSettings.lead) {
                    Text("Выкл.").tag(MeetingAlertSchedule.Lead.none)
                    ForEach(MeetingAlertSchedule.Lead.allCases.filter { $0 != .none }, id: \.rawValue) { lead in
                        Text("За \(lead.rawValue) мин").tag(lead)
                    }
                }
                Toggle("Напоминать в момент начала", isOn: $model.meetingAlertSettings.atStart)
                    .toggleStyle(GlassSwitchStyle())
                Toggle("Показывать начало встречи на весь экран", isOn: $model.meetingAlertSettings.fullScreen)
                    .toggleStyle(GlassSwitchStyle())
                    .disabled(!model.meetingAlertSettings.atStart)
                Toggle("Воспроизводить звук уведомления", isOn: $model.meetingAlertSettings.sound)
                    .toggleStyle(GlassSwitchStyle())
            }
            .disabled(!model.meetingAlertSettings.enabled)
            Button("Прослушать сигнал") { AlertSound.meeting.play() }
            SettingsHint(String(localized: "Уведомления работают, пока Trudaybook запущен, даже если его окно закрыто."))
        }
    }
}

/// Автоподключение: ссылка встречи открывается сама в её начале.
private struct AutoJoinSettingsCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        SettingsCard(title: String(localized: "Подключение к встречам"), icon: "video") {
            Toggle("Открывать ссылку на встречу в момент начала", isOn: $model.autoJoinMeetings)
                .toggleStyle(GlassSwitchStyle())
                .frame(maxWidth: .infinity, alignment: .leading)
            SettingsHint(String(localized: "Для всех встреч со ссылкой Zoom, Teams, Google Meet, Телемоста, Webex или Whereby. Не открываются: отменённые, отклонённые, на весь день и ссылки неизвестных сервисов — страницу из чужого приглашения без вашего нажатия открывать небезопасно. Для одной встречи — галочка «Созвон» в её окне; она сильнее этой настройки."))
        }
    }
}

/// Свои постоянные ссылки на созвон — первыми в окне встречи.
private struct OwnMeetingLinksCard: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var text = ""
    @ViewState private var rejected = false

    var body: some View {
        SettingsCard(title: String(localized: "Мои ссылки на созвон"), icon: "link") {
            ForEach(model.ownMeetingLinks, id: \.url) { link in
                HStack(spacing: Space.sm) {
                    Image(systemName: "video.fill").foregroundStyle(Color.accentColor)
                    Text(link.provider.rawValue).fontWeight(.medium)
                    Text(link.url.absoluteString)
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: Space.md)
                    Button { model.removeOwnMeetingLink(link) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .labelHelp(String(localized: "Убрать ссылку"))
                }
            }
            HStack(spacing: Space.sm) {
                TextField("Вставьте ссылку: личная комната Zoom, Телемост…", text: $text)
                    .textFieldStyle(GlassTextFieldStyle())
                    .onSubmit(add)
                Button("Добавить", action: add)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if rejected {
                InlineNotice(String(localized: "Это не похоже на ссылку на созвон."))
                    .font(.caption)
            }
            SettingsHint(String(localized: "Показываются первыми, когда вы ставите курсор в «Место» новой встречи. Там же можно выбрать прошлую ссылку или создать новую. Хранятся только на этом Mac."))
        }
    }

    private func add() {
        rejected = !model.addOwnMeetingLink(text)
        if !rejected { text = "" }
    }
}

/// Таймлайн: где он в окне, рабочий день и сколько часов видно сразу.
private struct TimelineSettingsCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        SettingsCard(title: String(localized: "Таймлайн"), icon: "calendar.day.timeline.left") {
            HStack {
                Text("Таймлайн в окне")
                Spacer(minLength: 12)
                CapsulePicker("", selection: $model.timelineAtBottom, values: [false, true]) { value in
                    switch value {
                    case false: Text("Сверху")
                    case true: Text("Снизу")
                    }
                }
                .fixedSize()
            }
            SettingsHint(String(localized: "Снизу — список писем, месяц и заметка над ним. Можно и перетащить таймлайн за ручку ≡ слева от даты или нажать ⌥⌘B."))
            HStack {
                Text("Рабочий день")
                Spacer(minLength: 12)
                GlassPicker("с", selection: $model.workStart) {
                    ForEach(0..<24, id: \.self) { Text(Self.hour($0)).tag($0) }
                }
                .fixedSize()
                GlassPicker("до", selection: $model.workEnd) {
                    ForEach((model.workStart + 1)...24, id: \.self) { Text(Self.hour($0)).tag($0) }
                }
                .fixedSize()
            }
            .onChange(of: model.workStart) { _, start in
                if model.workEnd <= start { model.workEnd = min(start + 1, 24) }
            }
            HStack {
                Text("Видно на шкале дня")
                Spacer(minLength: 12)
                Stepper(value: $model.visibleHours, in: 4...24) {
                    Text(String(localized: "\(model.visibleHours) ч")).monospacedDigit()
                }
                .fixedSize()
            }
            SettingsHint(String(localized: "Рабочие часы на шкале светлее, остальные — чуть темнее. Сколько часов видно — подбирается под высоту таймлайна; ⌘= и ⌘− меняют масштаб до следующей смены этой настройки."))
        }
    }

    private static func hour(_ value: Int) -> String {
        String(format: "%02d:00", value)
    }
}

/// Погода: от Trunook или сама, от Open-Meteo.
struct WeatherSettingsCard: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var weather: DirectWeather

    var body: some View {
        SettingsCard(title: String(localized: "Погода"), icon: "cloud.sun") {
            Label(model.trunookWeatherFresh ? String(localized: "Погоду присылает Trunook.")
                                            : String(localized: "Trunook погоду не присылает."),
                  systemImage: model.trunookWeatherFresh ? "checkmark.circle.fill" : "info.circle")
                .foregroundStyle(model.trunookWeatherFresh ? Palette.success : Color.secondary)
            Toggle("Получать погоду напрямую, если Trunook её не прислал", isOn: $weather.enabled)
                .toggleStyle(GlassSwitchStyle())
                .frame(maxWidth: .infinity, alignment: .leading)
            if weather.enabled { WeatherPlacePicker(weather: weather) }
            SettingsHint(WeatherPlacePicker.privacy)
        }
    }
}

/// Откуда брать прогноз: город или «где я сейчас», и что с ним сейчас.
/// Общий для карточки «Погода» и для «Неба» в оформлении.
struct WeatherPlacePicker: View {
    @ObservedObject var weather: DirectWeather
    @ViewState private var query = ""

    static var privacy: String {
        String(localized: "Прогноз — у Open-Meteo (open-meteo.com): бесплатно, без ключей и учётных записей. Наружу уходят только координаты, округлённые примерно до 10 км, или название города при поиске.")
    }

    var body: some View {
        CapsulePicker("Место", selection: $weather.source, values: [DirectWeather.Source.city, DirectWeather.Source.location]) { value in
            switch value {
            case DirectWeather.Source.city: Text("Город")
            case DirectWeather.Source.location: Text("Где я сейчас")
            }
        }
        .frame(maxWidth: 320)
        if weather.source == .city { cityPicker }
        status
    }

    private var cityPicker: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                if let place = weather.place {
                    Label(place.title, systemImage: "mappin.and.ellipse")
                }
                Spacer(minLength: 8)
                TextField(weather.place == nil ? String(localized: "Найти город") : String(localized: "Другой город"), text: $query)
                    .textFieldStyle(GlassTextFieldStyle())
                    .frame(maxWidth: 220)
                    .onChange(of: query) { _, value in weather.search(value) }
                if weather.searching { ProgressView().controlSize(.small) }
            }
            if !query.isEmpty {
                ForEach(weather.results) { place in
                    Button {
                        weather.place = place
                        query = ""
                    } label: {
                        HStack {
                            Text(place.title)
                            if let country = place.country { Text(country).foregroundStyle(Palette.secondaryText) }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        switch weather.status {
        case .off, .waiting:
            EmptyView()
        case .loading:
            Label("Получаю прогноз…", systemImage: "arrow.triangle.2.circlepath").foregroundStyle(Palette.secondaryText)
        case .ready(let date):
            Label(String(localized: "Прогноз получен в \(Format.time(date))"), systemImage: "checkmark.circle")
                .foregroundStyle(Palette.secondaryText)
        case .failed(let message):
            InlineNotice(message)
        }
    }
}

/// «Небо» без погоды — только время суток. Выбрали его, а погоды нет ни от
/// Trunook, ни своей — сразу предложить место. Сеть — только по нажатию:
/// до него Open-Meteo ничего не узнаёт.
private struct SkyWeatherPrompt: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var weather: DirectWeather

    var body: some View {
        if !model.trunookWeatherFresh {
            VStack(alignment: .leading, spacing: Space.md) {
                if weather.enabled {
                    Label("Погода для неба — от Open-Meteo", systemImage: "cloud.sun")
                        .font(.callout.weight(.semibold))
                    WeatherPlacePicker(weather: weather)
                } else {
                    Label("Облака, дождь и снег — по погоде. Trunook её не присылает: укажите место, и небо покажет погоду за окном.",
                          systemImage: "location.circle")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: Space.md) {
                        Button {
                            weather.source = .location
                            weather.enabled = true
                        } label: {
                            Label("Где я сейчас", systemImage: "location.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Выбрать город") {
                            weather.source = .city
                            weather.enabled = true
                        }
                    }
                }
                SettingsHint(WeatherPlacePicker.privacy)
            }
            .padding(Space.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Fill.accentFaint))
        }
    }
}

/// Виджеты на рабочем столе: как добавить и что в них видно.
struct WidgetSettingsCard: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var subjects = true

    var body: some View {
        SettingsCard(title: String(localized: "Виджеты на рабочем столе"), icon: "square.grid.2x2") {
            Toggle("Показывать темы писем", isOn: $subjects)
                .toggleStyle(GlassSwitchStyle())
                .frame(maxWidth: .infinity, alignment: .leading)
                .onChange(of: subjects) { _, value in
                    model.widgets.showSubjects = value
                    model.publishWidgets()
                }
            SettingsHint(String(localized: "«Сегодня» — ближайшие встречи, напоминания и погода; «Входящие» — сколько писем не прочитано. Добавить: правой кнопкой по рабочему столу → «Изменить виджеты…» → Trudaybook. Темы писем на рабочем столе видны всем, кто смотрит на экран."))
        }
        .onAppear { subjects = model.widgets.showSubjects }
    }
}
