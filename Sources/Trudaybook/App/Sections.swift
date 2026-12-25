import AppKit
import Contacts
import SwiftUI
import TrudaybookCore

/// Разделы главного окна. Домашняя — всё вместе, как было с самого начала;
/// остальные — по одному делу на всё окно.
enum AppSection: String, CaseIterable, Identifiable {
    case mail, calendar, home, notes, phone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mail: String(localized: "Почта")
        case .calendar: String(localized: "Календарь")
        case .home: String(localized: "Домашняя")
        case .notes: String(localized: "Заметки")
        case .phone: String(localized: "Телефон")
        }
    }

    var symbol: String {
        switch self {
        case .mail: "envelope"
        case .calendar: "calendar"
        case .home: "house"
        case .notes: "note.text"
        case .phone: "phone"
        }
    }

    /// Выбранный — залитым значком: так его видно и без цвета.
    var selectedSymbol: String {
        switch self {
        case .calendar, .notes: symbol
        default: symbol + ".fill"
        }
    }

    /// Цифра в ⌃⌘: домашняя — первая, дальше по панели сверху вниз.
    /// ⌘1…⌘3 заняты приоритетом письма, ⌥⌘1 и ⌥⌘2 — днём и неделей.
    var key: String {
        switch self {
        case .home: "1"
        case .mail: "2"
        case .calendar: "3"
        case .notes: "4"
        case .phone: "5"
        }
    }

    /// Порядок в меню — по клавишам.
    static var byKey: [AppSection] { allCases.sorted { $0.key < $1.key } }
}

extension AppModel {
    /// Перейти в раздел. Телефон открыли — пропущенные увидены, как и
    /// в панели справа.
    func show(_ section: AppSection, restore: Bool = true) {
        guard section != self.section else { return }
        rememberSectionSelection()
        clearRelated()
        withAnimation(Motion.quick) {
            cancelDraft()
            selectedID = nil
            if self.section == .mail { savedFiltersOpen = false }
            self.section = section
            if restore { restoreSectionSelection() }
        }
        if section == .phone { phone.markMissedSeen() }
        DebugLog.write("раздел: \(section.rawValue)")
    }
}

// MARK: - Панель разделов

/// Панель слева: профиль, разделы одной стеклянной капсулой, под ними
/// «Сейчас» (дата, погода, ближайшая встреча, пропущенные звонки) — нужное
/// в любом разделе; внизу связь (почта, телефон), ассистент и настройки. Домашняя — посередине разделов, значок
/// крупнее: к ней возвращаются чаще всего.
struct SectionSidebar: View {
    @EnvironmentObject private var model: AppModel

    /// Ширина капсулы: кнопка 44 и по 4 с боков — скругления концентричны.
    static let width: CGFloat = 52
    /// Кнопка панели: раздел, профиль, ассистент, настройки.
    static let button: CGFloat = 44
    /// Отступ кнопки от края капсулы — со всех сторон один.
    static let inset: CGFloat = (width - button) / 2
    /// Сколько панель занимает у окна вместе с отступом от края.
    static let column: CGFloat = width + MainView.gap

    var body: some View {
        GeometryReader { area in
            sidebar(compact: area.size.height < 850)
        }
        .frame(width: Self.width)
        .padding(.leading, MainView.gap)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.clear.windowDragArea())
    }

    private func sidebar(compact: Bool) -> some View {
        VStack(spacing: compact ? Space.xs : Space.lg) {
            ProfileButton(card: ProfileCard.shared)
            GlassSlider(axis: .vertical, selection: model.section, showsRestingLens: false, select: { model.show($0) }) {
                VStack(spacing: Self.inset) {
                    ForEach(AppSection.allCases) { section in
                        SectionButton(section: section, phone: model.phone)
                    }
                }
            }
            .padding(.vertical, Self.inset)
            .frame(width: Self.width)
            .background(Panel())
            .tourSpot(.sections)
            NowCapsule(phone: model.phone, compact: compact)
            Spacer(minLength: 0)
            ConnectionCapsule(phone: model.phone, compact: compact)
            DayCalendarCircle()
            AssistantCircle()
            SettingsCircle()
        }
        .controlGlassGroup()
        // Сверху — кнопки окна: панель начинается под ними.
        .padding(.top, MainView.barHeight + MainView.gap * 2)
        .padding(.bottom, MainView.gap)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct SectionButton: View {
    @EnvironmentObject private var model: AppModel
    let section: AppSection
    @ObservedObject var phone: PhoneService
    @ViewState private var hovered = false

    var body: some View {
        let selected = model.section == section
        let home = section == .home
        let size = SectionSidebar.button
        Button {
            let sameSection = model.section == section
            model.show(section)
            if sameSection, section == .home, model.dashboardHome {
                model.closeDashboardList()
                model.assistantOpen = false
                model.phoneOpen = false
                model.dayCalendarOpen = false
            }
        } label: {
            Image(systemName: selected ? section.selectedSymbol : section.symbol)
                .font(home ? .title : .title3)
                .foregroundStyle(selected ? Color.accentColor : .primary)
                .frame(width: size, height: size)
                // Активный раздел виден по акцентному цвету и заполненному значку.
                .background(Circle().fill(selected ? Fill.accentFaint : hovered ? Fill.hover : .clear))
                .overlay(alignment: .leading) {
                    if selected { Capsule().fill(Color.accentColor).frame(width: Space.xxs, height: Space.xl).allowsHitTesting(false) }
                }
                .contentShape(Circle())
        }
        .buttonStyle(ToolbarPressStyle())
        .keyboardFocusRing()
        .sliderItem(section)
        // Счётчик — внутри кнопки: на краю капсулы он обрезался бы её стеклом.
        .overlay(alignment: .topTrailing) { badge.offset(x: -Space.xxs, y: Space.xxs) }
        .onHover { inside in withAnimation(Motion.quick) { hovered = inside } }
        .labelHelp("\(section.title) (⌃⌘\(section.key))")
        .accessibilityValue(Text(accessibilityStatus))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var accessibilityStatus: String {
        if section == .mail { return String(localized: "Непрочитанные во Входящих: \(model.inboxUnread.count)") }
        if section == .phone {
            if phone.inCall { return String(localized: "Идёт разговор") }
            return String(localized: "Новых пропущенных звонков: \(phone.unseenMissed)")
        }
        return ""
    }

    /// У почты — сколько непрочитанных во Входящих; у телефона — идёт разговор (зелёная
    /// точка) или пропущенные (число).
    @ViewBuilder private var badge: some View {
        let unread = section == .mail ? model.inboxUnread.count : 0
        if unread > 0 {
            Text(unread > 99 ? "99+" : "\(unread)")
                .font(.app(.small, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, Space.xs)
                .background(Capsule().fill(Color.accentColor.mix(with: .black, by: 0.18)))
                .help(String(localized: "Непрочитанные во Входящих: \(unread)"))
        }
        if section == .phone {
            if phone.inCall {
                Circle().fill(Palette.success).frame(width: Space.md, height: Space.md)
                    .padding(Space.xxs)
            } else if phone.unseenMissed > 0 {
                Text("\(phone.unseenMissed)")
                    .font(.app(.small, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, Space.xs)
                    .background(Capsule().fill(Palette.danger))
            }
        }
    }
}

// MARK: - Профиль

/// Имя и фото из карточки «Я» в Контактах. Доступ не спрашивается: только
/// если его уже дали (подстановка адреса в настройках почты). В тестовом
/// режиме — никогда: снимки уходят в README.
@MainActor
final class ProfileCard: ObservableObject {
    static let shared = ProfileCard()
    @Published private(set) var name: String?
    @Published private(set) var image: NSImage?
    private var loaded = false

    func load(demo: Bool) {
        guard !loaded else { return }
        loaded = true
        guard !demo, CNContactStore.authorizationStatus(for: .contacts) == .authorized else { return }
        Task {
            // Чтение карточки синхронное — не на главном потоке.
            let (name, data) = await Task.detached { () -> (String?, Data?) in
                let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactThumbnailImageDataKey] as [CNKeyDescriptor]
                guard let me = try? CNContactStore().unifiedMeContactWithKeys(toFetch: keys) else { return (nil, nil) }
                let name = [me.givenName, me.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                return (name.isEmpty ? nil : name, me.thumbnailImageData)
            }.value
            self.name = name
            self.image = data.flatMap(NSImage.init(data:))
        }
    }

    /// Буквы для круга без фото: по одной от первых двух слов.
    static func initials(_ name: String) -> String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
    }
}

/// Круг над разделами: фото или буквы. Нажатие — меню: ящики и их
/// состояние, настройки, сочетания клавиш, обучение.
struct ProfileButton: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var card: ProfileCard
    @ViewState private var hovered = false

    static var size: CGFloat { SectionSidebar.button }

    private var name: String {
        card.name ?? model.accounts.first.map { $0.displayName.isEmpty ? $0.email : $0.displayName }
            ?? String(localized: "Профиль")
    }

    var body: some View {
        Button(action: showMenu) {
            avatar.frame(width: Self.size, height: Self.size)
                .controlGlass(in: Circle())
                .overlay(Circle().strokeBorder(hovered ? Color.accentColor : .clear, lineWidth: 2))
                .contentShape(Circle())
        }
            .buttonStyle(ToolbarPressStyle())
            .keyboardFocusRing()
            .onHover { inside in withAnimation(Motion.quick) { hovered = inside } }
            .accessibilityLabel(Text("Профиль"))
            .help(String(localized: "Профиль: почта, сочетания клавиш, обучение"))
            .onAppear { card.load(demo: model.options.demo) }
    }

    @ViewBuilder private var avatar: some View {
        if let image = card.image {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .clipShape(Circle())
        } else if card.name != nil || !model.accounts.isEmpty {
            Text(verbatim: ProfileCard.initials(name))
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.accentColor)
        } else {
            Image(systemName: "person.fill")
                .font(.title3)
                .foregroundStyle(Palette.secondaryText)
        }
    }

    /// Меню под курсором — как у «Создать».
    private func showMenu() {
        let menu = NSMenu()
        let header = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())
        if model.accounts.isEmpty {
            menu.addItem(ClosureItem(String(localized: "Подключить почту…"), key: "") {
                SettingsWindow.show(model: model, tab: .mail)
            })
        } else {
            for account in model.accounts {
                let status = model.syncStatuses[account.id]
                let state = status?.error
                    ?? status?.lastSync.map { String(localized: "обновлено в \(Format.time($0))") }
                    ?? String(localized: "ещё не обновлялось")
                let item = ClosureItem("\(account.email) — \(state)", key: "") {
                    SettingsWindow.show(model: model, tab: .mail)
                }
                item.image = NSImage(systemSymbolName: status?.error != nil ? "exclamationmark.triangle" : "tray",
                                     accessibilityDescription: nil)
                menu.addItem(item)
            }
            menu.addItem(ClosureItem(String(localized: "Проверить почту сейчас"), key: "") { model.refreshMail() })
        }
        // Настройки — шестерёнкой внизу панели, здесь их не повторяем.
        menu.addItem(.separator())
        let sections = NSMenu()
        for section in AppSection.byKey {
            let item = ClosureItem(section.title, key: "") { model.show(section) }
            item.state = model.section == section ? .on : .off
            sections.addItem(item)
        }
        let sectionItem = NSMenuItem(title: String(localized: "Разделы"), action: nil, keyEquivalent: "")
        sectionItem.submenu = sections
        menu.addItem(sectionItem)
        menu.addItem(ClosureItem(String(localized: "Сочетания клавиш"), key: "") { ShortcutsWindow.show() })
        menu.addItem(ClosureItem(String(localized: "Обучение Trudaybook"), key: "") { TourWindow.show(main: model) })
        let location: NSPoint
        if NSApp.currentEvent?.type == .keyDown, let window = NSApp.keyWindow {
            location = NSPoint(x: window.frame.minX + SectionSidebar.column, y: window.frame.maxY - MainView.barHeight - SectionSidebar.button)
        } else { location = NSEvent.mouseLocation }
        menu.popUp(positioning: nil, at: location, in: nil)
    }
}

/// «Сейчас» под разделами — то, что нужно в любом из них: дата (щелчок —
/// сегодня в календаре), погода этого часа, ближайшая встреча (идёт и есть
/// ссылка — зелёная камера, щелчок подключает) и пропущенные звонки
/// (щелчок — «Телефон» с пропущенными).
private struct NowCapsule: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var phone: PhoneService
    @ViewState private var meeting: TimelineItem?
    var compact = false

    private static let weekday = AppLanguage.formatter(ru: "EE", template: "EE")

    private struct LoadKey: Equatable {
        let now: Date
        let revision: Int
    }

    var body: some View {
        Group {
            if compact {
                Menu {
                    Button("Сегодня в календаре") { openToday() }
                    if let hour = model.weatherHours(on: model.now).last(where: { $0.time <= model.now }) {
                        Text(WeekWeather.title(hour.code) + " · " + WeekWeather.degrees(hour.temperature))
                    }
                    if let meeting {
                        Button("\(Format.time(meeting.time)) · \(meeting.title)") {
                            openMeeting(meeting)
                        }
                    }
                    if phone.unseenMissed > 0 {
                        Button("Новых пропущенных звонков: \(phone.unseenMissed)") { openMissed() }
                    }
                } label: {
                    Text(verbatim: "\(model.calendar.component(.day, from: model.now))")
                        .font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(Palette.dangerText)
                        .frame(width: SectionSidebar.button, height: SectionSidebar.button)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .labelHelp(Format.dayTitle(model.now) + " · " + String(localized: "Сейчас"))
            } else {
                VStack(spacing: SectionSidebar.inset) {
                    dateTile
                    weatherTile
                    meetingTile
                    missedTile
                }
            }
        }
        .padding(.vertical, SectionSidebar.inset)
        .frame(width: SectionSidebar.width)
        .background(Panel())
        .task(id: LoadKey(now: model.now, revision: model.calendarRevision)) {
            meeting = NearestMeeting.pick(await model.menuBarEvents(on: model.now), now: model.now, needsLink: false)
        }
    }

    private var dateTile: some View {
        NowTile(help: Format.dayTitle(model.now) + "\n" + String(localized: "Сегодня в календаре"), action: openToday) {
            dateLabel
        }
    }

    private var dateLabel: some View {
        VStack(spacing: 0) {
            Text(Self.weekday.string(from: model.now).capitalized)
                .font(.app(.small, weight: .semibold)).foregroundStyle(Palette.dangerText)
            Text(verbatim: "\(model.calendar.component(.day, from: model.now))")
                .font(.title3.weight(.semibold).monospacedDigit())
        }
    }

    private func openToday() {
        if model.section != .home { model.show(.calendar, restore: false) }
        model.showToday()
        model.showDayCalendarToday()
    }

    private func openMeeting(_ meeting: TimelineItem) {
        if meeting.time <= model.now.addingTimeInterval(NearestMeeting.lead), let link = meeting.event?.link {
            if !model.options.demo { MeetingOpener.open(link) }
        } else {
            model.selectTimelineItem(meeting)
            model.show(day: meeting.time)
        }
    }

    @ViewBuilder private var weatherTile: some View {
        let hour = model.weatherHours(on: model.now).last { $0.time <= model.now }
        if let hour {
            VStack(spacing: Space.xxs) {
                WeatherSymbol(code: hour.code)
                    .font(.title3)
                Text(WeekWeather.degrees(hour.temperature))
                    .font(.app(.label, weight: .semibold))
                    .monospacedDigit()
            }
            .frame(width: SectionSidebar.button, height: SectionSidebar.button)
            .help(WeekWeather.title(hour.code) + ", " + WeekWeather.degrees(hour.temperature)
                  + (model.weekWeather?.place.map { "\n" + $0 } ?? ""))
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private var meetingTile: some View {
        if let meeting {
            let started = meeting.time <= model.now.addingTimeInterval(NearestMeeting.lead)
            let link = meeting.event?.link
            let joinable = started && link != nil
            NowTile(tint: joinable ? Palette.success : nil,
                    help: "\(meeting.title)\n\(Format.range(meeting.time, meeting.end))"
                        + (joinable ? "\n" + String(localized: "Нажмите — подключиться") : "")) {
                openMeeting(meeting)
            } label: {
                VStack(spacing: Space.xxs) {
                    Image(systemName: joinable ? "video.fill" : "calendar.badge.clock")
                        .font(.title3)
                        .foregroundStyle(joinable ? Palette.success : .secondary)
                    Text(Format.time(meeting.time))
                        .font(.app(.small, weight: .semibold))
                        .monospacedDigit()
                }
            }
        }
    }
}

extension NowCapsule {
    fileprivate func openMissed() {
        PhoneListChoice.shared.select(.missed)
        model.show(.phone)
    }

    @ViewBuilder fileprivate var missedTile: some View {
        if phone.unseenMissed > 0 {
            let count = phone.unseenMissed
            NowTile(tint: Palette.danger,
                    help: String(localized: "Новых пропущенных звонков: \(count)") + "\n" + String(localized: "Нажмите — открыть пропущенные")) {
                openMissed()
            } label: {
                VStack(spacing: Space.xxs) {
                    Image(systemName: "phone.arrow.down.left")
                        .font(.title3)
                        .foregroundStyle(Palette.dangerText)
                    Text(verbatim: "\(count)")
                        .font(.app(.small, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.dangerText)
                }
            }
            .accessibilityLabel(Text("Новых пропущенных звонков: \(count)"))
        }
    }
}

/// Связь — над ассистентом и настройками: почта и телефон (если он
/// включён). Под значком — слово о состоянии его цветом («в сети»,
/// «связь…», «ошибка», «выкл.»), как градусы под погодой: точка в углу
/// значка читалась как счётчик непрочитанного. Подробности — в подсказке.
/// Щелчок: всё в порядке — проверить почту или открыть телефон, иначе —
/// настройки, где это чинится.
private struct ConnectionCapsule: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var phone: PhoneService
    var compact = false

    enum Health {
        case ok, busy, problem, off

        var color: Color {
            switch self {
            case .ok: Palette.successText
            case .busy: Palette.warningText
            case .problem: Palette.dangerText
            case .off: Palette.secondaryText
            }
        }

        var word: String {
            switch self {
            case .ok: String(localized: "в сети")
            case .busy: String(localized: "связь…")
            case .problem: String(localized: "ошибка")
            case .off: String(localized: "выкл.")
            }
        }
    }

    var body: some View {
        Group {
            if compact {
                Menu {
                    Button("Почта · \(mailState.0.word)") { openMailStatus() }
                    if phone.enabled { Button("Телефон · \(phoneState.0.word)") { openPhoneStatus() } }
                } label: {
                    let problem = mailState.0 == .problem || phoneState.0 == .problem
                    Image(systemName: problem ? "exclamationmark.triangle" : "tray")
                        .font(.title3).foregroundStyle(problem ? Palette.dangerText : mailState.0.color)
                        .frame(width: SectionSidebar.button, height: SectionSidebar.button)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .labelHelp(mailState.1 + (phone.enabled ? "\n" + phoneState.1 : ""))
            } else {
                VStack(spacing: SectionSidebar.inset) {
                    mailTile
                    if phone.enabled { phoneTile }
                }
            }
        }
        .padding(.vertical, SectionSidebar.inset)
        .frame(width: SectionSidebar.width)
        .background(Panel())
    }

    private var mailTile: some View {
        let (health, text) = mailState
        let away = health == .ok && !model.activeAutoReplies.isEmpty
        return NowTile(help: text, action: openMailStatus) {
            ConnectionIcon(symbol: away ? "airplane" : (model.accounts.count > 1 ? "tray.2" : "tray"), health: health,
                           word: away ? String(localized: "автоответ") : nil)
        }
        .accessibilityLabel(Text(text))
    }

    private func openMailStatus() {
        let health = mailState.0
        if health == .ok && !model.activeAutoReplies.isEmpty { return SettingsWindow.show(model: model, tab: .autoReply) }
        switch health {
        case .ok, .busy where !model.accounts.isEmpty: model.refreshMail()
        default: SettingsWindow.show(model: model, tab: .mail)
        }
    }

    private func openPhoneStatus() {
        let health = phoneState.0
        if health == .ok || health == .busy { model.show(.phone) } else { SettingsWindow.show(model: model, tab: .phone) }
    }

    private var phoneTile: some View {
        let (health, text) = phoneState
        return NowTile(help: text, action: openPhoneStatus) {
            ConnectionIcon(symbol: "phone", health: health)
        }
        .accessibilityLabel(Text(text))
    }

    private var mailState: (Health, String) {
        guard !model.accounts.isEmpty else {
            return model.options.demo
                ? (.ok, String(localized: "Почта: тестовая"))
                : (.off, String(localized: "Почта не подключена — нажмите, чтобы подключить"))
        }
        let title = String(localized: "Почта")
        let lines = model.accounts.map { account -> String in
            let status = model.syncStatuses[account.id]
            let state = status?.error
                ?? (status?.isSyncing == true ? String(localized: "обновляю…") : nil)
                ?? status?.lastSync.map { String(localized: "обновлено в \(Format.time($0))") }
                ?? String(localized: "подключаюсь…")
            return "\(account.email) — \(state)"
        }
        let status = model.mailStatus
        let health: Health = if status?.error != nil {
            .problem
        } else if status?.lastSync != nil {
            .ok
        } else {
            .busy
        }
        let hint = health == .problem ? String(localized: "Нажмите — настройки почты") : String(localized: "Нажмите — проверить почту сейчас")
        // Автоответ включён — сказать здесь: о нём легко забыть, вернувшись.
        let away = model.activeAutoReplies.map { active in
            active.reply.state == .scheduled
                ? String(localized: "Автоответ до \(Format.dayTitle(active.reply.end)) — \(active.box)")
                : String(localized: "Автоответ включён — \(active.box)")
        }
        return (health, ([title] + lines + away + [hint]).joined(separator: "\n"))
    }

    private var phoneState: (Health, String) {
        let number = phone.account.username.isEmpty ? "" : " · \(phone.account.username)"
        switch phone.registration {
        case .registered:
            return (.ok, String(localized: "Телефон: на связи") + number + "\n" + String(localized: "Нажмите — открыть телефон"))
        case .registering:
            return (.busy, String(localized: "Телефон: подключаюсь…") + number)
        case .failed(let reason):
            return (.problem, String(localized: "Телефон: \(reason)") + "\n" + String(localized: "Нажмите — настройки телефона"))
        case .off:
            return (.off, String(localized: "Телефон не подключён") + "\n" + String(localized: "Нажмите — настройки телефона"))
        }
    }
}

/// Значок связи и слово о состоянии под ним.
private struct ConnectionIcon: View {
    let symbol: String
    let health: ConnectionCapsule.Health
    /// Вместо слова о связи — своё: «автоответ», пока он включён.
    var word: String?

    var body: some View {
        VStack(spacing: Space.xxs) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(health == .problem ? Palette.danger : .secondary)
            Text(word ?? health.word)
                .font(.app(.small, weight: .semibold))
                .foregroundStyle(word == nil ? health.color : Palette.warningText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// Плитка «Сейчас»: квадрат кнопки панели, подсветка под курсором.
private struct NowTile<Label: View>: View {
    var tint: Color?
    let help: String
    let action: () -> Void
    @ViewBuilder let label: Label
    @ViewState private var hovered = false

    var body: some View {
        Button(action: action) {
            label
                .frame(width: SectionSidebar.button, height: SectionSidebar.button)
                .background(Circle().fill(tint.map { $0.opacity(Alpha.tint) } ?? (hovered ? Fill.hover : .clear)))
                .contentShape(Circle())
        }
        .buttonStyle(ToolbarPressStyle())
        .keyboardFocusRing()
        .onHover { inside in withAnimation(Motion.quick) { hovered = inside } }
        .labelHelp(help)
    }
}

/// «Календарь дня» — внизу панели над ассистентом: встречи и напоминания
/// сегодня справа, из любого раздела (например, с вкладки почты).
private struct DayCalendarCircle: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var hovered = false

    var body: some View {
        Button { withAnimation(Motion.move) { model.dayCalendarOpen.toggle() } } label: {
            Image(systemName: "calendar.day.timeline.leading")
                .font(.title3)
                .foregroundStyle(model.dayCalendarOpen || hovered ? Color.accentColor : .primary)
                .frame(width: SectionSidebar.button, height: SectionSidebar.button)
                .controlGlass(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(ToolbarPressStyle())
        .keyboardFocusRing()
        .onHover { inside in withAnimation(Motion.quick) { hovered = inside } }
        .labelHelp((model.dayCalendarOpen ? String(localized: "Закрыть календарь дня")
                                          : String(localized: "Календарь дня")) + " (⌥⌘L)")
    }
}

/// Ассистент — внизу панели: открывает чат справа в любом разделе (⌥⌘A);
/// на домашней раскрывает чат над письмом.
private struct AssistantCircle: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var hovered = false

    var body: some View {
        Button { withAnimation(Motion.move) { model.assistantOpen.toggle() } } label: {
            Image(systemName: "bubble.left.and.text.bubble.right")
                .font(.title3)
                .foregroundStyle(model.assistantOpen || hovered ? Color.accentColor : .primary)
                .frame(width: SectionSidebar.button, height: SectionSidebar.button)
                .controlGlass(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(ToolbarPressStyle())
        .keyboardFocusRing()
        .onHover { inside in withAnimation(Motion.quick) { hovered = inside } }
        .labelHelp(model.assistantOpen ? String(localized: "Закрыть чат с ассистентом (⌥⌘A)")
                                       : String(localized: "Чат с ассистентом (⌥⌘A)"))
        .tourSpot(.assistantButton)
    }
}

/// Настройки — внизу панели разделов, как в системных приложениях.
private struct SettingsCircle: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var hovered = false

    var body: some View {
        Button { SettingsWindow.show(model: model) } label: {
            Image(systemName: "gearshape")
                .font(.title3)
                .foregroundStyle(hovered ? Color.accentColor : .primary)
                .frame(width: SectionSidebar.button, height: SectionSidebar.button)
                .controlGlass(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(ToolbarPressStyle())
        .keyboardFocusRing()
        .onHover { inside in withAnimation(Motion.quick) { hovered = inside } }
        .labelHelp(String(localized: "Настройки (⌘,)"))
    }
}

// MARK: - Страница раздела

/// Сколько места снизу занимает парящая капсула — виды без прокрутки
/// (сетка месяца) оставляют его пустым, чтобы капсула не легла на дни.
private struct CapsuleInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var capsuleInset: CGFloat {
        get { self[CapsuleInsetKey.self] }
        set { self[CapsuleInsetKey.self] = newValue }
    }
}

/// Раздел целиком: строка с названием на месте заголовка окна и содержимое
/// до низа окна. Капсула парит над ним внизу, посередине: панели тянутся
/// до низа, их прокрутки оставляют под ней место (`contentMargins`; у
/// горизонтальных полосок оно снято), сетка месяца — по `capsuleInset`.
/// Безопасная область не подошла: она поднимала и подложки панелей.
struct SectionPage<Content: View, Trailing: View>: View {
    @EnvironmentObject private var model: AppModel
    let section: AppSection
    var capsule: SectionCapsule?
    let trailing: Trailing
    let content: Content

    init(_ section: AppSection, capsule: SectionCapsule? = nil,
         @ViewBuilder trailing: () -> Trailing = { EmptyView() },
         @ViewBuilder content: () -> Content) {
        self.section = section
        self.capsule = capsule
        self.trailing = trailing()
        self.content = content()
    }

    static var assistantWidth: CGFloat { 420 }

    var body: some View {
        VStack(spacing: MainView.gap) {
            HStack(spacing: Space.lg) {
                Text(section.title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                trailing
                CreateButton().tourSpot(.create)
            }
            .controlGlassGroup()
            .padding(.horizontal, Space.sm)
            .padding(.leading, MainView.barLeading)
            .frame(height: MainView.barHeight)
            // Пустые места строки двигают окно — как заголовок.
            .background(Color.clear.windowDragArea())
            .zIndex(2)
            GeometryReader { area in
                let sidePanelOpen = model.assistantOpen || model.dayCalendarOpen
                let narrow = area.size.width < (section == .mail ? 1240 : 1040)
                let width = narrow ? area.size.width : Self.assistantWidth
                ZStack(alignment: .trailing) {
                    VStack(spacing: Space.sm) {
                        content
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .environment(\.capsuleInset, 0)
                        if let capsule {
                            capsule.padding(.vertical, Space.xs)
                        }
                    }
                    .padding(.trailing, sidePanelOpen && !narrow ? width + MainView.gap : 0)
                    .allowsHitTesting(!sidePanelOpen || !narrow)
                    .accessibilityHidden(sidePanelOpen && narrow)
                    .opacity(sidePanelOpen && narrow ? 0 : 1)
                    if sidePanelOpen {
                        if model.assistantOpen {
                            AssistantChatView(session: model.assistant, ai: model.ai)
                                .background(narrow ? Color(nsColor: .windowBackgroundColor) : .clear)
                                .background(Panel())
                                .clipShape(RoundedRectangle(cornerRadius: Panel.radius, style: .continuous))
                                .frame(width: width)
                                .tourSpot(.assistant)
                                .transition(Motion.panelTransition)
                        }
                        if model.dayCalendarOpen {
                            DayCalendarPanel()
                                .background(narrow ? Color(nsColor: .windowBackgroundColor) : .clear)
                                .background(Panel())
                                .clipShape(RoundedRectangle(cornerRadius: Panel.radius, style: .continuous))
                                .frame(width: width)
                                .transition(Motion.panelTransition)
                        }
                    }
                }
            }
            .animation(Motion.move, value: model.assistantOpen)
            .animation(Motion.move, value: model.dayCalendarOpen)
        }
        .padding(MainView.gap)
    }
}

// MARK: - Капсула внизу раздела

/// Кнопка капсулы. `segment` — вид раздела: выбранный под ползунком,
/// и ряд можно провести мышью. Иначе — переключатель или действие.
struct CapsuleItem: Identifiable {
    let id: String
    let title: String
    var symbol: String?
    var selected = false
    var segment = true
    var help: String?
    let action: () -> Void
}

/// Капсула внизу раздела для переключения его видов.
/// Одно стекло на всю капсулу; кнопки внутри — без своего, выбранный
/// вид — под ползунком (`GlassSlider`).
struct SectionCapsule: View {
    let leading: [CapsuleItem]
    let trailing: [CapsuleItem]
    static let height: CGFloat = 44
    /// Кнопка капсулы и «+»: по 4 от края капсулы сверху, снизу и с боков —
    /// скругления кнопок и капсулы концентричны.
    static let button: CGFloat = ControlMetrics.primaryAction
    static var inset: CGFloat { (height - button) / 2 }

    private var items: [CapsuleItem] { leading + trailing }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(compact: false)
            bar(compact: true)
            Menu {
                ForEach(items) { item in
                    Button(action: item.action) {
                        Label(item.title, systemImage: item.selected ? "checkmark" : item.symbol ?? "circle")
                    }
                }
            } label: {
                Label(items.first { $0.segment && $0.selected }?.title ?? String(localized: "Режим просмотра"),
                      systemImage: "slider.horizontal.3")
                    .lineLimit(1)
            }
            .glassMenuField()
        }
    }

    private func bar(compact: Bool) -> some View {
        GlassSlider(axis: .horizontal,
                    selection: items.first { $0.segment && $0.selected }?.id,
                    onGlass: true,
                    select: { id in items.first { $0.id == id }?.action() }) {
            HStack(spacing: Space.xxs) {
                ForEach(items) { CapsuleButton(item: $0, compact: compact) }
            }
        }
        .glassBar(height: Self.height)
        .fixedSize()
    }

}

/// Выбранный вид — жирным на ползунке; включённый переключатель — своей
/// подложкой; текст обычного цвета (как фильтр «Все / Уведомления»).
private struct CapsuleButton: View {
    let item: CapsuleItem
    var compact = false
    @ViewState private var hovered = false

    var body: some View {
        let own = !item.segment && item.selected
        Button(action: item.action) {
            HStack(spacing: Space.sm) {
                if let symbol = item.symbol {
                    Image(systemName: symbol)
                }
                if !compact || item.symbol == nil { Text(item.title).lineLimit(1).fixedSize() }
            }
            .font(.body.weight(item.selected ? .semibold : .regular))
            .padding(.horizontal, compact ? Space.sm : Space.xl)
            .frame(minWidth: SectionCapsule.button, minHeight: SectionCapsule.button)
            .background(Capsule().fill(own ? Fill.accentSoft : hovered && !item.selected ? Fill.hover : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(ToolbarPressStyle())
        .sliderItem(item.segment ? AnyHashable(item.id) : nil)
        .onHover { inside in withAnimation(Motion.quick) { hovered = inside } }
        .labelHelp(item.help ?? item.title)
        .keyboardFocusRing()
        .accessibilityAddTraits(item.selected ? .isSelected : [])
    }
}

/// «+» — круг в цвете акцента: главное действие раздела. В календаре его
/// можно утащить на день или час — как «Создать»: не `Button`, у кнопки
/// мышь уходит в нажатие и потащить нельзя.
struct PlusButton: View {
    let help: String
    var draggable = false
    var pulse = 0
    /// Несут обратно — красный крестик: «отпустите, и ничего не будет».
    var returning = false
    let action: () -> Void
    @ViewState private var hovered = false
    @Environment(\.controlActiveState) private var active

    private var circle: some View {
        let tint = returning ? Palette.danger : Color.accentColor
        return Image(systemName: returning ? "xmark" : "plus")
            .font(.title3.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: SectionCapsule.button, height: SectionCapsule.button)
            // В фоновом окне macOS обесцвечивает стекло. Белый плюс терялся на сером.
            .background(Circle().fill(active == .key ? Color.clear : tint.opacity(Alpha.edge)))
            .controlGlass(in: Circle(), tint: tint)
            .controlGlassGroup()
            .brightness(hovered ? 0.08 : 0)
            // Жест нажатия конкурировал бы с перетаскиванием на календарь.
            .keyframeAnimator(initialValue: CGFloat(1), trigger: pulse) { content, scale in
                content.scaleEffect(scale)
            } keyframes: { _ in
                CubicKeyframe(Motion.pressedScale, duration: Motion.pressDuration)
                SpringKeyframe(1, spring: Motion.buttonSpring)
            }
            .contentShape(Circle())
            .onHover { inside in withAnimation(Motion.quick) { hovered = inside } }
    }

    var body: some View {
        if draggable {
            circle
                .onTapGesture(perform: action)
                .actsAsButton(help, action: action)
                .draggable(AppModel.newItemURL) { NewItemDragPreview() }
                .help(returning ? String(localized: "Отпустите здесь — ничего не создастся")
                                : String(localized: "\(help). Или перетащите на день или час — встреча начнётся там, где отпустите"))
        } else {
            Button(action: action) { circle }
                .buttonStyle(ToolbarPressStyle())
                .labelHelp(help)
        }
    }
}
