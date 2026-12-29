import SwiftUI
import TrudaybookCore
import TrudaybookMail

extension Notification.Name {
    /// Заметку правили: в `userInfo["key"]` — её ключ, отправитель — редактор.
    static let noteEdited = Notification.Name("TrudaybookNoteEdited")
    static let openDraftInWindow = Notification.Name("TrudaybookOpenDraftInWindow")
}

/// Параметры запуска. Отладочные — для проверки интерфейса без аккаунтов.
enum MailReadMode: String, CaseIterable {
    case selection, manual, delay
}

enum MailFolderCountMode: String, CaseIterable {
    case unread, total

    func count(_ folder: MailFolder) -> Int? {
        switch self {
        case .unread: folder.unreadCount
        case .total: folder.totalCount
        }
    }

    func label(_ count: Int) -> String {
        switch self {
        case .unread: String(localized: "Непрочитанные: \(count)")
        case .total: String(localized: "Всего писем: \(count)")
        }
    }
}

struct ListMailPreview: Sendable {
    let text: String
    let mentionsMe: Bool
}

struct MailReadExposure: Hashable {
    let id: String
    let ready: Bool
    let mode: MailReadMode
    let seconds: Int
}

struct LaunchOptions {
    /// Тестовые почта и календарь, без запроса доступов.
    var demo = false
    /// Подменённое «сейчас»: `--now "2026-09-23 14:30"`. Часы идут дальше от него.
    var fixedNow: Date?
    /// Снять окно в PNG и выйти: `--snapshot /путь/кадр.png`.
    var snapshotPath: String?
    /// Дашборд для снимка: --dashboard-preview workspace|widgets|editor|calls.
    var dashboardPreview: String?
    var todayPreview: String?
    var notesPreview: String?
    var demoDraftFailure = false
    /// Выбрать первый элемент этого вида перед снимком: `--select mail|event|reminder`.
    var select: ItemKind?
    /// Открыть редактор ответа на выбранный элемент.
    var reply = false
    /// Открыть папку в нижнем списке: `--list Sent`.
    var list: String?
    /// Набрать строку поиска: `--search отчёт`.
    var search: String?
    /// Открыть окно настроек перед снимком: `--settings mail|calendars|exchange`.
    var settings: String?
    /// В тестовом режиме — два тестовых ящика вместо одной тестовой почты.
    var twoBoxes = false
    /// Открыть окно создания: `--new mail|event|reminder`.
    var new: String?
    /// Открыть редактор выбранной встречи: `--edit`.
    var edit = false
    /// Номера недель в календаре месяца: `--weeks`.
    var weekNumbers = false
    /// Подпись тестовой почты: `--signature "текст"`.
    var signature: String?
    /// Сортировка списка по приоритету: `--sort-priority`.
    var sortByPriority = false
    /// Фон «сияние» в главном окне: `--aurora`.
    var aurora = false
    /// `--shift N` (с `--demo`) — листнуть день N раз (минус — назад), как ⌘] и ⌘[.
    var shift = 0
    /// Фон для снимка: `--background gradient|color|system` или имя градиента («Закат»).
    var backgroundKind: String?
    /// Кнопка панели действий «под курсором» — для снимка: `--hover archive`.
    var hoverAction: String?
    /// Размер окна для снимка: `--size 1512x949`.
    var windowSize: CGSize?
    /// Недельный вид: `--week`, только рабочие дни — `--work-week`.
    var week = false
    var workWeek = false
    /// Заготовка новой встречи, как будто «+» держат над этим временем
    /// выбранного дня: `--drop-preview 15:30` — для снимка.
    var dropPreview: String?
    /// Таймлайн «тащат» за ручку на столько точек: `--timeline-drag 300` — для снимка.
    var timelineDrag: Double?
    /// Окно встречи сразу с выбором ссылки на созвон: `--link-picker` — для снимка.
    var linkPicker = false
    /// Чат с ассистентом открыт: `--assistant`; `--ask "вопрос"` — и задан вопрос
    /// (настоящая просьба к местной модели; снимок ждёт ответа).
    var assistant = false
    var ask: String?
    /// Связь с Trunook в тестовом режиме: плашки ложатся в папку
    /// `~/Library/Caches/TrudaybookDemo/trunook-inbox`, а не в вырез.
    var trunookProbe = false
    /// Сводка и команды тестового режима — в настоящих папках Trudaybook.
    var trunookRealFolders = false
    /// Снимки для README: без таблички «Тестовый режим» — `--showcase`.
    var showcase = false
    /// Тестовый режим с настоящим прогнозом из файла Trunook: `--real-weather`.
    var realWeather = false
    /// Режим недели для снимка: `--week-mode events|mail|weather`.
    var weekMode: String?
    /// Готовый текст ответа (как от помощника Trunook): `--reply --prefill "…"`.
    var prefill: String?
    /// Настоящая проверка обновлений в тестовом режиме, сразу после запуска:
    /// `--update-probe`, с подменённой своей версией — `--pretend-version 0.0.9`.
    var updateProbe = false
    var pretendVersion: String?
    /// Готовое обновление без сети — для снимка: `--update-preview 0.2.0`.
    var updatePreview: String?
    /// Раскрыть пересказ выбранного письма перед снимком: `--summary`.
    var summary = false
    /// Разметить «Не разобрано» моделью Trunook сразу после запуска: `--label-mail`.
    var labelMail = false
    /// Погода темы «Небо» для снимка: `--sky-weather rain|snow|clear|…`.
    var skyWeather: SkyScene.Weather?
    /// Сезонные украшения неба для снимка: `--season winter|spring|summer|autumn`.
    var season: SkyScene.Season?
    /// Окно заметки перед снимком: `--note day|week|month`.
    var note: NotePeriod?
    /// Сразу подготовить повестку или итоги в окне заметки моделью Trunook:
    /// `--note day --agenda`, `--note week --digest`. `--agenda-offline` —
    /// повестка без Trunook (снимок раскладки).
    var agenda = false
    var agendaOffline = false
    /// Выбранное письмо — в отдельном окне перед снимком: `--select mail --letter`.
    var letter = false
    /// Письмо из карточки ассистента — в отдельном окне: `--compose-window`.
    var composeWindow = false
    /// Набранное в поле чата — для снимка: `--assistant --chat-input "текст"`.
    var chatInput: String?
    /// Нажатая плитка чата — для снимка: `--tile retell` (снимок ждёт ответа).
    var tile: String?
    /// Панель телефона открыта: `--phone`.
    var phone = false
    /// Панель «Календарь дня» открыта — для снимка: `--day-calendar`.
    var dayCalendar = false
    /// Входящий звонок в тестовом режиме — окно и звонок: `--incoming-call`.
    var incomingCall = false
    /// Разговор в тестовом режиме — для снимка панели: `--phone-call`.
    var phoneCall = false
    /// Текст в поле ответа мессенджера перед снимком: `--select mail --message "…"`.
    var conversationMessage: String?
    /// Тестовые вложения у нового письма или ответа в мессенджере: `--attach`.
    var attach = false
    static var demoAttachments: [MailBody.Attachment] {
        let sample = Data("Trudaybook\n".utf8)
        return [
            .init(name: "Budget-Q4.xlsx", size: 48_200,
                  mimeType: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", data: sample),
            .init(name: "Contract.pdf", size: 312_000, mimeType: "application/pdf", data: sample),
        ]
    }
    /// Пропущенные звонки в тестовом режиме — плитка слева: `--missed 2`.
    var missed = 0
    /// `--meeting-alert advance|start|fullscreen` — окно на демоданных.
    var meetingAlertPreview: String?
    /// `--mail-alert single|batch|private` — окно почты на демоданных.
    var mailAlertPreview: String?
    /// Письмо из файла `.eml` — отдельным окном: `--open-file /путь/письмо.eml`.
    var openFile: String?
    /// Выделить первые N строк списка, как ⇧-щелчком: `--multi 3`.
    var multi: Int?
    /// Модель окна обучения: тестовые данные в том же процессе, что и
    /// настоящая почта, — общего (уведомления, Trunook) она не трогает.
    var tour = false
    /// Окно обучения на этом шаге перед снимком: `--tour 3`.
    var tourStep: Int?
    /// Окошко значка в строке меню перед снимком: `--menubar`.
    var menubar = false
    /// `--shortcuts` — окно «Сочетания клавиш».
    var shortcuts = false
    /// Все диалоги списка раскрыты: `--open-threads` (с `-groupThreads YES`).
    var openThreads = false
    /// Обзор года открыт: `--year`.
    var year = false
    /// Ответ сразу просит шаблон у местной модели.
    var template = false
    var rewriteSample: ModelPrompts.Rewrite?
    var subjectSample = false
    var reviewSample: String?
    /// `--drag-probe x,y` (только с `--demo`) — нажать и повести мышь в точке
    /// окна (сверху слева, в точках); в журнале видно, начался ли сеанс
    /// перетаскивания. Сам бросок так не проверить: сеанс следит за
    /// настоящим курсором.
    var dragProbe: String?
    /// `--drag-probe-inactive` — тащить в неактивном окне (не выводить его вперёд).
    var dragProbeInactive = false
    /// `--scroll-probe x,y,dy` — прокрутка колёсиком в точке окна (сверху слева).
    var scrollProbe: String?
    /// `--click-probe x,y` — щелчок в точке окна (сверху слева); в журнале —
    /// что после него выбрано.
    var clickProbe: String?
    /// `--key-probe "текст,esc,cmd+z"` — нажатия клавиш по очереди (`KeyProbe`).
    var keyProbe: String?
    /// Только имена встроенных примеров. Текст захвата не попадает в аргументы процесса.
    var captureSample: String?
    /// Повторяем изменение размеров тестового окна и замеряем время кадров.
    var resizeProbe = false
    var mailSwitchProbe = false
    var interactionProbe = false
    var probeRows: Int?
    /// Кнопка поиска для снимка: `--search-scope from|to|cc`.
    var searchScope: MailSearchQuery.Scope?
    /// `--section mail|calendar|home|notes|phone` — открытый раздел окна.
    var section: AppSection?
    /// `--calendar year|month|week|day` — раздел «Календарь» с этим видом.
    var calendarSpan: AppModel.CalendarSpan?
    /// `--appearance light|dark` — светлое или тёмное окно для снимков README,
    /// как бы ни была настроена система.
    var appearance: String?

    static func parse(_ arguments: [String]) -> LaunchOptions {
        var options = LaunchOptions()
        var iterator = arguments.dropFirst().makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--demo": options.demo = true
            case "--notes-preview": options.notesPreview = iterator.next()
            case "--reply": options.reply = true
            case "--two-boxes": options.twoBoxes = true
            case "--edit": options.edit = true
            case "--weeks": options.weekNumbers = true
            case "--sort-priority": options.sortByPriority = true
            case "--open-threads": options.openThreads = true
            case "--year": options.year = true
            case "--aurora": options.aurora = true
            // Горизонтального таймлайна больше нет; флаг принимаем, чтобы
            // старые команды снимков не ломались.
            case "--vertical": break
            case "--shift": options.shift = iterator.next().flatMap { Int($0) } ?? 0
            case "--week": options.week = true
            case "--drop-preview": options.dropPreview = iterator.next()
            case "--timeline-drag": options.timelineDrag = iterator.next().flatMap(Double.init)
            case "--link-picker": options.linkPicker = true
            case "--assistant": options.assistant = true
            case "--phone": options.phone = true
            case "--day-calendar": options.dayCalendar = true
            case "--incoming-call": options.incomingCall = true
            case "--message": options.conversationMessage = iterator.next()
            case "--attach": options.attach = true
            case "--missed": options.missed = iterator.next().flatMap(Int.init) ?? 1
            case "--phone-call":
                options.phone = true
                options.phoneCall = true
            case "--ask":
                options.assistant = true
                options.ask = iterator.next()
            case "--work-week": options.week = true; options.workWeek = true
            case "--trunook-probe": options.trunookProbe = true
            case "--prefill": options.prefill = iterator.next()
            case "--trunook-real-folders": options.trunookRealFolders = true
            case "--week-mode": options.weekMode = iterator.next()
            case "--real-weather": options.realWeather = true
            case "--showcase": options.showcase = true
            case "--update-probe": options.updateProbe = true
            case "--pretend-version": options.pretendVersion = iterator.next()
            case "--update-preview": options.updatePreview = iterator.next()
            case "--summary": options.summary = true
            case "--template": options.template = true
            case "--rewrite": options.rewriteSample = iterator.next().flatMap(ModelPrompts.Rewrite.init(rawValue:))
            case "--suggest-subject": options.subjectSample = true
            case "--check-mail": options.reviewSample = iterator.next()
            case "--drag-probe": options.dragProbe = iterator.next()
            case "--drag-probe-inactive": options.dragProbeInactive = true
            case "--click-probe": options.clickProbe = iterator.next()
            case "--key-probe": options.keyProbe = iterator.next()
            case "--meeting-alert": options.meetingAlertPreview = iterator.next()
            case "--mail-alert": options.mailAlertPreview = iterator.next()
            case "--capture-sample": options.captureSample = iterator.next()
            case "--resize-probe": options.resizeProbe = true
            case "--mail-switch-probe": options.mailSwitchProbe = true
            case "--interaction-probe": options.interactionProbe = true
            case "--probe-rows": options.probeRows = iterator.next().flatMap(Int.init)
            case "--scroll-probe": options.scrollProbe = iterator.next()
            case "--search-scope": options.searchScope = iterator.next().flatMap(MailSearchQuery.Scope.init(rawValue:))
            case "--label-mail": options.labelMail = true
            case "--note": _ = iterator.next(); options.note = .day
            case "--agenda": options.agenda = true
            case "--season": options.season = iterator.next().flatMap(SkyScene.Season.init(rawValue:))
            case "--sky-weather": options.skyWeather = iterator.next().flatMap(SkyScene.Weather.init(rawValue:))
            case "--agenda-offline": options.agendaOffline = true
            case "--letter": options.letter = true
            case "--compose-window": options.composeWindow = true
            case "--tile":
                options.assistant = true
                options.tile = iterator.next()
            // Без `--assistant` — в свёрнутом поле над письмом.
            case "--chat-input": options.chatInput = iterator.next()
            case "--open-file": options.openFile = iterator.next()
            case "--multi": options.multi = iterator.next().flatMap(Int.init)
            case "--tour": options.tourStep = iterator.next().flatMap(Int.init) ?? 0
            case "--menubar": options.menubar = true
            case "--shortcuts": options.shortcuts = true
            case "--background": options.backgroundKind = iterator.next()
            case "--hover": options.hoverAction = iterator.next()
            case "--size":
                let parts = (iterator.next() ?? "").split(separator: "x").compactMap { Double($0) }
                if parts.count == 2 { options.windowSize = CGSize(width: parts[0], height: parts[1]) }
            case "--signature": options.signature = iterator.next()?.replacingOccurrences(of: "\\n", with: "\n")
            case "--new": options.new = iterator.next()
            case "--now":
                if let value = iterator.next() {
                    let formatter = DateFormatter()
                    formatter.dateFormat = "yyyy-MM-dd HH:mm"
                    options.fixedNow = formatter.date(from: value)
                }
            case "--snapshot": options.snapshotPath = iterator.next()
            case "--dashboard-preview": options.dashboardPreview = iterator.next()
            case "--today-preview": options.todayPreview = iterator.next()
            case "--draft-failure": options.demoDraftFailure = true
            case "--select": options.select = iterator.next().flatMap(ItemKind.init(rawValue:))
            case "--list": options.list = iterator.next()
            case "--search": options.search = iterator.next()
            case "--settings": options.settings = iterator.next()
            case "--section": options.section = iterator.next().flatMap(AppSection.init(rawValue:))
            case "--appearance": options.appearance = iterator.next()
            case "--calendar":
                options.section = .calendar
                options.calendarSpan = iterator.next().flatMap(AppModel.CalendarSpan.init(rawValue:))
            default: break
            }
        }
        if !options.demo || options.snapshotPath == nil { options.reviewSample = nil }
        return options
    }
}

@MainActor
final class AppModel: ObservableObject {
    let notesSectionState = NotesSectionModel()
    @Published var createFocusRequest = 0
    /// При фокусе раскрытия стрелки и Return принадлежат панели создания.
    var createKeyboardFocused = false
    @Published private(set) var day: Date
    @Published private(set) var dayItems: [TimelineItem] = []
    /// Сколько разобранных писем дня спрятано с таймлайна (`hideResolvedMail`):
    /// счётчик «Почта · N из M» считает и их.
    @Published private(set) var hiddenDayMail = 0
    /// Разобранные письма (в архиве, отвеченные, отмеченные) — не на таймлайне.
    /// В «Не разобрано» их и так нет; отложенные остаются.
    @Published var hideResolvedMail: Bool = UserDefaults.standard.bool(forKey: "hideResolvedMail") {
        didSet {
            guard hideResolvedMail != oldValue else { return }
            if !options.demo { UserDefaults.standard.set(hideResolvedMail, forKey: "hideResolvedMail") }
            recompute()
        }
    }
    @Published private(set) var unresolved: [TimelineItem] = []
    @Published private(set) var states: [String: LocalState] = [:]
    @Published private(set) var now: Date
    @Published var selectedID: String? {
        didSet {
            guard selectedID != oldValue else { return }
            // Перенос меняет только серверный номер. Не сбрасываем тело,
            // фокус ввода и ручную пометку непрочитанного письма.
            if updatingChatSelection { return }
            resetChatContext()
            pendingSectionSelection = nil
            if clickedSelectionID != selectedID { clickedSelectionID = nil }
            if showsDashboard, dashboardListOpen, oldValue == nil, let selectedID {
                let order = visibleListItems.map(\.id)
                dashboardReaderOrder = order.contains(selectedID) ? order : []
            }
            if selectedID == nil { dashboardReaderOrder = [] }
            if detachedDashboardItem?.id != selectedID { detachedDashboardItem = nil; detachedDashboardInbox = false }
            if let selectedID { manualReadSuppression.remove(selectedID) }
            if selectedID != nil, phoneOpen { phoneOpen = false }
            // На домашней выбранное — в правой панели: календарь дня ей
            // уступает место, как телефон. В остальных разделах он остаётся.
            if selectedID != nil, section == .home, dayCalendarOpen { dayCalendarOpen = false }
            if !multiSelection.isEmpty { multiSelection = [] }
            selectionAnchor = nil
            if draft != nil { draft = nil }
            loadBody()
        }
    }
    /// Несколько выделенных строк списка (⇧ — подряд, ⌘ — по одной);
    /// пусто — выбран один `selectedID`. Правая панель тогда показывает
    /// действия над всеми сразу.
    @Published private(set) var multiSelection: Set<String> = []
    /// От какой строки тянется выделение с ⇧; `nil` — от `selectedID`.
    private var selectionAnchor: String?
    private var clickedSelectionID: String?
    /// Подвижный край выделения — его двигают ⇧↑ и ⇧↓.
    private var selectionEdge: String?
    @Published var mailReadMode = MailReadMode(rawValue: UserDefaults.standard.string(forKey: "mailReadMode") ?? "") ?? .selection {
        didSet { if !options.demo { UserDefaults.standard.set(mailReadMode.rawValue, forKey: "mailReadMode") } }
    }
    @Published var mailFolderCountMode = MailFolderCountMode(rawValue: UserDefaults.standard.string(forKey: "mailFolderCountMode") ?? "") ?? .unread {
        didSet { if !options.demo { UserDefaults.standard.set(mailFolderCountMode.rawValue, forKey: "mailFolderCountMode") } }
    }
    @Published var mailReadDelay = UserDefaults.standard.object(forKey: "mailReadDelay") == nil
        ? 5 : UserDefaults.standard.integer(forKey: "mailReadDelay") {
        didSet {
            let clamped = min(3600, max(1, mailReadDelay))
            if mailReadDelay != clamped { mailReadDelay = clamped }
            if !options.demo { UserDefaults.standard.set(mailReadDelay, forKey: "mailReadDelay") }
        }
    }
    var readDelaySeconds: Int { min(3600, max(1, mailReadDelay)) }
    @Published private var pendingReadFlags: [String: Bool] = [:]
    private var readWorkers: [String: Task<Void, Never>] = [:]
    private var manualReadSuppression: Set<String> = []
    /// Письма, отправленные в «Корзину»: скрыты сразу, не дожидаясь сервера.
    private var trashed: Set<String> = []
    /// История отмены главного окна (⌘Z): архив, корзина, перенос,
    /// приоритет, отметки, цвет. Меню «Правка» берёт её у модели
    /// (`UndoMenuTarget`); поля ввода ведут свою.
    let undo = AppUndoManager()
    /// Плашка «… · Отменить» внизу окна — после архива и корзины.
    @Published private(set) var undoNotice: UndoNotice?
    /// Плашка заведена в этом же нажатии (до конца прохода цикла событий).
    private var noticeGroupOpen = false
    /// Переносы писем на сервере, которые ещё ждут отмены: ключ — что
    /// переносится, `run` — сам перенос.
    private var pendingServer: [String: (task: Task<Void, Never>, run: @MainActor () async -> Void)] = [:]
    /// Масштаб шкалы: час дня — половина этого числа по высоте (неделя —
    /// своя доля). Сам подбирается под высоту таймлайна (`fitTimeline`),
    /// пока масштаб не меняли руками.
    @Published var hourWidth: Double = 120
    /// Масштаб меняли руками (⌘=/⌘−, щипок) — подбор под окно не вмешивается,
    /// пока не сменят «Показывать часов».
    private var zoomedByHand = false
    /// Высота видимой части шкалы — от таймлайна, для подбора масштаба.
    private var timelineViewport: Double = 0
    /// Сильнее не отдалить: сутки уже целиком в окне (00 сверху, 23 снизу) —
    /// дальше под сеткой осталось бы пустое место без линий. Ставит видимая
    /// шкала (день или неделя) по своей высоте.
    @Published private(set) var hourWidthFloor: Double = TimelineScale.minHourWidth

    func updateTimelineViewport(height: Double) {
        guard height > 0 else { return }
        let floor = min(max(height / 12, TimelineScale.minHourWidth), TimelineScale.maxHourWidth)
        if abs(floor - hourWidthFloor) > 0.5 { hourWidthFloor = floor }
        if zoomedByHand {
            if hourWidth < hourWidthFloor { hourWidth = hourWidthFloor }
            timelineViewport = height
        } else {
            fitTimeline(height: height)
        }
    }
    /// Рабочий день — светлый участок шкалы; остальное чуть темнее.
    @Published var workStart = AppModel.storedInt("workDayStart", default: 8) {
        didSet { if !options.demo { UserDefaults.standard.set(workStart, forKey: "workDayStart") } }
    }
    @Published var workEnd = AppModel.storedInt("workDayEnd", default: 19) {
        didSet { if !options.demo { UserDefaults.standard.set(workEnd, forKey: "workDayEnd") } }
    }
    /// Сколько часов видно на шкале дня и недели без прокрутки. По умолчанию
    /// 8 — рабочий день; при 12 часах встреча в час — одна строка.
    @Published var visibleHours = AppModel.storedInt("timelineVisibleHours", default: 8) {
        didSet {
            if !options.demo { UserDefaults.standard.set(visibleHours, forKey: "timelineVisibleHours") }
            zoomedByHand = false
            fitTimeline(height: timelineViewport)
        }
    }
    /// Число из настроек. `integer(forKey:)`, а не `as? Int`: из аргументов
    /// запуска (`-workDayStart 9`, снимки) значение приходит строкой.
    static func storedInt(_ key: String, default value: Int) -> Int {
        UserDefaults.standard.object(forKey: key) == nil ? value : UserDefaults.standard.integer(forKey: key)
    }
    /// Таймлайн под списком писем, месяцем и заметкой, а не над ними.
    /// Каждый запуск начинается с выбранного главного экрана.
    @Published var section: AppSection = .home
    private var sectionSelections: [AppSection: String] = [:]
    private var sectionDays: [AppSection: Date] = [:]
    private var sectionMailContexts: [AppSection: (list: ListMode, search: String, scope: MailSearchQuery.Scope, label: MailLabel?)] = [:]
    private var pendingSectionSelection: (section: AppSection, id: String)?

    func rememberSectionSelection() {
        sectionSelections[section] = selectedID
        pendingSectionSelection = nil
        if section == .home || section == .calendar { sectionDays[section] = day }
        if section == .mail || (section == .home && !dashboardHome) {
            sectionMailContexts[section] = (listMode, searchText, searchScope, labelFilter)
        }
    }

    func restoreSectionSelection() {
        if let day = sectionDays[section] { show(day: day) }
        if let context = sectionMailContexts[section], section == .mail || (section == .home && !dashboardHome) {
            show(list: context.list)
            searchText = context.search
            searchScope = context.scope
            labelFilter = context.label
        }
        guard let id = sectionSelections[section] else { return }
        pendingSectionSelection = (section, id)
        restorePendingSelection()
    }

    private func restorePendingSelection() {
        guard let pending = pendingSectionSelection, pending.section == section,
              selectedID == nil, draft == nil, let item = item(pending.id) else { return }
        guard section == .home || (section == .mail && item.kind == .mail)
                || (section == .calendar && item.kind != .mail) else { return }
        selectedID = pending.id
    }

    /// Явный выбор из общей шкалы открывает раздел, где объекту есть место.
    func selectTimelineItem(_ item: TimelineItem) {
        if section != .home {
            let target: AppSection = item.kind == .mail ? .mail : .calendar
            if target != section {
                show(target, restore: false)
                if target == .calendar { dayCalendarOpen = false; show(day: item.time) }
            }
        }
        selectedID = item.id
    }
    @Published var dashboardHome = UserDefaults.standard.object(forKey: "dashboardHome") == nil || UserDefaults.standard.bool(forKey: "dashboardHome") {
        didSet {
            if !options.demo { UserDefaults.standard.set(dashboardHome, forKey: "dashboardHome") }
            if dashboardHome != oldValue {
                clearRelated()
                dashboardListOpen = false
                dashboardAllUnread = false
                dashboardWidgetCallFilter = nil
                dashboardSearch = ""
            }
        }
    }
    var showsTodayQueue: Bool { section == .home && dashboardHome }
    @Published var savedFiltersOpen = false
    /// Сохранённые почтовые выборки теперь открываются внутри «Почты».
    var showsDashboard: Bool { section == .mail && savedFiltersOpen }

    func showSavedFilters() {
        guard draft == nil else { return }
        if section != .mail { show(.mail, restore: false) }
        closeDashboardList()
        savedFiltersOpen = true
    }

    func hideSavedFilters() {
        guard draft == nil else { return }
        closeDashboardList()
        savedFiltersOpen = false
        deactivateDashboard()
    }

    private static let todayGuideKey = "todayGuide"
    @Published var todayGuide = TodayGuide() {
        didSet {
            guard !options.demo, todayGuide != oldValue, let data = try? JSONEncoder().encode(todayGuide) else { return }
            UserDefaults.standard.set(data, forKey: Self.todayGuideKey)
        }
    }

    private func configureTodayGuide() {
        if options.demo {
            if options.todayPreview == "setup" || options.todayPreview == "setup-mail" {
                todayGuide = TodayGuide(newUser: true)
                if options.todayPreview == "setup" {
                    phone.enabled = false
                    phone.update(SIPAccount(), password: nil)
                }
            }
            return
        }
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.todayGuideKey),
           let saved = try? JSONDecoder().decode(TodayGuide.self, from: data) {
            todayGuide = saved
        } else if !defaults.bool(forKey: TourWindow.shownKey) {
            // Обучение меняет свой флаг уже при открытии. Сохраняем признак
            // нового профиля заранее, даже если главное окно пока в фоне.
            todayGuide = TodayGuide(newUser: true)
        }
    }

    func visitToday() -> TodayGuide.Tip? {
        let preview = options.demo ? options.todayPreview.flatMap(TodayGuide.Tip.init(rawValue:)) : nil
        if options.demo, preview == nil, options.todayPreview != "setup", options.todayPreview != "setup-mail" { return nil }
        var guide = todayGuide
        let tip = guide.visit(now: now, calendar: calendar, firstTip: preview ?? .search)
        if guide != todayGuide { todayGuide = guide }
        return tip
    }

    @Published private(set) var todayAgenda: [TimelineItem] = []
    @Published private(set) var todayAgendaDate: Date?
    private var todayAgendaGeneration = 0
    @Published private(set) var todayPinnedHistory: [TimelineItem] = []
    @Published private(set) var todayHistoryError = false
    @Published private(set) var todayHistoryLoading = false
    @Published private(set) var todayPinnedDates: [String: Date] = [:]
    @Published private(set) var todayInvitations: [String: Invitation] = [:]
    private var seededTodayDemo = false
    private static let todayPinsKey = "today_mail_pins"

    func loadTodayAgenda() async {
        todayAgendaGeneration += 1
        let generation = todayAgendaGeneration
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        let items = decorate(await calendarSource.items(from: start, to: end))
        guard !Task.isCancelled, todayAgendaGeneration == generation, calendar.isDate(start, inSameDayAs: now) else { return }
        todayAgenda = items
        todayAgendaDate = start
        // Старую закреплённую корреспонденцию догружаем отдельно, чтобы
        // единичное дело не расширяло постоянную синхронизацию всей почты.
        guard let from = todayPinnedSince, let loadedMailFrom, from < loadedMailFrom else {
            todayPinnedHistory = []
            todayHistoryError = false
            todayHistoryLoading = false
            rebuildItemIndex()
            return
        }
        rebuildItemIndex()
        todayHistoryLoading = true
        defer { if todayAgendaGeneration == generation { todayHistoryLoading = false } }
        do {
            let history = try await mail.dashboardMessages(from: from, to: loadedMailFrom)
            guard !Task.isCancelled, todayAgendaGeneration == generation else { return }
            todayPinnedHistory = history.filter { todayPinnedDates[$0.id] != nil }
            todayHistoryError = false
            rebuildItemIndex()
        } catch {
            guard !Task.isCancelled, todayAgendaGeneration == generation else { return }
            todayHistoryError = true
        }
    }

    func todayQueue(phone: PhoneService) -> [TodayQueue.Entry] {
        if options.demo, options.todayPreview == "empty" {
            return TodayQueue.entries(now: now, calendar: calendar, calendarItems: [], mail: [], states: [:])
        }
        let marked = Set(priorities.filter { $0.value == .high }.map(\.key))
            .union(labels.filter { $0.value.label == .important && $0.value.source == .user }.map(\.key))
        let agenda = todayAgenda.map { item -> TimelineItem in
            guard let response = eventResponses[item.id], var info = item.event,
                  let index = info.attendees.firstIndex(where: \.isMe) else { return item }
            info.attendees[index].response = EventResponseBlock.attendeeResponse(response)
            var updated = item
            updated.detail = .event(info)
            return updated
        }
        return TodayQueue.entries(now: now, calendar: calendar,
                                  calendarItems: agenda + overdue,
                                  mail: (allMail + todayPinnedHistory.filter { todayPinnedDates[$0.id] != nil }).filter { !trashed.contains($0.id) }, states: states,
                                  pinnedMail: Set(todayPinnedDates.keys), markedMail: marked,
                                  invitations: todayInvitations, cancellations: todayInvitations.values.filter { $0.method == .cancel } + Array(cancellations.values),
                                  ownAddresses: mail.ownAddresses, calls: phone.enabled ? phone.book.calls : [],
                                  handledCalls: phone.book.handledMissedCallIDs ?? [])
    }

    func canPinToday(_ item: TimelineItem) -> Bool {
        guard let info = item.mail, !info.movedAway, !isMine(info.from), !EmailFile.isFileItem(item.id) else { return false }
        return status(of: item) == .open && !canReopen(item)
    }

    func toggleTodayPin(_ item: TimelineItem) {
        guard todayPinnedDates[item.id] != nil || canPinToday(item) else { return }
        let previous = todayPinnedDates[item.id]
        setTodayPin(previous == nil ? item.time : nil, id: item.id)
    }

    private func setTodayPin(_ date: Date?, id: String) {
        let previous = todayPinnedDates[id]
        var pins = todayPinnedDates
        pins[id] = date
        do {
            let data = try JSONEncoder().encode(pins)
            try store.setMeta(Self.todayPinsKey, String(decoding: data, as: UTF8.self))
            todayPinnedDates = pins
            registerUndo(String(localized: "Сегодня")) { $0.setTodayPin(previous, id: id) }
            if showsTodayQueue, let date, loadedMailFrom.map({ date < $0 }) == true { Task { await loadTodayAgenda() } }
        } catch { errorMessage = error.localizedDescription }
    }

    private var todayPinnedSince: Date? {
        todayPinnedDates.filter { id, _ in
            let state = states[id]
            let available = options.demo || (accounts.isEmpty ? id.hasPrefix("mail:demo:") : accounts.contains { id.hasPrefix("mail:\($0.id):") })
            return available && state?.archivedAt == nil && state?.answeredAt == nil && state?.doneAt == nil
        }.values.min()
    }

    @Published var dashboardFilters: [DashboardFilter] = DashboardDefaults.load() {
        didSet {
            if !options.demo, let data = try? JSONEncoder().encode(dashboardFilters) {
                UserDefaults.standard.set(data, forKey: "dashboardFilters")
            }
            if !dashboardFilters.contains(where: { $0.id == dashboardSelectedFilter }) {
                dashboardSelectedFilter = dashboardFilters.first?.id
            }
        }
    }
    @Published var dashboardSelectedFilter: UUID?
    @Published var dashboardListOpen = false
    @Published private(set) var dashboardAllUnread = false
    @Published private(set) var dashboardWidgetCallFilter: DashboardFilter?
    private var dashboardReaderOrder: [String] = []
    @Published var dashboardSearch = "" {
        didSet { if dashboardSearch != oldValue { threadDisclosure.collapsedInSearch.removeAll() } }
    }
    @Published var dashboardAscending = false
    @Published private(set) var dashboardFolderItems: [String: [TimelineItem]] = [:]
    @Published private(set) var dashboardFolderErrors: Set<String> = []
    @Published private(set) var dashboardFolderLoading = false
    private var dashboardLoadGeneration = 0
    private var dashboardLoadTask: Task<Void, Never>?
    @Published private(set) var dashboardHistoryError = false
    @Published private(set) var dashboardHistoryUpdated: Date?
    @Published private(set) var dashboardFolderUpdated: [String: Date] = [:]
    private var dashboardInboxHistory: [TimelineItem] = []
    private var loadedMailFrom: Date?
    private var detachedDashboardItem: TimelineItem?
    private var detachedDashboardInbox = false

    var dashboardFilter: DashboardFilter? {
        guard !dashboardAllUnread else { return nil }
        if let dashboardWidgetCallFilter { return dashboardWidgetCallFilter }
        return dashboardFilters.first { $0.id == dashboardSelectedFilter } ?? dashboardFilters.first
    }

    var hasKnownDashboardMail: Bool { !allMail.isEmpty || !dashboardInboxHistory.isEmpty }

    var dashboardListTitle: String {
        if relatedTarget != nil { return String(localized: "Связанные письма") }
        if dashboardAllUnread { return String(localized: "Все непрочитанные") }
        return dashboardFilter?.title ?? String(localized: "Письма")
    }

    var dashboardReaderIDs: [String] {
        guard dashboardReaderOrder.contains(selectedID ?? "") else { return [] }
        let current = Set(visibleListItems.map(\.id))
        return dashboardReaderOrder.filter { id in
            if id == selectedID || current.contains(id) { return !trashed.contains(id) && !archiving.contains(id) }
            guard relatedTarget == nil, dashboardAllUnread || dashboardFilter?.conditions.contains(.unread) == true,
                  let item = item(id), isRead(item), !trashed.contains(id), !archiving.contains(id) else { return false }
            return states[id]?.archivedAt == nil && item.mail?.movedAway != true && (states[id]?.snoozedUntil.map { $0 <= now } ?? true)
        }
    }

    func stepDashboardReader(_ step: Int) {
        let ids = dashboardReaderIDs
        guard let index = ids.firstIndex(where: { $0 == selectedID }), ids.indices.contains(index + step) else { return }
        selectedID = ids[index + step]
    }

    /// Геометрия окна и выбор письма не меняют состав почтовых выборок.
    /// Снимок зависимостей учитывает время, состояние, отметки и ящики.
    private struct MailSelectionContext: Equatable {
        let now: Date
        let states: [String: LocalState]
        let readFlags: [String: Bool]
        let labels: [String: StoredLabel]
        let priorities: [String: Priority]
        let trashed: Set<String>
        let archiving: Set<String>
        let ownAddresses: Set<String>
    }

    private struct MailSelection {
        let source: [TimelineItem]
        let items: [TimelineItem]
    }

    private var mailSelectionContext: MailSelectionContext?
    private var dashboardSelections: [DashboardFilter: MailSelection] = [:]
    private var unreadSelection: MailSelection?

    private func selectionContext() -> MailSelectionContext {
        let context = MailSelectionContext(now: now, states: states, readFlags: pendingReadFlags, labels: labels,
                                           priorities: priorities, trashed: trashed, archiving: archiving,
                                           ownAddresses: mail.ownAddresses)
        if mailSelectionContext != context {
            mailSelectionContext = context
            dashboardSelections.removeAll(keepingCapacity: true)
            unreadSelection = nil
        }
        return context
    }

    func dashboardItems(for filter: DashboardFilter) -> [TimelineItem] {
        let source = filter.folderID.map { dashboardFolderItems[$0] ?? [] } ?? (dashboardInboxHistory.isEmpty ? allMail : allMail + dashboardInboxHistory)
        _ = selectionContext()
        if let cached = dashboardSelections[filter], cached.source == source { return cached.items }
        let items = dashboardItems(for: filter, source: source)
        // Настраиваемый фильтр может редактироваться многократно в течение одного такта.
        dashboardSelections = dashboardSelections.filter { $0.key.id != filter.id }
        dashboardSelections[filter] = MailSelection(source: source, items: items)
        return items
    }

    func dashboardItems(for filter: DashboardFilter, source: [TimelineItem]) -> [TimelineItem] {
        guard !filter.isPhone else { return [] }
        let ownAddresses = mail.ownAddresses
        var seen = Set<String>()
        return source.filter { item in
            guard item.mail != nil, !trashed.contains(item.id), !archiving.contains(item.id), seen.insert(item.id).inserted else { return false }
            return filter.matches(item, now: now, local: states[item.id], isRead: isRead(item),
                                  ownAddresses: ownAddresses, label: filter.labelID == nil ? nil : label(of: item),
                                  priority: priority(of: item))
        }.sorted { $0.time > $1.time }
    }

    /// Предпросмотр использует тот же период и правила, что сохранённая карточка.
    func dashboardPreviewSource(for filter: DashboardFilter) async throws -> [TimelineItem] {
        guard !filter.isPhone else { return [] }
        let from = now.addingTimeInterval(-Double(filter.days) * 86_400)
        let to = now.addingTimeInterval(60)
        if let folder = filter.folderID {
            return try await mail.messages(inFolder: folder, from: from, to: to)
        }
        let source = try await mail.dashboardMessages(from: from, to: to)
        // Отложенные могут оказаться старше выбранного периода.
        let known = allMail.filter { item in
            states[item.id]?.snoozedUntil.map { $0 > now } ?? false
        }
        return source + known
    }

    var dashboardVisibleItems: [TimelineItem] {
        if relatedTarget != nil { return relatedResults.filter { !trashed.contains($0.id) } }
        guard dashboardListOpen else { return [] }
        let query = MailSearchQuery(dashboardSearch)
        let source = dashboardAllUnread ? inboxUnread : dashboardFilter.map(dashboardItems(for:)) ?? []
        let items = source.filter(query.matches)
        return dashboardAscending ? Array(items.reversed()) : items
    }

    /// История для длинных фильтров существует только на открытом дашборде.
    /// Общая почта, таймлайн, сводка и уведомления используют свой диапазон.
    func loadDashboardFolders() async {
        guard showsDashboard, loadedMailFrom != nil else { return }
        dashboardLoadTask?.cancel()
        dashboardLoadGeneration += 1
        let generation = dashboardLoadGeneration
        let task = Task<Void, Never> { [weak self] in
            await self?.refreshDashboardData(generation: generation)
        }
        dashboardLoadTask = task
        await task.value
        if generation == dashboardLoadGeneration { dashboardLoadTask = nil }
    }

    private func refreshDashboardData(generation: Int) async {
        guard showsDashboard, let loadedMailFrom, !Task.isCancelled else { return }
        let filters = dashboardFilters.filter { !$0.isPhone }
        let ids = Set(filters.compactMap(\.folderID))
        let inboxDays = filters.filter { $0.folderID == nil }.map(\.days).max() ?? 0
        let historyFrom = now.addingTimeInterval(-Double(inboxDays) * 86_400)
        let needsHistory = historyFrom < loadedMailFrom
        let oldFolders = dashboardFolderItems
        let oldHistory = dashboardInboxHistory
        var folders = oldFolders.filter { ids.contains($0.key) }
        var errors = dashboardFolderErrors.intersection(ids)
        var history = needsHistory ? oldHistory : []
        var historyError = false
        var updated = dashboardFolderUpdated.filter { ids.contains($0.key) }
        var historyUpdated = dashboardHistoryUpdated
        let loading = !ids.isEmpty || needsHistory
        if dashboardFolderLoading != loading { dashboardFolderLoading = loading }
        defer { if generation == dashboardLoadGeneration, dashboardFolderLoading { dashboardFolderLoading = false } }
        if needsHistory {
            do {
                history = try await mail.dashboardMessages(from: historyFrom, to: loadedMailFrom)
                historyUpdated = now
            } catch {
                // Недоступная история не мешает показывать уже известные письма.
                historyError = true
            }
        }
        guard generation == dashboardLoadGeneration, showsDashboard, !Task.isCancelled else { return }
        for id in ids {
            do {
                let days = filters.filter { $0.folderID == id }.map(\.days).max() ?? 7
                let from = now.addingTimeInterval(-Double(days) * 86_400)
                let items = try await mail.messages(inFolder: id, from: from, to: now.addingTimeInterval(60))
                guard generation == dashboardLoadGeneration, showsDashboard, !Task.isCancelled else { return }
                folders[id] = items
                errors.remove(id)
                updated[id] = now
            } catch {
                guard generation == dashboardLoadGeneration, showsDashboard, !Task.isCancelled else { return }
                errors.insert(id)
            }
        }
        if dashboardHistoryError != historyError { dashboardHistoryError = historyError }
        if dashboardFolderUpdated != updated { dashboardFolderUpdated = updated }
        if dashboardHistoryUpdated != historyUpdated { dashboardHistoryUpdated = historyUpdated }
        if oldHistory != history { objectWillChange.send() }
        if oldFolders != folders { dashboardFolderItems = folders }
        if dashboardFolderErrors != errors { dashboardFolderErrors = errors }
        if oldHistory != history { dashboardInboxHistory = history }
        if oldFolders != folders || oldHistory != history {
            // Индекс нужен для открытия карточки, глобальные списки от этих
            // данных не меняются. Пересчёт сводки и виджетов здесь лишний.
            rebuildItemIndex()
        }
    }

    func deactivateDashboard() {
        guard !showsDashboard else { return }
        dashboardLoadGeneration += 1
        dashboardLoadTask?.cancel()
        dashboardLoadTask = nil
        if dashboardHistoryError { dashboardHistoryError = false }
        dashboardHistoryUpdated = nil
        dashboardFolderUpdated = [:]
        detachedDashboardItem = selectedItem
        detachedDashboardInbox = dashboardInboxHistory.contains { $0.id == selectedID }
        dashboardInboxHistory.removeAll()
        dashboardSelections.removeAll()
        if !dashboardFolderItems.isEmpty { dashboardFolderItems = [:] }
        if !dashboardFolderErrors.isEmpty { dashboardFolderErrors = [] }
        if dashboardFolderLoading { dashboardFolderLoading = false }
        rebuildItemIndex()
    }

    func dashboardNeedsHistory(_ filter: DashboardFilter) -> Bool {
        guard !filter.isPhone, filter.folderID == nil, let loadedMailFrom else { return false }
        return now.addingTimeInterval(-Double(filter.days) * 86_400) < loadedMailFrom
    }

    func updateDashboardFilters() async {
        await loadDashboardFolders()
    }

    @Published var timelineAtBottom = UserDefaults.standard.bool(forKey: "timelineAtBottom") {
        didSet { if !options.demo { UserDefaults.standard.set(timelineAtBottom, forKey: "timelineAtBottom") } }
    }
    /// Номера недель в календаре месяца.
    /// Номера недель — по умолчанию показаны (прежний ключ хранил «выключено»
    /// у всех, кто кнопку не нажимал, поэтому ключ новый).
    @Published var showWeekNumbers = UserDefaults.standard.object(forKey: "weekNumbersVisible") as? Bool ?? true {
        didSet { if !options.demo { UserDefaults.standard.set(showWeekNumbers, forKey: "weekNumbersVisible") } }
    }
    /// Дни с заметкой (`yyyy-MM-dd`) — отметка в календаре месяца.
    @Published private(set) var noteDays: Set<String> = []
    /// Заметку дня поправили снаружи (в Trunook) — открытому полю перечитать.
    @Published private(set) var noteRevision = 0
    @Published private(set) var notesFolder: URL?
    @Published private(set) var dailyNotesFolder: URL?
    @Published var noteDailyTemplate = "" { didSet { if !options.demo { UserDefaults.standard.set(noteDailyTemplate, forKey: "noteDailyTemplate") } } }
    @Published var noteFreeTemplate = "" { didSet { if !options.demo { UserDefaults.standard.set(noteFreeTemplate, forKey: "noteFreeTemplate") } } }
    @Published var noteAITitles = false { didSet { if !options.demo { UserDefaults.standard.set(noteAITitles, forKey: "noteAITitles") } } }
    /// Приоритеты, выбранные человеком (см. `Priority`).
    @Published private(set) var priorities: [String: Priority] = [:]
    /// Метки для разбора: от человека и от Trunook. Метки по правилу
    /// не хранятся — они выводятся из заголовков при каждом показе.
    @Published private(set) var labels: [String: StoredLabel] = [:]
    /// Фильтр Входящих по метке; `nil` — все.
    @Published var labelFilter: MailLabel?
    /// Пересказы писем местной моделью — только в памяти: это производное
    /// от письма, и хранить его на диске незачем.
    @Published private(set) var summaries: [String: SummaryState] = [:]
    @Published private(set) var labeling: LabelingState = .idle
    /// Общая очередь встроенной модели и Ollama.
    let ai: LocalAI
    /// Чат с ассистентом в правой панели.
    let assistant = AssistantSession()
    /// Правая панель показывает чат, а не выбранное. Ответ или новое письмо
    /// из карточки открываются поверх, закрыли — снова чат.
    /// Курсор в поле чата с ассистентом: ⌘↩ — его, а не ответа письмом.
    @Published var chatInputFocused = false

    @Published var assistantOpen = false {
        didSet {
            if assistantOpen { phoneOpen = false; dayCalendarOpen = false }
        }
    }
    /// Панель «Календарь дня» справа: встречи и напоминания текущего дня,
    /// видно из любого раздела. Открытая — вместо чата и телефона, они же
    /// закрывают её (взаимоисключающие, как чат и телефон).
    @Published var dayCalendarOpen = false {
        didSet {
            if dayCalendarOpen { assistantOpen = false; phoneOpen = false }
        }
    }
    /// День панели «Календарь дня»: листается стрелками её шапки. Свой день,
    /// а не день таймлайна: панель живёт рядом с любым разделом и не должна
    /// сдвигать главное окно.
    @Published var dayCalendarDay: Date

    /// Листнуть день панели «Календарь дня» на `offset` дней.
    func shiftDayCalendar(_ offset: Int) {
        guard let target = calendar.date(byAdding: .day, value: offset, to: dayCalendarDay) else { return }
        dayCalendarDay = calendar.startOfDay(for: target)
    }

    /// Панель «Календарь дня» — снова на сегодняшний день.
    func showDayCalendarToday() {
        dayCalendarDay = calendar.startOfDay(for: now)
    }
    /// Телефон SIP: регистрация, звонки, номера.
    let phone: PhoneService
    /// Правая панель показывает телефон вместо выбранного. Выбрали письмо
    /// или встречу — панель снова у них; разговор не прерывается.
    /// Когда открыли телефон — замер задержки открытия для журнала.
    var phoneOpenedAt = Date()
    @Published var phoneOpen = false {
        didSet {
            if phoneOpen { phoneOpenedAt = Date() }
            if phoneOpen, assistantOpen { assistantOpen = false }
            if phoneOpen, dayCalendarOpen { dayCalendarOpen = false }
            if phoneOpen { phone.markMissedSeen() }
        }
    }
    private var lastAutoLabel: Date?
    /// Список писем — раскрывающимися разделами по датам.
    @Published var groupByDate = UserDefaults.standard.object(forKey: "groupByDate") as? Bool ?? true {
        didSet { if !options.demo { UserDefaults.standard.set(groupByDate, forKey: "groupByDate") } }
    }
    /// Письма одной переписки — одной строкой с раскрытием. Выключено, пока
    /// человек не включит: привычный плоский список никуда не девается.
    @Published var groupThreads = UserDefaults.standard.bool(forKey: "groupThreads") {
        didSet { if !options.demo { UserDefaults.standard.set(groupThreads, forKey: "groupThreads") } }
    }
    @Published var mailMessenger = UserDefaults.standard.bool(forKey: "mailMessenger") {
        didSet {
            guard oldValue != mailMessenger else { return }
            if section == .mail && !showsDashboard && !isShowingDrafts { clearMultiSelection() }
            if !options.demo { UserDefaults.standard.set(mailMessenger, forKey: "mailMessenger") }
            // Снимок отправленных годится до следующего обновления и при
            // возврате с обычного вида. Повторный запрос папки может быть дорогим.
            if !mailMessenger { conversationCache = nil; resetChatContext() }
        }
    }

    var showsMailConversations: Bool { mailMessenger && section == .mail && !showsDashboard && !isShowingDrafts }

    @Published var groupMailByPerson = UserDefaults.standard.bool(forKey: "groupMailByPerson") {
        didSet {
            guard groupMailByPerson != oldValue else { return }
            resetChatContext()
            if showsMailConversations { clearMultiSelection() }
            if !options.demo { UserDefaults.standard.set(groupMailByPerson, forKey: "groupMailByPerson") }
        }
    }

    var chatsByPerson: Bool { showsMailConversations && groupMailByPerson }
    var mailGrouping: Bool? { showsMailConversations ? groupMailByPerson : nil }

    @Published var chatSignatureMode = ChatSignatureMode(rawValue: UserDefaults.standard.string(forKey: "chatSignatureMode") ?? "") ?? .hidden {
        didSet { if !options.demo { UserDefaults.standard.set(chatSignatureMode.rawValue, forKey: "chatSignatureMode") } }
    }

    /// Изменение состава видимых строк обычно касается только списка.
    final class ThreadDisclosure: ObservableObject {
        @Published var expanded: Set<String> = []
        @Published var collapsedInSearch: Set<String> = []

        func isOpen(_ key: String, searching: Bool, openAll: Bool) -> Bool {
            searching ? !collapsedInSearch.contains(key) : openAll || expanded.contains(key)
        }
    }
    let threadDisclosure = ThreadDisclosure()
    /// В строке списка — «Кому» или «Копия», если я среди получателей.
    @Published var showRecipientMarks = UserDefaults.standard.object(forKey: "showRecipientMarks") as? Bool ?? true {
        didSet { if !options.demo { UserDefaults.standard.set(showRecipientMarks, forKey: "showRecipientMarks") } }
    }
    /// Свёрнутые разделы (`DateSection.key`).
    @Published var collapsedSections: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "collapsedSections") ?? []) {
        didSet { if !options.demo { UserDefaults.standard.set(Array(collapsedSections), forKey: "collapsedSections") } }
    }
    /// Список писем — сначала важное.
    @Published var sortByPriority = UserDefaults.standard.bool(forKey: "sortByPriority") {
        didSet { if !options.demo { UserDefaults.standard.set(sortByPriority, forKey: "sortByPriority") } }
    }
    /// Новое письмо — отдельным окном, а не в панели справа (настройка «Почта»).
    /// Ответы и пересылки остаются в панели: выбор — только про создание.
    @Published var composeInWindow = UserDefaults.standard.bool(forKey: "composeInWindow") {
        didSet { if !options.demo { UserDefaults.standard.set(composeInWindow, forKey: "composeInWindow") } }
    }
    /// Свайп строки списка влево и вправо (см. `SwipeActions.swift`).
    @Published var swipeLeft = SwipeAction(rawValue: UserDefaults.standard.string(forKey: SwipeAction.leftKey) ?? "") ?? .archive {
        didSet { UserDefaults.standard.set(swipeLeft.rawValue, forKey: SwipeAction.leftKey) }
    }
    @Published var swipeRight = SwipeAction(rawValue: UserDefaults.standard.string(forKey: SwipeAction.rightKey) ?? "") ?? .priorityHigh {
        didSet { UserDefaults.standard.set(swipeRight.rawValue, forKey: SwipeAction.rightKey) }
    }
    /// Кнопки верхней панели: порядок всех и какие скрыты (см. `Toolbar.swift`).
    /// Хранятся все — у скрытой в настройках остаётся её место.
    @Published var toolbarOrder = ToolbarButton.savedOrder() {
        didSet { if !options.demo { UserDefaults.standard.set(toolbarOrder.map(\.rawValue), forKey: ToolbarButton.orderKey) } }
    }
    @Published var toolbarHidden = ToolbarButton.savedHidden() {
        didSet { if !options.demo { UserDefaults.standard.set(toolbarHidden.map(\.rawValue).sorted(), forKey: ToolbarButton.hiddenKey) } }
    }

    // MARK: Язык

    static let systemLanguage = "system"
    /// Выбранный язык: `system` или код (`ru`, `en`, `zh-Hans`). Система
    /// берёт его из `AppleLanguages` этого приложения при запуске.
    @Published var appLanguage = UserDefaults.standard.string(forKey: "appLanguage") ?? AppModel.systemLanguage {
        didSet {
            guard appLanguage != oldValue, !options.demo else { return }
            UserDefaults.standard.set(appLanguage, forKey: "appLanguage")
            if appLanguage == Self.systemLanguage {
                UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            } else {
                UserDefaults.standard.set([appLanguage], forKey: "AppleLanguages")
            }
        }
    }
    /// С каким выбором приложение запущено — чтобы предложить перезапуск.
    let launchLanguage = UserDefaults.standard.string(forKey: "appLanguage") ?? AppModel.systemLanguage

    /// Перезапустить приложение — новый язык применяется только так.
    func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    /// Таймлайн — день (с соседним, если хватает ширины) или неделя.
    enum TimelineSpan: String { case day, week }
    @Published var timelineSpan = TimelineSpan(rawValue: UserDefaults.standard.string(forKey: "timelineSpan") ?? "") ?? .day {
        didSet {
            guard timelineSpan != oldValue else { return }
            if !options.demo { UserDefaults.standard.set(timelineSpan.rawValue, forKey: "timelineSpan") }
            Task { await reload() }
        }
    }
    /// Вид раздела «Календарь». Неделя и день — те же, что на домашней
    /// (`timelineSpan`): данные грузятся под них.
    enum CalendarSpan: String, CaseIterable { case year, month, week, day }
    @Published private(set) var calendarSpan = CalendarSpan(rawValue: UserDefaults.standard.string(forKey: "calendarSpan") ?? "") ?? .month {
        didSet { if !options.demo { UserDefaults.standard.set(calendarSpan.rawValue, forKey: "calendarSpan") } }
    }
    /// Встречи и напоминания видимого месяца — для его сетки.
    @Published private(set) var monthItems: [TimelineItem] = []
    /// Растёт после каждой загрузки: сетка месяца перечитывает свои дни.
    @Published private(set) var calendarRevision = 0

    func showCalendar(_ span: CalendarSpan) {
        if span != calendarSpan { DebugLog.write("календарь: вид \(span.rawValue)") }
        withAnimation(Motion.quick) { calendarSpan = span }
        switch span {
        case .day: timelineSpan = .day
        case .week: timelineSpan = .week
        case .month, .year: break
        }
    }

    /// Стрелки раздела «Календарь» — на шаг его вида.
    func shiftCalendar(_ offset: Int) {
        switch calendarSpan {
        case .day, .week: shiftDay(offset)
        case .month: if let target = calendar.date(byAdding: .month, value: offset, to: day) { show(day: target) }
        case .year: if let target = calendar.date(byAdding: .year, value: offset, to: day) { show(day: target) }
        }
    }

    func loadMonthItems(from start: Date, to end: Date) async {
        let items = decorate(await calendarSource.items(from: start, to: end))
        guard !Task.isCancelled else { return }
        monthItems = items
        // Щелчок по встрече в сетке открывает её справа — её ищут по номеру.
        for item in items where byID[item.id] == nil { byID[item.id] = item }
    }

    /// В неделе — только рабочие дни, пн–пт.
    @Published var workWeekOnly = UserDefaults.standard.bool(forKey: "workWeekOnly") {
        didSet {
            guard workWeekOnly != oldValue else { return }
            if !options.demo { UserDefaults.standard.set(workWeekOnly, forKey: "workWeekOnly") }
            Task { await reload() }
        }
    }
    /// Встречи и напоминания нескольких дней: всей недели для недельного
    /// вида, выбранного и следующего дня — для вертикального.
    @Published private(set) var weekItems: [TimelineItem] = []

    /// Что недельный вид показывает на календаре.
    enum WeekMode: String, CaseIterable, Identifiable {
        // Режима «Погода» больше нет: погода — по часам у дня и по дням
        // в шапке недели и месяца. Сохранённое «weather» читается как события.
        case events, mail
        var id: String { rawValue }
        var title: String {
            switch self {
            case .events: String(localized: "События")
            case .mail: String(localized: "Письма")
            }
        }
        var symbol: String {
            switch self {
            case .events: "calendar"
            case .mail: "envelope"
            }
        }
    }
    @Published var weekMode = WeekMode(rawValue: UserDefaults.standard.string(forKey: "weekMode") ?? "") ?? .events {
        didSet { if !options.demo { UserDefaults.standard.set(weekMode.rawValue, forKey: "weekMode") } }
    }

    /// Погода недели: от Trunook, а без него — своя, от Open-Meteo, если это
    /// разрешено в настройках (`DirectWeather`). `nil` — погоды нет.
    @Published private(set) var weekWeather: WeekWeather?
    private var trunookWeather: WeekWeather?
    private var trunookWeatherModified: Date?
    private var ownWeather: WeekWeather?
    private var ownWeatherModified: Date?
    let directWeather = DirectWeather()
    let widgets = WidgetFeed()

    /// Trunook обновляет прогноз раз в час, пока запущен; старше трёх
    /// часов — значит, он закрыт или его нет, и пора своей погоде.
    var trunookWeatherFresh: Bool {
        trunookWeather.map { now.timeIntervalSince($0.updated) < 3 * 3600 } ?? false
    }

    /// Перечитать погоду, если файлы менялись. В тестовом режиме — своя,
    /// выдуманная: снимкам нужна погода, а настоящий файл не наш.
    func loadWeather() {
        if options.demo, !options.realWeather {
            if weekWeather == nil { weekWeather = Demo.weather(around: now, calendar: calendar) }
            return
        }
        Self.reload(WeekWeather.defaultFile, into: &trunookWeather, modified: &trunookWeatherModified)
        directWeather.refresh()
        Self.reload(directWeather.file, into: &ownWeather, modified: &ownWeatherModified)
        let chosen = trunookWeatherFresh || !directWeather.enabled ? trunookWeather : (ownWeather ?? trunookWeather)
        if chosen != weekWeather { weekWeather = chosen }
    }

    /// Файл прогноза — заново, только если он менялся; пропал — погоды нет.
    private static func reload(_ file: URL, into weather: inout WeekWeather?, modified: inout Date?) {
        let changed = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        guard changed != modified else { return }
        modified = changed
        weather = changed == nil ? nil : (try? Data(contentsOf: file)).flatMap(WeekWeather.decode)
    }

    /// Тема «Небо»: время суток — по восходу и закату из прогноза Trunook
    /// (без него — приблизительно, по времени года), погода — этого часа.
    var skyScene: SkyScene {
        let fresh = weekWeather.flatMap { $0.isFresh(at: now) ? $0 : nil }
        func sun(_ day: Date) -> (sunrise: Date, sunset: Date) {
            if let forecast = fresh?.day(day, calendar: calendar), let rise = forecast.sunrise, let set = forecast.sunset {
                return (rise, set)
            }
            return SkyRules.approximateSun(on: day, calendar: calendar)
        }
        let today = sun(now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now).map(sun)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now).map(sun)
        let code = options.skyWeather.map(SkyRules.code(for:)) ?? fresh?.code(at: now, calendar: calendar)
        var scene = SkyRules.scene(now: now, sunrise: today.sunrise, sunset: today.sunset, code: code,
                                   previousSunset: yesterday?.sunset, nextSunrise: tomorrow?.sunrise)
        if skySeasons || options.season != nil { scene.season = currentSeason }
        return scene
    }

    /// Погода дня — если прогноз свежий.
    func weather(on day: Date) -> WeekWeather.Day? {
        guard let weekWeather, weekWeather.isFresh(at: now) else { return nil }
        return weekWeather.day(day, calendar: calendar)
    }

    func weatherHours(on day: Date) -> [WeekWeather.Hour] {
        guard let weekWeather, weekWeather.isFresh(at: now) else { return [] }
        return weekWeather.hours(on: day, calendar: calendar)
    }

    /// Письма дня по времени на шкале (отложенные — во время возврата):
    /// для режима «Письма» недели.
    func mailItems(on day: Date) -> [TimelineItem] {
        allMail.filter { calendar.isDate(effectiveTime(of: $0), inSameDayAs: day) && !(hideResolvedMail && isResolvedMail($0)) }
    }

    private func isResolvedMail(_ item: TimelineItem) -> Bool {
        item.kind == .mail && StatusRules.status(of: item, local: states[item.id], now: now).isDone
    }

    /// Неделя — дни колонками, часы сверху вниз, как у дня.
    var showsWeek: Bool { timelineSpan == .week }

    /// Выбранный день и семь следующих — для недели в сводке дня.
    func summaryDays(from day: Date) -> [Date] {
        (0...7).compactMap { calendar.date(byAdding: .day, value: $0, to: day) }
    }

    /// Встречи и напоминания дня из загруженных нескольких дней.
    func events(on date: Date) -> [TimelineItem] {
        guard let end = calendar.date(byAdding: .day, value: 1, to: date) else { return [] }
        return weekItems.filter { $0.overlaps(from: date, to: end) }
    }

    /// Дни недели выбранного дня: с понедельника, 7 или 5.
    var weekDays: [Date] {
        let weekday = calendar.component(.weekday, from: day)
        let monday = calendar.date(byAdding: .day, value: -((weekday + 5) % 7), to: day) ?? day
        return (0..<(workWeekOnly ? 5 : 7)).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    /// Неразобранные письма дня — для счётчика в недельном виде.
    func unresolvedMail(on day: Date) -> [TimelineItem] {
        unresolved.filter { $0.kind == .mail && calendar.isDate(effectiveTime(of: $0), inSameDayAs: day) }
    }

    /// Письма — на белом листе в любой теме: кнопка у письма, выбор
    /// запоминается для следующих писем.
    @Published var letterOnWhite = UserDefaults.standard.bool(forKey: "letterOnWhite") {
        didSet { if !options.demo { UserDefaults.standard.set(letterOnWhite, forKey: "letterOnWhite") } }
    }

    // MARK: Фон окна (см. `Backgrounds.swift`)

    /// Какой фон. Прежняя настройка «Сияние» (`themeAurora`) переходит сама.
    /// По умолчанию — системный (решение пользователя 01.10: «Небо» по
    /// умолчанию не прижилось, оно остаётся на выбор).
    @Published var background: AppBackground = AppBackground(rawValue: UserDefaults.standard.string(forKey: "appBackground") ?? "")
        ?? (UserDefaults.standard.bool(forKey: "themeAurora") ? .aurora : .system) {
        didSet { if !options.demo { UserDefaults.standard.set(background.rawValue, forKey: "appBackground") } }
    }
    /// Цвет фона или первый цвет градиента.
    @Published var backgroundColor1: RGB = RGB(hex: UserDefaults.standard.string(forKey: "backgroundColor1") ?? "")
        ?? GradientPreset.all[0].from {
        didSet { if !options.demo { UserDefaults.standard.set(backgroundColor1.hex, forKey: "backgroundColor1") } }
    }
    @Published var backgroundColor2: RGB = RGB(hex: UserDefaults.standard.string(forKey: "backgroundColor2") ?? "")
        ?? GradientPreset.all[0].to {
        didSet { if !options.demo { UserDefaults.standard.set(backgroundColor2.hex, forKey: "backgroundColor2") } }
    }
    /// Своя картинка: имя файла в папке `Backgrounds` приложения.
    @Published private(set) var backgroundImageName: String? = UserDefaults.standard.string(forKey: "backgroundImage")
    @Published private(set) var backgroundImage: NSImage? = BackgroundStore.load(UserDefaults.standard.string(forKey: "backgroundImage"))
    private var backgroundImageLuminance = UserDefaults.standard.object(forKey: "backgroundImageLuminance") as? Double ?? 0.3
    /// Затемнение картинки, 0…0,7.
    @Published var backgroundDim: Double = UserDefaults.standard.object(forKey: "backgroundDim") as? Double ?? 0.25 {
        didSet { if !options.demo { UserDefaults.standard.set(backgroundDim, forKey: "backgroundDim") } }
    }

    var themeAurora: Bool { background == .aurora }

    /// Значок в строке меню: месяц и встречи дня (`MenuBarCalendar`).
    @Published var menuBarIcon: Bool = UserDefaults.standard.object(forKey: "menuBarIcon") as? Bool ?? true {
        didSet { if !options.demo { UserDefaults.standard.set(menuBarIcon, forKey: "menuBarIcon") } }
    }
    /// ⌃⌥⌘J из любой программы — к текущей или ближайшей встрече (`MeetingHotKey`).
    @Published var joinHotKey: Bool = UserDefaults.standard.object(forKey: "joinHotKey") as? Bool ?? true {
        didSet { if !options.demo { UserDefaults.standard.set(joinHotKey, forKey: "joinHotKey") } }
    }
    /// В начале встречи открыть её ссылку — для всех встреч (`MeetingAutoJoin`);
    /// у встречи может быть своя отметка (`autoJoinOverrides`).
    @Published var autoJoinMeetings: Bool = UserDefaults.standard.bool(forKey: "autoJoinMeetings") {
        didSet { if !options.demo { UserDefaults.standard.set(autoJoinMeetings, forKey: "autoJoinMeetings") } }
    }
    @Published var meetingAlertSettings = MeetingAlertSettings() {
        didSet {
            guard meetingAlertSettings != oldValue, !options.demo else { return }
            meetingAlertSettings.save()
            meetingAlerts.settingsChanged()
        }
    }
    /// Своя отметка встреч: ключи — `AutoJoinRules.keys`, в state.sqlite.
    @Published private(set) var autoJoinOverrides: [String: Bool] = [:]
    /// Свои постоянные ссылки на созвон (личная комната Zoom, Телемост…) —
    /// для окна встречи. В state.sqlite, а не в настройках: в ссылке бывает
    /// пароль встречи, место ему — рядом с остальными данными, не в plist.
    @Published private(set) var ownMeetingLinks: [MeetingLink] = []
    let telemost: TelemostService
    /// Панели полупрозрачные — фон не системный.
    var customBackground: Bool { background != .system }

    /// Светлое или тёмное окно — по яркости фона; `nil` — как в системе.
    var windowAppearance: NSAppearance.Name? {
        let luminance: Double
        switch background {
        case .system: return nil
        case .sky: return skyScene.isDark ? .darkAqua : .aqua
        case .aurora: return .darkAqua
        case .color: luminance = backgroundColor1.luminance
        case .gradient: luminance = (backgroundColor1.luminance + backgroundColor2.luminance) / 2
        case .image: luminance = backgroundImageLuminance * (1 - backgroundDim)
        }
        return luminance > 0.4 ? .aqua : .darkAqua
    }

    func applyGradient(_ preset: GradientPreset) {
        backgroundColor1 = preset.from
        backgroundColor2 = preset.to
        background = .gradient
    }

    /// Готовая текстура: из приложения, без копирования. Затемнение не нужно —
    /// текстуры и так спокойные.
    func applyTexture(_ texture: BackgroundTexture) {
        guard let image = BackgroundStore.load(texture.settingName) else { return }
        let previous = backgroundImageName
        backgroundImageName = texture.settingName
        backgroundImage = image
        backgroundImageLuminance = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            .map(BackgroundStore.averageLuminance) ?? 0.2
        backgroundDim = 0
        background = .image
        if !options.demo {
            UserDefaults.standard.set(texture.settingName, forKey: "backgroundImage")
            UserDefaults.standard.set(backgroundImageLuminance, forKey: "backgroundImageLuminance")
        }
        if previous != texture.settingName { BackgroundStore.remove(previous) }
    }

    /// Выбрать картинку: копия — к себе, старая своя копия — удаляется.
    func chooseBackgroundImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Сделать фоном")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try BackgroundStore.importImage(from: url)
            let previous = backgroundImageName
            backgroundImageName = imported.name
            backgroundImage = BackgroundStore.load(imported.name)
            backgroundImageLuminance = imported.luminance
            background = .image
            if !options.demo {
                UserDefaults.standard.set(imported.name, forKey: "backgroundImage")
                UserDefaults.standard.set(imported.luminance, forKey: "backgroundImageLuminance")
            }
            if previous != imported.name { BackgroundStore.remove(previous) }
        } catch {
            errorMessage = String(localized: "Картинка не подошла: \(error.localizedDescription)")
        }
    }
    /// Сезонные украшения темы «Небо»: листопад, иней, цветущие деревья, цветы.
    @Published var skySeasons = UserDefaults.standard.bool(forKey: "skySeasons") {
        didSet { if !options.demo { UserDefaults.standard.set(skySeasons, forKey: "skySeasons") } }
    }
    /// Какой сезон показывать: `nil` — по календарю.
    @Published var skySeasonChoice = UserDefaults.standard.string(forKey: "skySeason").flatMap(SkyScene.Season.init(rawValue:)) {
        didSet { if !options.demo { UserDefaults.standard.set(skySeasonChoice?.rawValue, forKey: "skySeason") } }
    }

    /// Сезон сейчас: выбранный руками или по календарю. Полушарие — по
    /// выбранному для погоды городу; без него — северное.
    var currentSeason: SkyScene.Season {
        if let forced = options.season { return forced }
        let southern = (directWeather.place?.latitude ?? 1) < 0
        return skySeasonChoice ?? SkyScene.Season.of(now, calendar: calendar, southern: southern)
    }

    /// Название сезона для настроек; `auto` — тот, что по календарю.
    func currentSeasonTitle(auto: Bool) -> String {
        let southern = (directWeather.place?.latitude ?? 1) < 0
        return (auto ? SkyScene.Season.of(now, calendar: calendar, southern: southern) : currentSeason).title.lowercased()
    }

    /// Пятна фона плывут; выключено — замирают на одном кадре и не тратят процессор.
    @Published var themeAnimated = UserDefaults.standard.object(forKey: "themeAnimated") as? Bool ?? true {
        didSet { if !options.demo { UserDefaults.standard.set(themeAnimated, forKey: "themeAnimated") } }
    }
    /// Что подставляется первым при создании: ящик, календарь, список.
    @Published var defaultAccountID = UserDefaults.standard.string(forKey: "defaultAccountID") {
        didSet { if !options.demo { UserDefaults.standard.set(defaultAccountID, forKey: "defaultAccountID") } }
    }
    @Published var defaultCalendarID = UserDefaults.standard.string(forKey: "defaultCalendarID") {
        didSet { if !options.demo { UserDefaults.standard.set(defaultCalendarID, forKey: "defaultCalendarID") } }
    }
    @Published var defaultReminderListID = UserDefaults.standard.string(forKey: "defaultReminderListID") {
        didSet { if !options.demo { UserDefaults.standard.set(defaultReminderListID, forKey: "defaultReminderListID") } }
    }
    /// Уведомления о новых письмах.
    let notifier = MailNotifier()
    /// Плашки в вырезе Trunook сверх писем: приглашения, встречи, отложенное.
    let trunook = TrunookBridge()
    let autoJoin = MeetingAutoJoin()
    let meetingAlerts = MeetingAlerts()
    /// Проверка и установка новых версий с GitHub.
    private(set) var updates = UpdateService()
    /// Письма, о которых уже известно, — новые сверх них и есть «пришло письмо».
    private var knownMailIDs: Set<String>?
    /// Тело выбранного письма.
    @Published private(set) var body: MailBody?
    /// Описание выбранной встречи с оформлением и картинками (Exchange);
    /// `nil` — есть только текст из календаря.
    @Published private(set) var eventBody: MailBody?
    /// Открытый черновик ответа и письмо, на которое отвечаем.
    @Published var draft: OutgoingMail?
    private(set) var draftReplyTo: String?
    /// Номер открытого черновика: новый ответ — новое окно ввода, а не
    /// старое с чужим текстом (и чужим черновиком в папке).
    @Published private(set) var draftSerial = 0
    /// Черновики всех ящиков — начатый ответ видно прямо у письма.
    @Published private(set) var draftItems: [TimelineItem] = []
    /// Message-ID писем, на которые начат ответ, — значок в списке.
    @Published private(set) var replyDraftTargets: Set<String> = []
    @Published var rescheduleTarget: TimelineItem?
    /// Встреча или напоминание, которые просят отклонить, — ждут подтверждения.
    @Published var declineTarget: TimelineItem?
    /// Встреча, которую просят удалить из меню правой кнопки, — ждёт
    /// подтверждения (у серии — ещё и выбора: эту или все).
    @Published var deleteEventTarget: TimelineItem?
    /// Встреча, которую пересылают: открыт лист с адресатами.
    @Published var forwardEventTarget: TimelineItem?
    /// Пересылка встречи идёт — кнопки ждут.
    @Published private(set) var forwardingEvent: String?
    /// Открытый редактор встречи: новой или существующей.
    @Published var eventEditor: EventEditorRequest?
    @Published private(set) var isSavingEvent = false
    private var isCommittingCapture = false
    @Published var errorMessage: String?
    @Published private(set) var monthAnchor: Date
    /// Дни месяца, в которые есть встречи.
    @Published private(set) var busyDays: Set<Date> = []
    @Published private(set) var isSending = false
    private var sendingInWindows = 0
    var hasMailInFlight: Bool { isSending || sendingInWindows > 0 }

    /// Подключённые ящики в порядке подключения; пусто — почта тестовая.
    @Published private(set) var accounts: [MailAccount] = []
    /// Как дела у синхронизации каждого ящика.
    @Published private(set) var syncStatuses: [String: MailSyncStatus] = [:]

    /// Что показывает нижний список: Входящие или другую папку ящика.
    /// Входящие — отдельным случаем: их папка известна, только когда сервер
    /// отдал список папок, а показывать их нужно с первой секунды.
    enum ListMode: Hashable {
        case inbox
        case folder(String)
    }

    /// Строка списка писем: письмо, а у диалога — ещё и он сам.
    struct ListRow: Identifiable, Equatable {
        let item: TimelineItem
        /// Диалог, если в нём больше одного письма.
        let thread: MailThread?
        /// Письмо раскрытого диалога после первой строки.
        let isMember: Bool
        var expanded = false
        var id: String { item.id }
    }

    @Published private(set) var listMode: ListMode = .inbox
    @Published private(set) var folders: [MailFolder] = []
    @Published private(set) var folderItems: [TimelineItem] = []
    @Published private(set) var isLoadingList = false
    /// Строка поиска: по мере набора фильтрует список по теме и людям.
    @Published var searchText = "" {
        didSet {
            guard searchText != oldValue else { return }
            if relatedTarget != nil { clearRelated() }
            threadDisclosure.collapsedInSearch.removeAll()
            searchResults = nil
            scheduleLiveSearch()
        }
    }
    /// Кнопки у поиска: искать везде, только у отправителя, получателей или в копии.
    @Published var searchScope: MailSearchQuery.Scope = .all {
        didSet {
            guard searchScope != oldValue else { return }
            threadDisclosure.collapsedInSearch.removeAll()
            searchResults = nil
            scheduleLiveSearch()
        }
    }
    /// Строка поиска с учётом кнопки — её получают и список, и ящики.
    var effectiveSearch: String {
        MailSearchQuery.scoped(searchText.trimmingCharacters(in: .whitespaces), searchScope)
    }
    /// Совпадения по кэшу писем (тема, отправитель, получатели, копия) во
    /// всей папке, а не только среди загруженных в список 300 писем.
    @Published private(set) var liveMatches: [TimelineItem] = []
    private var liveSearch: Task<Void, Never>?
    /// Найденное на сервере по тексту писем; `nil` — поиска не было.
    @Published private(set) var searchResults: [TimelineItem]?

    /// Календари и списки напоминаний — для выбора в настройках.
    @Published private(set) var calendarSources: [CalendarSourceInfo] = []
    @Published private(set) var hiddenCalendars: Set<String> = []
    private static let hiddenCalendarsKey = "hiddenCalendars"

    let options: LaunchOptions
    let mailCutoff: Date
    let calendar = Calendar.current

    private var mail: MailProvider
    var quickMailProvider: any MailProvider { mail }
    var quickMailExclusions: Set<String> { trashed.union(archiving) }
    var quickMailPreviews: [String: String] { listPreviews.mapValues(\.text) }
    private var providers: [String: any AccountMailProvider] = [:]
    private var mailCache: MailCache?
    private var recoveryStore = DraftRecoveryStore()
    private var recoveryDurable = false
    private var activeRecoveries: [UUID: () -> Void] = [:]
    private var unwrittenRecoveries: [UUID: DraftRecoveryStore.Record] = [:]
    @Published private(set) var recoverableDrafts: [DraftRecoveryStore.Record] = []
    /// Пароли ящиков: из Связки ключей — один раз за запуск.
    private let passwords = PasswordCache()
    private let clock: @Sendable () -> Date
    /// Календарь macOS (или тестовый) плюс календари ящиков Exchange.
    private let calendarSource: CombinedCalendar
    private let systemCalendar: CalendarProvider
    private var demoCapturedNotes = 0
    var demoWritingBusy = false

    func logDemoCaptureCounts() {
        guard options.demo, options.captureSample != nil || options.keyProbe != nil,
              let demo = systemCalendar as? DemoCalendar else { return }
        let counts = demo.creationCounts
        DebugLog.write("проба выделения: записано встреч \(counts.events), напоминаний \(counts.reminders)")
        DebugLog.write("проба выделения: записано заметок \(demoCapturedNotes)")
    }
    private var exchangeCalendars: [String: ExchangeCalendar] = [:]
    /// Общая адресная книга для писем (в деморежиме также источник занятости).
    private var scheduling: SchedulingService?
    private let store: ItemStateStore
    private let clockOffset: TimeInterval
    private var allMail: [TimelineItem] = []
    private var events: [TimelineItem] = []
    private var overdue: [TimelineItem] = []
    private var byID: [String: TimelineItem] = [:]
    private var timer: Timer?

    init(options: LaunchOptions) {
        self.options = options
        telemost = TelemostService(demo: options.demo)
        if !options.demo {
            meetingAlertSettings = MeetingAlertSettings.load()
            mailMCPAccountID = UserDefaults.standard.string(forKey: Self.mailMCPAccountKey)
            calendarMCPEnabled = UserDefaults.standard.bool(forKey: Self.calendarMCPKey)
        }
        if let section = options.section { self.section = section }
        if options.demo, let preview = options.dashboardPreview, ["editor", "senders", "calls", "history"].contains(preview) {
            self.section = .mail
            savedFiltersOpen = true
        }
        if options.tour { dashboardHome = true }
        if options.demo {
            var filters = DashboardDefaults.standard()
            if options.dashboardPreview == "history" {
                filters.append(DashboardFilter(name: "", condition: .all, days: 90))
            }
            dashboardFilters = filters
        }
        ai = LocalAI(demo: options.demo)
        phone = PhoneService(demo: options.demo)
        let offset = options.fixedNow.map { $0.timeIntervalSinceNow } ?? 0
        clockOffset = offset
        let clock: @Sendable () -> Date = { Date().addingTimeInterval(offset) }
        self.clock = clock
        let now = clock()
        self.now = now
        day = Calendar.current.startOfDay(for: now)
        dayCalendarDay = Calendar.current.startOfDay(for: now)
        monthAnchor = Calendar.current.startOfDay(for: now)

        // Пока ящик не подключён — тестовая почта, чтобы было что разбирать.
        mail = DemoMailProvider(clock: clock, reviewSample: options.reviewSample)
        if options.demo {
            systemCalendar = DemoCalendar(clock: clock)
            scheduling = DemoScheduling()
        } else {
            let system = EventKitCalendar()
            system.log = { DebugLog.write($0) }
            systemCalendar = system
        }
        calendarSource = CombinedCalendar([systemCalendar])

        // Тестовый режим не трогает настоящую базу отметок.
        let opened = options.demo ? nil : (try? ItemStateStore.defaultURL()).flatMap { try? ItemStateStore(url: $0) }
        store = opened ?? (try! ItemStateStore.inMemory())
        mailCutoff = store.mailCutoff(now: now)
        states = store.allStates()
        priorities = store.allPriorities()
        labels = store.allLabels()
        if let stored = store.meta(Self.todayPinsKey) {
            todayPinnedDates = (try? JSONDecoder().decode([String: Date].self, from: Data(stored.utf8))) ?? [:]
        }
        noteDays = store.daysWithNotes()
        autoJoinOverrides = store.allAutoJoin()
        eventColorOverrides = store.allEventColors().compactMapValues { RGB(hex: $0) }
        ownMeetingLinks = (store.meta(Self.ownLinksKey) ?? "")
            .split(separator: "\n").compactMap { MeetingLinkHistory.parse(String($0)) }
        if options.demo {
            sortByPriority = options.sortByPriority
            if options.aurora { background = .aurora }
            if let kind = options.backgroundKind {
                if let preset = GradientPreset.all.first(where: { $0.name.lowercased() == kind.lowercased() }) {
                    applyGradient(preset)
                } else if let texture = BackgroundTexture.all.first(where: { $0.id == kind || $0.name.lowercased() == kind.lowercased() }) {
                    applyTexture(texture)
                } else if let parsed = AppBackground(rawValue: kind) {
                    background = parsed
                }
            }
            timelineSpan = options.week ? .week : .day
            if let span = options.calendarSpan {
                calendarSpan = span
                if span == .week { timelineSpan = .week }
                if span == .day { timelineSpan = .day }
            }
            workWeekOnly = options.workWeek
            if let mode = options.weekMode.flatMap(WeekMode.init(rawValue:)) { weekMode = mode }
        }

        notifier.persists = !options.demo
        trunook.persists = !options.demo
        if options.demo {
            // Своя полка настроек: тестовый запуск не сдвигает срок проверки
            // настоящего приложения.
            updates = UpdateService(defaults: UserDefaults(suiteName: "com.trudaybook.Trudaybook.demo-updates") ?? .standard,
                                    pretendVersion: options.pretendVersion, firstCheckDelay: 1)
        }
        configureNotes()
        trunook.model = self
        autoJoin.model = self
        assistant.app = self
        assistant.persists = !options.demo
        ai.onBackendChange = { [weak self] in
            // Сбор вложений может ещё идти, когда запрос не попал в очередь.
            self?.assistant.stop()
            self?.assistant.refreshCapabilities()
            self?.objectWillChange.send()
        }
        directWeather.trunookFresh = { [weak self] in self?.trunookWeatherFresh ?? false }
        directWeather.onUpdate = { [weak self] in self?.loadWeather() }
        if options.demo {
            // Тестовый режим в сеть за погодой не ходит и настроек не пишет.
            directWeather.persists = false
            directWeather.file = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Caches/TrudaybookDemo/weather-week.json")
        }
        if options.demo, !options.tour {
            // Проверки в тестовом режиме не показываются в настоящем вырезе.
            // Кроме обучения: оно живёт рядом с настоящей почтой, а папка — общая.
            TrunookLink.shared.inbox = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Caches/TrudaybookDemo/trunook-inbox", isDirectory: true)
            // Пересказ и разметка по флагу — настоящая просьба к местной модели
            // (тестовые письма вымышленные); сводка и заметки остаются в кэше.
            // Снимок проверки письма должен работать и с явно выключенным ИИ.
            ai.enabled = !ProcessInfo.processInfo.arguments.contains("-aiEnabled") || UserDefaults.standard.bool(forKey: "aiEnabled")
            ai.autoLabel = false
        }
        if options.demo {
            // Сводка и заметки тестовых данных — в кэше, и у обучения тоже:
            // при включённой связи с Trunook оно писало тестовую сводку
            // в настоящую папку поверх сводки живой почты, а запись
            // ассистента в заметку дня ушла бы в общие заметки.
            // `--trunook-real-folders`: сводка — в настоящих папках, чтобы
            // живой Trunook увидел тестовую почту.
            if !options.trunookRealFolders {
                trunook.stateFolder = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Caches/TrudaybookDemo/trunook-state", isDirectory: true)
                trunook.focusFile = trunook.stateFolder.appendingPathComponent("focus.json")
            }
            trunook.shareDayNotes = options.trunookProbe
            // Включается последним: включение сразу пишет сводку, и до смены
            // папок она легла бы в настоящую папку Trudaybook поверх сводки
            // живой почты — так и случилось 27 сентября.
            trunook.isEnabled = options.trunookProbe
        }
        notifier.onOpen = { [weak self] id in self?.open(itemID: id) }
        notifier.onReplyInApp = { [weak self] id in self?.open(itemID: id, reply: true) }
        notifier.onArchive = { [weak self] id in self?.archiveFromNotification(id) }
        notifier.onReplyAll = { [weak self] id in self?.openCompose(itemID: id, forward: false) }
        notifier.onForward = { [weak self] id in self?.openCompose(itemID: id, forward: true) }
        notifier.onSnooze = { [weak self] id, seconds in self?.snoozeFromNotification(id, for: seconds) }
        notifier.loadText = { [weak self] id in
            // Превью плашки — не открытие: «прочитано» на сервер не уходит,
            // иначе новые письма приходили бы уже прочитанными.
            guard let body = try? await self?.mail.peekBody(of: id) else { return nil }
            return MailNotifier.previewText(body)
        }
        notifier.onQuickReply = { [weak self] id, text in
            Task { await self?.quickReply(to: id, text: text) }
        }
        if options.weekNumbers { showWeekNumbers = true }
        if options.demo, let signature = options.signature { demoSignatures[Self.signatureKey(nil)] = signature }

        calendarSource.onChange = { [weak self] in
            Task {
                self?.meetingAlerts.refresh(force: true)
                self?.loadCalendarSources()
                self?.publishWidgets(forceCalendar: true)
                await self?.reload()
            }
        }
        if !options.demo {
            hiddenCalendars = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenCalendarsKey) ?? [])
            calendarSource.hiddenCalendarIDs = hiddenCalendars
        }
        if options.demo, options.twoBoxes {
            useDemoBoxes()
        } else if !options.demo {
            let savedAccounts = AccountStore.load()
            if savedAccounts.isEmpty, let path = try? SQLiteDatabase.applicationSupportURL("DraftRecovery"),
               FileManager.default.fileExists(atPath: path.path), let key = Keychain.cacheKey() {
                configureDraftRecovery(key: key)
            }
            for saved in savedAccounts {
                guard let provider = makeProvider(for: saved) else { break }
                providers[saved.id] = provider
                accounts.append(saved)
            }
            rebuildMail()
            rebuildCalendars()
        }
        configureTodayGuide()
    }

    /// Адрес ящика Exchange — основной почтовый, а не имя входа: вход часто
    /// по UPN (`i.ivanov@corp.example`), а письма уходят и занятость ищется
    /// по основному адресу (`ivan.ivanov@company.example`). Сверяется при запуске —
    /// ящики, подключённые раньше, исправляются сами.
    private func refreshExchangeAddresses() async {
        var changed = false
        for (index, account) in accounts.enumerated() where account.kind == .exchange {
            guard let password = passwords.password(for: account.id),
                  let primary = await EWSMailProvider.primaryAddress(
                      of: account, password: password, log: { DebugLog.write("почта \(account.email): \($0)") }),
                  primary.caseInsensitiveCompare(account.email) != .orderedSame else { continue }
            var updated = account
            updated.email = primary
            accounts[index] = updated
            if let old = providers[account.id] { await old.stop() }
            guard let provider = makeProvider(for: updated) else { continue }
            providers[account.id] = provider
            exchangeCalendars[account.id] = nil
            await startSync(provider)
            changed = true
            DebugLog.write("почта: основной адрес Exchange — \(primary), вход по-прежнему \(account.imapUser)")
        }
        guard changed else { return }
        try? AccountStore.save(accounts)
        rebuildMail()
        rebuildCalendars()
        loadCalendarSources()
        await reload()
    }

    /// Календари ящиков Exchange — рядом с календарём macOS.
    private func rebuildCalendars() {
        let exchange = accounts.filter { $0.kind == .exchange }
        for account in exchange where exchangeCalendars[account.id] == nil {
            let accountID = account.id
            exchangeCalendars[account.id] = ExchangeCalendar(
                account: account,
                password: { [passwords] in passwords.password(for: accountID) },
                log: { DebugLog.write("календарь \(account.email): \($0)") })
        }
        for id in exchangeCalendars.keys where !exchange.contains(where: { $0.id == id }) {
            exchangeCalendars[id] = nil
        }
        let ordered = exchange.compactMap { exchangeCalendars[$0.id] }
        calendarSource.replaceSources([systemCalendar] + ordered)
        meetingAlerts.refresh(force: true)
        if !options.demo { scheduling = ordered.first?.service }
    }

    var accessProblem: String? { calendarSource.accessProblem }

    func start() async {
        // Уведомления и Trunook — у настоящей модели; модель обучения
        // перехватила бы у неё ответы из уведомлений и из выреза.
        if !options.tour {
            notifier.activate()
        }
        loadWeather()
        phone.start(model: self)
        // Проверяем только выбранный движок.
        Task { await ai.refresh() }
        await calendarSource.requestAccess()
        meetingAlerts.start(model: self)
        loadCalendarSources()
        for account in accounts {
            if let provider = providers[account.id] { await startSync(provider) }
        }
        // Сверка адреса Exchange — в фоне: запуск ждать её не должен.
        Task { await refreshExchangeAddresses() }
        await reload()
        await loadFolders()
        await loadBusyDays()
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let before = self.now
                let wasToday = self.showsToday
                let panelWasToday = self.calendar.isDate(self.dayCalendarDay, inSameDayAs: before)
                self.now = Date().addingTimeInterval(self.clockOffset)
                // Наступил новый день (или Mac проснулся назавтра), а на
                // экране было «сегодня» — перейти на новый и вернуть шкалу
                // к красной линии. Иначе окно оставалось на вчерашнем дне.
                if wasToday, !self.calendar.isDate(before, inSameDayAs: self.now) {
                    self.showToday()
                }
                if panelWasToday, !self.calendar.isDate(before, inSameDayAs: self.now) { self.showDayCalendarToday() }
                self.recompute()
                self.loadWeather()
                if !self.options.tour {
                    Task { await self.trunook.tick() }
                    Task { await self.autoJoin.tick() }
                    self.meetingAlerts.refresh()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        if !options.tour { await autoJoin.tick() }
        if options.trunookProbe { await trunook.probe() }
    }

    /// Окно обучения закрыли — его часы больше не нужны.
    func stop() {
        timer?.invalidate()
        timer = nil
        meetingAlerts.stop()
    }

    // MARK: - Данные

    private var reloadGeneration = 0

    func reload() async {
        reloadGeneration += 1
        let generation = reloadGeneration
        let requestedDay = day
        now = Date().addingTimeInterval(clockOffset)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        // Почта — от порога «Не разобрано» (или от выбранного дня, если он
        // раньше): отложенное письмо могло приехать на этот день из прошлого.
        // В неделе — от её понедельника: письма показываются на всех днях.
        // Несколько дней: неделя — её дни; день — он и неделя вперёд
        // (сводка дня справа показывает её по дням).
        let span: [Date] = showsWeek ? weekDays : summaryDays(from: day)
        let spanStart = span.min()
        let spanEnd = span.max().flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
        let mailFrom = min(spanStart ?? day, mailCutoff, reopenedSince ?? mailCutoff)
        let mailTo = max(spanEnd ?? dayEnd, now.addingTimeInterval(60))
        do {
            let loaded = try await mail.messages(from: mailFrom, to: mailTo)
            guard reloadGeneration == generation, day == requestedDay else { return }
            allMail = loaded
            loadedMailFrom = mailFrom
            if options.demo, !seededTodayDemo {
                seededTodayDemo = true
                if let example = loaded.filter({ item in
                    guard let info = item.mail else { return false }
                    return !info.isBulk && !info.isAutomatic && !info.isInvitation && !isMine(info.from) && status(of: item) == .open
                }).max(by: { $0.time < $1.time }) {
                    todayPinnedDates[example.id] = example.time
                }
            }
            clearFalseArchiveMarks()
            applyReopened()
            noticeNewMail()
        } catch {
            guard reloadGeneration == generation, day == requestedDay else { return }
            errorMessage = String(localized: "Почта не загрузилась: \(error.localizedDescription)")
        }
        if let first = spanStart, let spanEnd {
            // Все дни одним запросом; выбранный — из них же.
            let loaded = await calendarSource.items(from: first, to: spanEnd)
            guard reloadGeneration == generation, day == requestedDay else { return }
            weekItems = loaded
            events = weekItems.filter { $0.overlaps(from: day, to: dayEnd) }
        } else {
            weekItems = []
            let loaded = await calendarSource.items(from: requestedDay, to: dayEnd)
            guard reloadGeneration == generation, day == requestedDay else { return }
            events = loaded
        }
        let loadedOverdue = await calendarSource.overdueReminders(before: now)
        guard reloadGeneration == generation, day == requestedDay else { return }
        overdue = loadedOverdue
        weekItems = decorate(weekItems)
        events = decorate(events)
        recompute()
        calendarRevision += 1
        if showsDashboard { await loadDashboardFolders() }
        if options.demo, options.dashboardPreview == "history" {
            DebugLog.write("проба изоляции: общая почта \(allMail.count), история дашборда \(dashboardInboxHistory.count), раздел \(section.rawValue)")
        }
    }

    /// Письма, которые переносятся в архив прямо сейчас.
    private var archiving: Set<String> = []

    /// «В архиве» у письма, которое лежит во Входящих, — неправда: его
    /// вернули из архива в Outlook или на телефоне, или отметка досталась
    /// ему от другого письма (раньше номера писем Exchange повторялись).
    /// Такое письмо снова ждёт разбора.
    private func clearFalseArchiveMarks() {
        for item in allMail {
            guard let info = item.mail, !info.movedAway, !archiving.contains(item.id),
                  states[item.id]?.archivedAt != nil else { continue }
            DebugLog.write("отметка «в архиве» снята: письмо во Входящих")
            mark(item.id) { $0.archivedAt = nil }
        }
    }

    /// Пересобрать производные списки без обращения к источникам —
    /// после действия или когда сдвинулось «сейчас».
    private func recompute() {
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        if !trashed.isEmpty { allMail.removeAll { trashed.contains($0.id) } }
        let dayMail = allMail.filter { item in
            let time = StatusRules.effectiveTime(of: item, local: states[item.id])
            return time >= day && time < dayEnd
        }
        let shownMail = hideResolvedMail ? dayMail.filter { !isResolvedMail($0) } : dayMail
        hiddenDayMail = dayMail.count - shownMail.count
        dayItems = shownMail + events
        unresolved = (allMail + overdue)
            .filter { StatusRules.isUnresolved($0, local: states[$0.id], now: now, mailCutoff: mailCutoff) }
            .sorted { StatusRules.effectiveTime(of: $0, local: states[$0.id]) > StatusRules.effectiveTime(of: $1, local: states[$1.id]) }
        rebuildItemIndex()
        trunook.publishState()
        publishWidgets()
        refreshCancellations()
    }

    private func rebuildItemIndex() {
        // Письма из папок и найденное тоже открываются в правой панели.
        let retained = detachedDashboardItem.flatMap { $0.id == selectedID ? $0 : nil }.map { [$0] } ?? []
        let listed = folderItems + (searchResults ?? []) + liveMatches + relatedResults + dayCalendarPanelItems + retained
        let dashboardItems = showsDashboard ? dashboardInboxHistory + dashboardFolderItems.values.flatMap { $0 } : []
        byID = Dictionary((allMail + events + weekItems + overdue + listed + monthItems + dashboardItems + todayAgenda + todayPinnedHistory).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        restorePendingSelection()
    }

    /// Непрочитанные письма Входящих — число у раздела «Почта», в сводке дня,
    /// в виджете и в Trunook. От порога старых писем: кэш раньше него
    /// не загружен, и число скакало бы при листании таймлайна в прошлое.
    var inboxUnread: [TimelineItem] {
        let context = selectionContext()
        if let cached = unreadSelection, cached.source == allMail { return cached.items }
        let items = allMail.filter { item in
            guard let info = item.mail, !info.movedAway, !isRead(item),
                  !(info.from.normalizedAddress.map(context.ownAddresses.contains) ?? false) else { return false }
            let local = states[item.id]
            guard local?.archivedAt == nil, item.time >= mailCutoff || local?.reopenedAt != nil else { return false }
            return local?.snoozedUntil.map { $0 <= now } ?? true
        }
        .sorted { $0.time > $1.time }
        unreadSelection = MailSelection(source: allMail, items: items)
        return items
    }

    var overdueReminderItems: [TimelineItem] {
        overdue.filter { !status(of: $0).isDone }
    }

    /// Письма Входящих за день, на который приходится `date`, — по времени
    /// получения (сводка для шкалы дня Trunook).
    func mail(onDayOf date: Date) -> [TimelineItem] {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return allMail.filter { $0.time >= start && $0.time < end }
    }

    // MARK: - Календари

    func loadCalendarSources() {
        systemCalendars = calendarSource.calendars()
        applyCalendarColors()
        hideSystemCopiesOfExchange()
    }

    /// Календари как их отдал источник — со своими цветами, до замены.
    private var systemCalendars: [CalendarSourceInfo] = []

    /// Свой цвет календаря — и в списках календарей (настройки, выбор
    /// календаря у новой встречи), а не только на встречах.
    private func applyCalendarColors() {
        calendarSources = systemCalendars.map { source in
            var colored = source
            if let own = eventColorOverrides[EventColors.calendarKey(source.id)] { colored.color = own }
            return colored
        }
    }

    /// Свой ли цвет у календаря.
    func hasOwnColor(calendar id: String) -> Bool {
        eventColorOverrides[EventColors.calendarKey(id)] != nil
    }

    /// Поставить цвет всему календарю — только у себя: в Exchange, iCloud
    /// и у других людей календарь прежнего цвета. `nil` — цвет из календаря.
    func setCalendarColor(_ color: RGB?, for id: String) {
        let key = EventColors.calendarKey(id)
        let previous = eventColorOverrides[key]
        guard restoreEventColors([(key, color)]) else { return }
        applyCalendarColors()
        registerUndo(String(localized: "Цвет календаря")) { model in
            if model.restoreEventColors([(key, previous)]) {
                model.applyCalendarColors()
                model.registerUndo(String(localized: "Цвет календаря")) {
                    if $0.restoreEventColors([(key, color)]) { $0.applyCalendarColors() }
                }
            }
        }
        DebugLog.write("цвет календаря: \(color == nil ? "как в календаре" : "свой")")
    }

    private static let autoHiddenKey = "autoHiddenSystemExchangeMain"
    /// Первая версия прятала все календари Exchange из macOS, а напрямую
    /// читается только основной. Спрятанное ею лишнее возвращается.
    private static let oldAutoHiddenKey = "autoHiddenSystemExchange"
    static let mainCalendarTitles: Set<String> = ["календарь", "calendar"]

    /// Рабочий календарь, подключённый и в macOS, и напрямую, дал бы каждую
    /// встречу дважды. Копию основного календаря из macOS прячем — один раз:
    /// если её включат обратно в настройках, снова не спрячем. Прочие
    /// календари Exchange (общие, чужие) напрямую не читаются и остаются.
    private func hideSystemCopiesOfExchange() {
        guard !options.demo, !exchangeCalendars.isEmpty else { return }
        let defaults = UserDefaults.standard
        var changed = false
        if let old = defaults.stringArray(forKey: Self.oldAutoHiddenKey) {
            for id in old {
                guard let info = calendarSources.first(where: { $0.id == id }),
                      !Self.mainCalendarTitles.contains(info.title.lowercased()) else { continue }
                hiddenCalendars.remove(id)
                changed = true
            }
            defaults.removeObject(forKey: Self.oldAutoHiddenKey)
        }
        var done = Set(defaults.stringArray(forKey: Self.autoHiddenKey) ?? [])
        // Спрятанное по ошибке — делегированный календарь коллеги — вернуть.
        for id in done where calendarSources.contains(where: { $0.id == id && !$0.isSystemExchange }) {
            hiddenCalendars.remove(id)
            done.remove(id)
            changed = true
        }
        let copies = calendarSources.filter {
            $0.isSystemExchange && Self.mainCalendarTitles.contains($0.title.lowercased()) && !done.contains($0.id)
        }
        for copy in copies {
            hiddenCalendars.insert(copy.id)
            done.insert(copy.id)
            changed = true
        }
        guard changed else { return }
        defaults.set(Array(done).sorted(), forKey: Self.autoHiddenKey)
        defaults.set(Array(hiddenCalendars).sorted(), forKey: Self.hiddenCalendarsKey)
        calendarSource.hiddenCalendarIDs = hiddenCalendars
        DebugLog.write(copies.isEmpty ? "календари: возвращены спрятанные по ошибке"
                                       : "календари: копия основного календаря Exchange из macOS скрыта")
        Task { await reload() }
    }

    /// Показать или скрыть календарь (список напоминаний) на таймлайне.
    func setCalendar(_ id: String, visible: Bool) {
        if visible { hiddenCalendars.remove(id) } else { hiddenCalendars.insert(id) }
        calendarSource.hiddenCalendarIDs = hiddenCalendars
        meetingAlerts.refresh(force: true)
        // Тестовый режим настоящие настройки не трогает.
        if !options.demo {
            UserDefaults.standard.set(Array(hiddenCalendars).sorted(), forKey: Self.hiddenCalendarsKey)
        }
        Task {
            await reload()
            await loadBusyDays()
        }
    }

    // MARK: - Ящики

    private func makeProvider(for account: MailAccount) -> (any AccountMailProvider)? {
        if mailCache == nil {
            do {
                // Ключ — из Связки; не дала — временный: письма тогда не
                // лягут на диск читаемыми, а после перезапуска скачаются заново.
                let durableKey = Keychain.cacheKey()
                if let durableKey { configureDraftRecovery(key: durableKey) }
                let key = durableKey ?? {
                    DebugLog.write("почта: ключ кэша недоступен — кэш на время запуска")
                    return DataSealer.newKeyData()
                }()
                mailCache = try MailCache.open(sealer: DataSealer(keyData: key))
            } catch {
                errorMessage = String(localized: "Кэш почты не открылся: \(error)")
                return nil
            }
        }
        guard let mailCache else { return nil }
        // Кэш держит месяц: таймлайн листают назад, а «Не разобрано» — с порога.
        let monthAgo = calendar.date(byAdding: .day, value: -30, to: now) ?? mailCutoff
        let accountID = account.id
        let tag = "почта \(account.email)"
        return MailAccounts.provider(
            for: account,
            cache: mailCache,
            syncSince: min(mailCutoff, monthAgo),
            password: { [passwords] in passwords.password(for: accountID) },
            log: { DebugLog.write("\(tag): \($0)") }
        )
    }

    /// Собрать источник почты из подключённых ящиков. Без ящиков — тестовая почта.
    private func rebuildMail() {
        let boxes = accounts.compactMap { account in
            providers[account.id].map { CombinedMailProvider.Box(accountID: account.id, name: account.email, provider: $0) }
        }
        mail = boxes.isEmpty ? DemoMailProvider(clock: clock) : CombinedMailProvider(boxes)
        listPreviews.removeAll()
        resetConversationHistory()
        dashboardLoadGeneration += 1
        dashboardLoadTask?.cancel()
        dashboardLoadTask = nil
        dashboardHistoryError = false
        dashboardHistoryUpdated = nil
        dashboardFolderUpdated = [:]
        dashboardFolderItems = [:]
        dashboardInboxHistory = []
        todayAgendaGeneration += 1
        todayPinnedHistory = []
        todayHistoryLoading = false
        todayHistoryError = false
        loadedMailFrom = nil
        detachedDashboardItem = nil
        dashboardFolderErrors = []
        dashboardFolderLoading = false
        Task { await refreshAutoReplies() }
    }

    private static let mailMCPAccountKey = "mailMCPAccountID"
    private static let calendarMCPKey = "calendarMCPEnabled"
    @Published private(set) var mailMCPAccountID: String?
    @Published var calendarMCPEnabled = false {
        didSet {
            if !options.demo { UserDefaults.standard.set(calendarMCPEnabled, forKey: Self.calendarMCPKey) }
        }
    }

    func setMailMCPAccount(_ id: String?) {
        guard id != mailMCPAccountID else { return }
        if let id, !mailMCPBoxes.contains(where: { $0.accountID == id }) { return }
        mailMCPAccountID = id
        guard !options.demo else { return }
        if let id {
            UserDefaults.standard.set(id, forKey: Self.mailMCPAccountKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.mailMCPAccountKey)
        }
    }

    /// MCP выбирает конкретный ящик, без общих папок по нескольким аккаунтам.
    var mailMCPBoxes: [CombinedMailProvider.Box] {
        if let combined = mail as? CombinedMailProvider { return combined.boxes }
        if options.demo, let demo = mail as? DemoMailProvider {
            return [.init(accountID: demo.accountID, name: demo.displayName, provider: demo)]
        }
        return []
    }

    // MARK: - Автоответ

    /// Ящик в настройках автоответа. `supported` — автоответ ставится
    /// отсюда (Exchange); у IMAP общего способа нет, остаётся блокировка
    /// календаря.
    struct AutoReplyBox: Identifiable, Hashable {
        let id: String
        let title: String
        let supported: Bool
    }

    var autoReplyBoxes: [AutoReplyBox] {
        if accounts.isEmpty, options.demo {
            return [AutoReplyBox(id: "demo", title: String(localized: "Тестовая почта"), supported: true)]
        }
        return accounts.map { AutoReplyBox(id: $0.id, title: $0.email, supported: $0.kind == .exchange) }
    }

    private static var autoReplyUnsupported: MailNetworkError {
        .server(String(localized: "автоответ настраивается здесь только у ящиков Exchange"))
    }

    /// Автоответы, известные с сервера, по ящикам — для подсказки в панели связи.
    @Published private(set) var autoReplies: [String: AutoReply] = [:]
    /// Тестовый автоответ — в памяти, до выхода.
    private var demoAutoReply: AutoReply?

    /// Ящики, где автоответ отвечает сейчас.
    var activeAutoReplies: [(box: String, reply: AutoReply)] {
        autoReplyBoxes.compactMap { box in
            autoReplies[box.id].flatMap { $0.isActive(at: now) ? (box.title, $0) : nil }
        }
    }

    func loadAutoReply(_ boxID: String) async throws -> AutoReply {
        if boxID == "demo", accounts.isEmpty {
            let start = calendar.startOfDay(for: now)
            return demoAutoReply ?? AutoReply(start: start, end: start.addingTimeInterval(7 * 86_400))
        }
        guard let provider = providers[boxID] as? EWSMailProvider else { throw Self.autoReplyUnsupported }
        let reply = try await provider.autoReply()
        autoReplies[boxID] = reply
        return reply
    }

    private func refreshAutoReplies() async {
        for box in autoReplyBoxes where box.supported && box.id != "demo" {
            if let reply = try? await loadAutoReply(box.id) { autoReplies[box.id] = reply }
        }
    }

    /// Сохранить автоответ на сервере и, если просили, занять календарь
    /// на его срок. Ошибка — в `errorMessage`, `false`.
    func saveAutoReply(_ reply: AutoReply, for boxID: String, blockCalendar: Bool) async -> Bool {
        do {
            if boxID == "demo", accounts.isEmpty {
                demoAutoReply = reply
                autoReplies[boxID] = reply
            } else if autoReplyBoxes.first(where: { $0.id == boxID })?.supported == true {
                guard let provider = providers[boxID] as? EWSMailProvider else { throw Self.autoReplyUnsupported }
                try await provider.setAutoReply(reply)
                autoReplies[boxID] = reply
            }
            DebugLog.write("автоответ сохранён: \(reply.state.rawValue)")
        } catch {
            errorMessage = String(localized: "Автоответ не сохранился: \(MailAccounts.describe(error))")
            return false
        }
        guard blockCalendar else { return true }
        return await blockCalendarTime(from: reply.start, to: reply.end, boxID: boxID)
    }

    /// Занять календарь: событие «Нет на месте» с занятостью «нет на месте» —
    /// коллеги в планировщике видят отсутствие, а не свободное время. В
    /// календарь Exchange этого ящика, если он подключён напрямую, иначе —
    /// в календарь по умолчанию. Такое же событие на тот же срок второй
    /// раз не заводится.
    func blockCalendarTime(from start: Date, to end: Date, boxID: String) async -> Bool {
        guard end > start else {
            errorMessage = String(localized: "Конец срока раньше начала.")
            return false
        }
        let title = String(localized: "Нет на месте")
        let exchange = "ews-cal:\(boxID)"
        let calendarID = eventCalendars.first { $0.id == exchange }?.id ?? newEventCalendarID
        // Целые дни — событием на весь день: так его видно полосой сверху.
        let whole = calendar.startOfDay(for: start) == start && calendar.startOfDay(for: end) == end
        let existing = await calendarSource.items(from: start, to: end).contains { item in
            item.kind == .event && item.title == title && abs(item.time.timeIntervalSince(start)) < 60
        }
        if existing {
            DebugLog.write("блокировка календаря: такое событие уже есть")
            return true
        }
        var draft = EventDraft(title: title, start: start, end: end, isAllDay: whole, calendarID: calendarID)
        draft.outOfOffice = true
        do {
            try await calendarSource.create(draft)
            DebugLog.write("блокировка календаря: событие «нет на месте» создано")
            await reload()
            return true
        } catch {
            errorMessage = String(localized: "Календарь не заблокировался: \(MailAccounts.describe(error))")
            return false
        }
    }

    /// Два тестовых ящика: как выглядит работа с несколькими, без настоящих.
    private func useDemoBoxes() {
        let personal = MailAccount(id: "demo", email: "me@company.test", displayName: String(localized: "Я"),
                                   imapHost: "imap.company.test", imapUser: "me",
                                   smtpHost: "smtp.company.test", smtpPort: 587, smtpSecurity: .startTLS, smtpUser: "me")
        var second = personal
        second.id = "demo2"
        second.email = "ivan@icloud.test"
        second.imapHost = "imap.mail.me.com"
        second.smtpHost = "smtp.mail.me.com"
        accounts = [personal, second]
        syncStatuses = [
            personal.id: MailSyncStatus(lastSync: now.addingTimeInterval(-60)),
            second.id: MailSyncStatus(lastSync: now.addingTimeInterval(-120)),
        ]
        mail = CombinedMailProvider([
            .init(accountID: personal.id, name: personal.email, provider: DemoMailProvider(clock: clock)),
            .init(accountID: second.id, name: second.email,
                  provider: DemoMailProvider(clock: clock, accountID: second.id,
                                             me: Person(name: String(localized: "Я"), address: second.email), variant: 1)),
        ])
    }

    private func startSync(_ provider: any AccountMailProvider) async {
        let accountID = provider.account.id
        await provider.setChangeHandler { [weak self] in
            Task { @MainActor in await self?.mailChanged() }
        }
        await provider.setStatusHandler { [weak self] status in
            Task { @MainActor in self?.syncStatuses[accountID] = status }
        }
        await provider.start()
    }

    private func mailChanged() async {
        await reload()
        await reloadList()
        await loadFolders()
    }

    /// Проверить ящик на сервере и, если вход удался, сохранить и добавить.
    /// Тот же адрес ещё раз — это смена пароля или серверов: ящик заменяется,
    /// а скачанные письма и отметки остаются при нём.
    func connect(_ candidate: MailAccount, password typed: String) async throws {
        let log: @Sendable (String) -> Void = { DebugLog.write("почта \(candidate.email): \($0)") }
        let password = MailAccounts.cleanPassword(typed, for: candidate)
        // Сам пароль в журнал не пишется — только сколько знаков убрано.
        if password.count != typed.count { log("из пароля убраны пробелы: \(typed.count - password.count)") }
        var verified = try await MailAccounts.verify(candidate, password: password, log: log)
        let existing = accounts.firstIndex { $0.email.caseInsensitiveCompare(verified.email) == .orderedSame }
        if let existing { verified.id = accounts[existing].id }
        try Keychain.setPassword(password, for: verified.id, label: verified.email)
        passwords.remember(password, for: verified.id)
        log("пароль сохранён в Связке ключей")

        var updated = accounts
        if let existing { updated[existing] = verified } else { updated.append(verified) }
        try AccountStore.save(updated)
        log(existing == nil ? "ящик добавлен" : "настройки ящика обновлены")

        if let old = providers[verified.id] { await old.stop() }
        guard let provider = makeProvider(for: verified) else { return }
        providers[verified.id] = provider
        accounts = updated
        rebuildMail()
        rebuildCalendars()
        loadCalendarSources()
        await startSync(provider)
        await reload()
        await loadFolders()
    }

    // MARK: - Папки ящика

    /// Папки одного ящика — с их собственными id на сервере (для настроек).
    func folders(ofAccount accountID: String) async -> [MailFolder] {
        if let provider = providers[accountID] {
            return (try? await provider.folders()) ?? []
        }
        // Тестовый режим: у тестовых ящиков одинаковый набор папок.
        return await DemoMailProvider(clock: clock).folders()
    }

    /// Куда кнопка «В архив» переносит письма этого ящика; `nil` — найти архив самим.
    /// Ящик перезапускается с новой настройкой; пароль берётся из памяти
    /// (`PasswordCache`), Связку ключей заново не спрашиваем.
    func setArchiveFolder(_ folderID: String?, for accountID: String) async {
        guard let index = accounts.firstIndex(where: { $0.id == accountID }),
              accounts[index].archiveFolder != folderID else { return }
        var updated = accounts
        updated[index].archiveFolder = folderID
        if options.demo {
            accounts = updated
            return
        }
        do {
            try AccountStore.save(updated)
        } catch {
            errorMessage = String(localized: "Настройка не сохранилась: \(error.localizedDescription)")
            return
        }
        accounts = updated
        DebugLog.write("почта \(updated[index].email): папка архива \(folderID == nil ? "— автоматически" : "выбрана")")
        if let old = providers[accountID] { await old.stop() }
        guard let provider = makeProvider(for: updated[index]) else { return }
        providers[accountID] = provider
        rebuildMail()
        await startSync(provider)
        await reload()
        await loadFolders()
    }

    /// Отключить ящик: пароль из Связки ключей и кэш его писем удаляются.
    func disconnect(_ accountID: String) async {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return }
        if mailMCPAccountID == accountID { setMailMCPAccount(nil) }
        if let provider = providers[accountID] { await provider.stop() }
        Keychain.deletePassword(for: accountID)
        passwords.forget(accountID)
        try? mailCache?.forget(account: accountID)
        let remaining = accounts.filter { $0.id != accountID }
        try? AccountStore.save(remaining)
        DebugLog.write("почта: ящик \(account.email) отключён")
        providers[accountID] = nil
        for (id, draft) in conversationDrafts where draft.reply.accountID == accountID {
            draft.detach()
            conversationDrafts[id] = nil
        }
        syncStatuses[accountID] = nil
        accounts = remaining
        let pins = todayPinnedDates.filter { !$0.key.hasPrefix("mail:\(accountID):") }
        if let data = try? JSONEncoder().encode(pins), (try? store.setMeta(Self.todayPinsKey, String(decoding: data, as: UTF8.self))) != nil {
            todayPinnedDates = pins
        }
        rebuildMail()
        rebuildCalendars()
        loadCalendarSources()
        if selectedItem?.mail?.accountID == accountID { selectedID = nil }
        await reload()
        await loadFolders()
    }

    /// Проверить почту сейчас: один ящик или все.
    func refreshMail(_ accountID: String? = nil) {
        let targets = accountID.map { id in providers[id].map { [$0] } ?? [] } ?? Array(providers.values)
        for provider in targets {
            Task {
                do {
                    try await provider.refresh()
                } catch {
                    // Ошибку покажет строка состояния ящика; всплывающее окно —
                    // только если проверку попросили для него одного.
                    if accountID != nil { errorMessage = MailAccounts.describe(error) }
                }
            }
        }
    }

    /// Состояние всей почты для строки внизу окна: идёт ли обновление,
    /// первая ошибка (с адресом ящика, если их несколько) и самое давнее
    /// обновление — по нему видно, не отстал ли какой-то ящик.
    var mailStatus: MailSyncStatus? {
        let known = accounts.compactMap { account in syncStatuses[account.id].map { (account, $0) } }
        guard !known.isEmpty else { return nil }
        let failing = known.first { $0.1.error != nil }
        let error = failing.map { accounts.count > 1 ? "\($0.0.email): \($0.1.error!)" : $0.1.error! }
        let times = known.compactMap(\.1.lastSync)
        return MailSyncStatus(
            lastSync: times.count == known.count ? times.min() : nil,
            error: error,
            isSyncing: known.contains { $0.1.isSyncing }
        )
    }

    /// Почта с запуска ещё ни разу не обновилась: пустое «Не разобрано» —
    /// это «ещё не знаем», а не «всё разобрано». Ящик с ошибкой не ждём —
    /// о ней скажет строка состояния.
    var isAwaitingFirstMail: Bool {
        accounts.contains { account in
            guard let status = syncStatuses[account.id] else { return true }
            return status.lastSync == nil && status.error == nil
        }
    }

    /// Подпись почты: адрес единственного ящика или «2 ящика».
    var mailName: String { mail.displayName }

    /// Адрес ящика, куда пришло письмо, — когда ящиков несколько.
    func accountName(of item: TimelineItem) -> String? {
        guard accounts.count > 1, let id = item.mail?.accountID else { return nil }
        return accounts.first { $0.id == id }?.email
    }

    /// С какого ящика отвечать: письмо — с того, куда оно пришло; встреча —
    /// с того, чей адрес среди участников; иначе с первого.
    func senderAccount(for item: TimelineItem) -> String? {
        let ids = Set(accounts.map(\.id))
        if let id = item.mail?.accountID, ids.contains(id) { return id }
        if let event = item.event {
            let addresses = ([event.organizer].compactMap { $0 } + event.attendees.map(\.person))
                .compactMap(\.normalizedAddress)
            if let match = accounts.first(where: { addresses.contains($0.email.lowercased()) }) { return match.id }
        }
        return accounts.first?.id
    }

    // MARK: - Папки и поиск

    // MARK: - Порядок папок

    /// Порядок папок в списке писем (id папок), заданный в настройках.
    /// Новые папки, которых в нём нет, — в конце, в порядке сервера.
    @Published var folderOrder: [String] = UserDefaults.standard.stringArray(forKey: "folderOrder") ?? [] {
        didSet { if !options.demo { UserDefaults.standard.set(folderOrder, forKey: "folderOrder") } }
    }
    /// Какие папки стоят вкладками. `nil` — как по умолчанию: Входящие,
    /// Отправленные, Архив.
    @Published var folderTabs: [String]? = UserDefaults.standard.stringArray(forKey: "folderTabs") {
        didSet { if !options.demo { UserDefaults.standard.set(folderTabs, forKey: "folderTabs") } }
    }

    var orderedFolders: [MailFolder] {
        let rank = Dictionary(folderOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return folders.enumerated()
            .sorted { lhs, rhs in
                let left = rank[lhs.element.id] ?? folderOrder.count + lhs.offset
                let right = rank[rhs.element.id] ?? folderOrder.count + rhs.offset
                return left < right
            }
            .map(\.element)
    }

    private var defaultTabs: [String] {
        [MailFolder.Role.inbox, .sent, .archive].compactMap { role in folders.first { $0.role == role }?.id }
    }

    func isTab(_ folder: MailFolder) -> Bool {
        (folderTabs ?? defaultTabs).contains(folder.id)
    }

    func setTab(_ folder: MailFolder, _ on: Bool) {
        var tabs = folderTabs ?? defaultTabs
        tabs.removeAll { $0 == folder.id }
        if on { tabs.append(folder.id) }
        folderTabs = tabs
    }

    func moveFolders(from source: IndexSet, to destination: Int) {
        var ids = orderedFolders.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        folderOrder = ids
    }

    /// Вернуть порядок сервера и вкладки по умолчанию.
    func resetFolderOrder() {
        folderOrder = []
        folderTabs = nil
    }

    private var folderLoadSequence = 0

    func loadFolders() async {
        await updateFolderList()
        await loadReplyDrafts()
    }

    private func updateFolderList() async {
        folderLoadSequence += 1
        let sequence = folderLoadSequence
        let source = mail
        let updated = (try? await source.folders()) ?? []
        guard sequence == folderLoadSequence, source === mail else { return }
        let inboxBefore = inboxFolderID
        if folders != updated { folders = updated }
        // Папка отключённого ящика (или удалённая на сервере) — назад во Входящие.
        if case .folder(let id) = listMode, !folders.contains(where: { $0.id == id }), !folders.isEmpty || accounts.isEmpty {
            show(list: .inbox)
        } else if listMode == .inbox, inboxFolderID != inboxBefore {
            // Список папок пришёл впервые (или сменился ящик) — теперь
            // понятно, какую папку показывать.
            await reloadList()
        }
    }

    /// Входящие — общие для всех ящиков, если их несколько.
    var inboxFolderID: String? { mainMailFolder(.inbox)?.id }

    /// Папка, которую показывает список.
    var listFolderID: String? {
        switch listMode {
        case .inbox: return inboxFolderID
        case .folder(let id): return id
        }
    }

    /// Открыта ли в списке эта папка — Входящие тоже узнаются по своему id.
    func isListing(folderID id: String) -> Bool { listFolderID == id }

    /// Черновики из «Черновиков» всех ящиков.
    func loadReplyDrafts() async {
        var found: [TimelineItem] = []
        for folder in folders where folder.role == .drafts {
            found += (try? await mail.messages(inFolder: folder.id, limit: 200)) ?? []
        }
        draftItems = found
        replyDraftTargets = Set(found.compactMap(ReplyDrafts.target))
    }

    func show(list requested: ListMode) {
        // Входящие из дерева папок и из капсулы — тот же список, что по умолчанию.
        clearRelated()
        let mode: ListMode = if case .folder(let id) = requested, id == inboxFolderID { .inbox } else { requested }
        guard mode != listMode else { return }
        showDayOverview()
        multiSelection = []
        listMode = mode
        searchResults = nil
        scheduleLiveSearch()
        Task { await reloadList() }
    }

    /// Через четверть секунды после набора — поиск по кэшу писем: он
    /// мгновенный и находит всё, что синхронизировано, а не только то, что
    /// сейчас в списке. Текст писем на сервере — по Return (`searchOnServer`).
    private func scheduleLiveSearch() {
        liveSearch?.cancel()
        let text = effectiveSearch
        guard !text.isEmpty else {
            if !liveMatches.isEmpty { liveMatches = [] }
            return
        }
        let folder = listFolderID
        liveSearch = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            let found = (try? await mail.search(text, inFolder: folder, fullText: false)) ?? []
            guard !Task.isCancelled, effectiveSearch == text, listFolderID == folder else { return }
            for item in found where byID[item.id] == nil { byID[item.id] = item }
            liveMatches = found
        }
    }

    private func reloadList() async {
        let mode = listMode
        guard let id = listFolderID else {
            folderItems = []
            recompute()
            return
        }
        isLoadingList = true
        defer { isLoadingList = false }
        do {
            let items = try await mail.messages(inFolder: id, limit: 300)
            guard listMode == mode, listFolderID == id else { return }
            folderItems = items
            recompute()
        } catch {
            errorMessage = String(localized: "Папка не открылась: \(MailAccounts.describe(error))")
        }
    }

    func isMine(_ person: Person) -> Bool {
        person.normalizedAddress.map { mail.ownAddresses.contains($0) } ?? false
    }

    func correspondent(of item: TimelineItem) -> String {
        guard let info = item.mail else { return item.subtitle }
        if chatsByPerson {
            return MailConversations.correspondent(of: info, ownAddresses: mail.ownAddresses).display
        }
        if isMine(info.from), let recipient = info.to.first ?? info.cc.first { return recipient.display }
        return info.from.display
    }

    struct ReplyTemplateError: Error, Equatable {
        let code: String
        let message: String
    }

    enum RecipientRole {
        /// Письмо только мне: других получателей ни в «Кому», ни в копии.
        case onlyMe
        case to, cc
    }

    /// Моя роль в письме: единственный адресат, один из адресатов или только
    /// копия. У своего письма и у того, где меня нет в заголовках
    /// (рассылка, скрытая копия), — `nil`.
    func recipientRole(of item: TimelineItem) -> RecipientRole? {
        guard showRecipientMarks, let info = item.mail, !isMine(info.from) else { return nil }
        if info.to.contains(where: isMine) {
            return (info.to + info.cc).allSatisfy(isMine) ? .onlyMe : .to
        }
        if info.cc.contains(where: isMine) { return .cc }
        return nil
    }

    /// Подпись строки списка: отправитель, а у своего письма — кому оно ушло.
    func subtitle(of item: TimelineItem) -> String {
        if let info = item.mail, isMine(info.from), let first = info.to.first {
            return "→ " + first.display + (info.to.count > 1 ? String(localized: " и ещё \(info.to.count - 1)") : "")
        }
        return item.subtitle
    }

    // Снимки массивов и словарей разделяют память с моделью до первой записи.
    // Выбор письма, фокус и раскрытие не меняют ни поиск, ни порядок выдачи.
    private struct ListInput: Equatable {
        let source, extra: [TimelineItem]
        let search: String
        let label: MailLabel?
        let labels: [String: StoredLabel]
        let priorities: [String: Priority]?
        let states: [String: LocalState]
        let excluded: Set<String>
    }
    private var listCache: (input: ListInput, items: [TimelineItem])?

    var listItems: [TimelineItem] {
        let related = relatedTarget != nil
        let local = !related && searchResults == nil
        let source = related ? relatedResults : searchResults ?? folderListBase
        let search = local ? effectiveSearch : ""
        let label = local && listMode == .inbox ? labelFilter : nil
        var excluded = trashed
        if !showsMailConversations {
            excluded.formUnion(archiving)
            excluded.formUnion(chatMoves.pendingIDs)
        }
        let input = ListInput(source: source, extra: search.isEmpty || label != nil ? [] : liveMatches,
                              search: search, label: label, labels: label == nil ? [:] : labels,
                              priorities: sortByPriority && !related ? priorities : nil,
                              states: search.isEmpty ? [:] : states, excluded: excluded)
        if let listCache, listCache.input == input { return listCache.items }
        var items = filteredListItems(input)
        if input.priorities != nil { items = PrioritySort.sorted(items, priority: priority(of:)) }
        listCache = (input, items)
        return items
    }

    /// Диалоги списка: при включённой группировке — письма одной переписки
    /// вместе, иначе каждое письмо само по себе.
    var listThreads: [MailThread] {
        if showsMailConversations { return conversations.threads }
        let items = listItems
        return threads(for: items, context: effectiveSearch.isEmpty ? [] : folderListBase,
                       sent: groupThreads && sentRequest != nil ? conversationSent : [])
    }

    var dashboardThreads: [MailThread] {
        threads(for: dashboardVisibleItems, context: dashboardSearch.isEmpty ? [] : dashboardAllUnread ? inboxUnread : dashboardFilter.map(dashboardItems(for:)) ?? [])
    }

    private struct ThreadCache {
        let items: [TimelineItem]
        let context: [TimelineItem]
        let sent: [TimelineItem]?
        let excluded: Set<String>
        let states: [String: LocalState]
        let grouped: Bool
        let threads: [MailThread]
    }
    private var threadCache: ThreadCache?

    // В IMAP и Exchange чтение папки может включать синхронизацию за месяц.
    // Один снимок на весь раздел, независимо от числа открытых переписок.
    struct SentRequest: Equatable {
        let provider: ObjectIdentifier
        let folders: [String]
        let revision: Int
        let interval: Int
    }

    @Published private var sentRevision = 0
    @Published private var conversationSent: [TimelineItem] = []
    @Published private(set) var sentHistoryIncomplete = false
    private var lastSentRequest: SentRequest?
    private var conversationCache: (input: ConversationInput, result: MailConversations)?
    private var conversationDrafts: [String: ConversationDraft] = [:]
    @Published private(set) var chatMoves = ConversationMoves()
    @Published var chatContext = ChatContext()
    var chatChainTask: Task<Void, Never>?
    @Published var chatArchiveRequest: ChatContext.ArchiveRequest?
    @Published var chatArchivePreview: ChatContext.ArchivePreview?
    private var updatingChatSelection = false
    @Published private var chatHistoryRevision = 0

    struct ChatHistoryRequest: Equatable {
        let provider: ObjectIdentifier
        let folders: Set<String>
        let byPerson: Bool
        let revision: Int
    }

    var chatHistoryRequest: ChatHistoryRequest? {
        guard showsMailConversations, relatedTarget == nil else { return nil }
        // Не включаем черновики, спам, корзину и папки отключённых ящиков.
        let allowed = folders.filter { [.inbox, .sent, .archive, .other].contains($0.role) }
        guard !allowed.isEmpty else { return nil }
        return ChatHistoryRequest(provider: ObjectIdentifier(mail), folders: Set(allowed.map(\.id)),
                                  byPerson: groupMailByPerson, revision: chatHistoryRevision)
    }

    @Published private var chatHistory: MailConversations.History? {
        didSet { openHistory = nil }
    }
    private var loadedHistoryRequest: ChatHistoryRequest?
    private var openHistory: (thread: MailThread, excluded: Set<String>, letters: [TimelineItem])?

    func loadChatHistory() async {
        guard !Task.isCancelled else { return }
        let current = chatHistoryRequest
        // При возвращении в раздел оставляем уже показанную переписку,
        // пока заголовки того же ящика обновляются в фоне.
        if current != loadedHistoryRequest {
            if chatHistory != nil { chatHistory = nil }
            loadedHistoryRequest = nil
        }
        guard let request = current else { return }
        let source = mail
        let history = await Self.localHistory(source, request: request)
        guard !Task.isCancelled, source === mail, request == chatHistoryRequest else { return }
        loadedHistoryRequest = request
        chatHistory = history
    }

    /// Расшифровка заголовков и сборка указателя по адресам не должны
    /// задерживать набор ответа. На сервер за старыми письмами не обращаемся.
    private nonisolated static func localHistory(_ source: any MailProvider,
                                                 request: ChatHistoryRequest) async -> MailConversations.History {
        let local = await source.localMessages()
        let combined = source is CombinedMailProvider
        let letters = local.filter { item in
            guard let folder = chatFolderID(item, combined: combined) else { return false }
            return request.folders.contains(folder)
        }
        return MailConversations.History(letters, ownAddresses: source.ownAddresses, groupByPerson: request.byPerson)
    }

    func conversation(for item: TimelineItem) -> MailThread {
        guard var thread = conversations.thread(containing: item.id) else {
            return MailThread(key: "letter:\(item.id)", items: [item])
        }
        guard relatedTarget == nil, let chatHistory else { return thread }
        let excluded = trashed.union(archiving)
        if let cached = openHistory, cached.thread == thread, cached.excluded == excluded {
            return MailThread(key: thread.key, items: cached.letters)
        }
        let current = listFolderID
        let inSent = folders.contains { $0.id == current && $0.role == .sent }
        let letters = chatHistory.letters(in: thread, excluding: excluded,
                                            recentSent: inSent ? folderItems : conversationSent)
        openHistory = (thread, excluded, letters)
        thread.items = letters
        return thread
    }

    func hasChatDraft(for id: String) -> Bool { conversationDrafts[id]?.isEmpty == false }

    /// Цель ответа фиксируется до первой правки. Смена строки или обновление
    /// списка не должны подставлять в набранный текст другого адресата.
    func conversationDraft(for item: TimelineItem) -> ConversationDraft? {
        if let draft = conversationDrafts[item.id] { return draft }
        guard var reply = windowReply(to: item, body: nil, all: true) else { return nil }
        if !options.demo { reply.accountID = item.mail?.accountID ?? reply.accountID }
        let draft = ConversationDraft(model: self, id: item.id, reply: reply)
        conversationDrafts[item.id] = draft
        return draft
    }

    func releaseEmptyDraft(_ draft: ConversationDraft) {
        if draft.isEmpty, !draft.sending, conversationDrafts[draft.id] === draft {
            conversationDrafts[draft.id] = nil
        }
    }

    var sentRequest: SentRequest? {
        let folderList = (section == .mail && !savedFiltersOpen) || (section == .home && !dashboardHome)
        guard folderList, showsMailConversations || groupThreads, !isShowingDrafts, relatedTarget == nil else { return nil }
        let sent = folders.filter { $0.role == .sent }
        let current = listFolderID
        guard !sent.isEmpty, !sent.contains(where: { $0.id == current }) else { return nil }
        // У общей папки один лимит на все ящики. Запрашиваем каждую отдельно.
        let individual = sent.filter { $0.accountName != nil }
        return SentRequest(provider: ObjectIdentifier(mail), folders: (individual.isEmpty ? sent : individual).map(\.id),
                           revision: sentRevision, interval: Int(now.timeIntervalSince1970 / 300))
    }

    func loadConversationSent() async {
        guard let request = sentRequest, request != lastSentRequest else { return }
        let source = mail
        var sent: [TimelineItem] = []
        var incomplete = false
        for folder in request.folders {
            guard !Task.isCancelled, request == sentRequest else { return }
            do { sent += try await source.messages(inFolder: folder, limit: 300) }
            catch { incomplete = true }
        }
        guard !Task.isCancelled, request == sentRequest, source === mail else { return }
        lastSentRequest = request
        sentHistoryIncomplete = incomplete
        conversationSent = sent
        if let chain = chatContext.chain, !chain.loading, chatArchiveRequest == nil {
            chatContext.chain?.letters = ConversationChain.letters(around: chain.anchor, among: chain.letters + sent)
        }
    }

    private func resetConversationHistory() {
        resetChatContext()
        chatArchiveRequest = nil
        chatMoves = ConversationMoves()
        loadedHistoryRequest = nil
        chatHistory = nil
        lastSentRequest = nil
        conversationCache = nil
        sentHistoryIncomplete = false
        conversationSent = []
    }

    private func sentMailChanged() {
        sentRevision += 1
        let current = listFolderID
        if folders.contains(where: { $0.id == current && $0.role == .sent }) {
            Task { await reloadList() }
        }
    }

    private struct ConversationInput: Equatable {
        let matches, folder, inbox, sent: [TimelineItem]
        let moved: [TimelineItem]
        let retainedID: String?
        let excluded: Set<String>
        let byPriority: Bool
        let byPerson: Bool
        let ownAddresses: Set<String>
    }

    private var conversations: MailConversations {
        let current = listFolderID
        let role = folders.first { $0.id == current }?.role
        let related = relatedTarget != nil
        let input = ConversationInput(
            matches: listItems, folder: related ? [] : folderListBase,
            inbox: !related && (role != .inbox || groupMailByPerson) ? allMail : [],
            sent: !related && role != .sent ? conversationSent : [],
            moved: related ? [] : chatMoves.context,
            retainedID: selectedID.flatMap { chatMoves.item($0)?.id },
            excluded: trashed.union(archiving), byPriority: sortByPriority,
            byPerson: groupMailByPerson, ownAddresses: mail.ownAddresses
        )
        if let cache = conversationCache, cache.input == input { return cache.result }
        let context = (input.moved + input.folder + input.inbox + input.sent).filter {
            $0.mail?.movedAway != true && !input.excluded.contains($0.id)
        }
        let result = MailConversations(matches: input.matches, context: context, byPriority: input.byPriority,
                                       groupByPerson: input.byPerson, ownAddresses: input.ownAddresses,
                                       retaining: input.retainedID)
        openHistory = nil
        conversationCache = (input, result)
        return result
    }

    private func threads(for items: [TimelineItem], context: [TimelineItem], sent: [TimelineItem]? = nil) -> [MailThread] {
        let excluded = trashed.union(archiving).union(chatMoves.pendingIDs)
        if let target = relatedTarget, !items.isEmpty { return [MailThread(key: "related:" + target.id, items: items)] }
        if let cached = threadCache, cached.items == items, cached.context == context, cached.sent == sent,
           cached.excluded == excluded, cached.states == states, cached.grouped == groupThreads {
            return cached.threads
        }
        let grouped: [MailThread]
        if !groupThreads {
            grouped = items.map { MailThread(key: $0.id, items: [$0]) }
        } else if let sent {
            let recent = sent.filter { $0.mail?.movedAway == false && !excluded.contains($0.id) }
            grouped = ThreadGrouping.folderThreads(matches: items, context: context.filter { !excluded.contains($0.id) },
                                                   sent: recent, time: effectiveTime(of:))
        } else {
            let hits = Set(items.map(\.id))
            let candidates = items + context.filter { !hits.contains($0.id) }
            grouped = ThreadGrouping.group(candidates, time: effectiveTime(of:)).filter { thread in
                thread.items.contains { hits.contains($0.id) }
            }
        }
        threadCache = ThreadCache(items: items, context: context, sent: sent, excluded: excluded,
                                  states: states, grouped: groupThreads, threads: grouped)
        return grouped
    }

    @Published private(set) var relatedTarget: TimelineItem?
    private var relatedOpenedFromSummary = false
    @Published private(set) var relatedResults: [TimelineItem] = []
    @Published private(set) var relatedLoading = false
    @Published private(set) var relatedIncomplete = false
    private var relatedTask: Task<Void, Never>?
    private var dayCalendarPanelItems: [TimelineItem] = []

    func registerDayCalendarItems(_ items: [TimelineItem]) {
        dayCalendarPanelItems = items
        for item in items { byID[item.id] = item }
    }

    func findRelated(to item: TimelineItem) {
        if showsTodayQueue { show(.mail, restore: false) }
        let openedFromSummary = showsDashboard && (!dashboardListOpen || relatedOpenedFromSummary)
        clearRelated()
        relatedOpenedFromSummary = openedFromSummary
        if showsDashboard { dashboardListOpen = true }
        relatedTarget = item
        relatedResults = [item]
        relatedLoading = true
        threadDisclosure.collapsedInSearch.removeAll()
        byID[item.id] = item
        if showsDashboard { showDayOverview() } else { selectedID = item.id }
        relatedTask = Task {
            let result = await relatedLetters(to: item)
            guard !Task.isCancelled, relatedTarget?.id == item.id else { return }
            relatedResults = result.items
            for letter in result.items { byID[letter.id] = letter }
            relatedIncomplete = result.incomplete
            relatedLoading = false
            if showsDashboard, let selectedID, result.items.contains(where: { $0.id == selectedID }) {
                dashboardReaderOrder = result.items.map(\.id)
            }
        }
    }

    /// Сброс переписки возвращает именно тот экран, откуда её открыли.
    func exitRelated() {
        let returnToSummary = showsDashboard && relatedOpenedFromSummary
        clearRelated()
        if returnToSummary { closeDashboardList() }
    }

    func clearRelated() {
        relatedOpenedFromSummary = false
        guard relatedTarget != nil || relatedTask != nil else { return }
        relatedTask?.cancel()
        relatedTask = nil
        relatedTarget = nil
        relatedResults = []
        relatedLoading = false
        relatedIncomplete = false
    }

    func openDashboardFilter(_ id: UUID) {
        clearRelated()
        dashboardAllUnread = false
        dashboardWidgetCallFilter = nil
        dashboardSelectedFilter = id
        dashboardSearch = ""
        dashboardListOpen = true
        assistantOpen = false
        phoneOpen = false
        dayCalendarOpen = false
        showDayOverview()
    }

    func openDashboardUnread() {
        clearRelated()
        dashboardAllUnread = true
        dashboardWidgetCallFilter = nil
        dashboardSearch = ""
        dashboardListOpen = true
        assistantOpen = false
        phoneOpen = false
        dayCalendarOpen = false
        showDayOverview()
    }

    func openDashboardMissedCalls(days: Int) {
        clearRelated()
        dashboardAllUnread = false
        dashboardWidgetCallFilter = DashboardFilter(name: "", condition: .missedCalls, days: days)
        dashboardSearch = ""
        dashboardListOpen = true
        assistantOpen = false
        phoneOpen = false
        dayCalendarOpen = false
        showDayOverview()
    }

    func closeDashboardList() {
        clearRelated()
        dashboardAllUnread = false
        dashboardWidgetCallFilter = nil
        dashboardListOpen = false
        dashboardSearch = ""
        showDayOverview()
    }

    private var listPreviews: [String: ListMailPreview] = [:]
    private var previewTask: Task<MailBody?, Never>?
    private var bodyLoads: [String: Task<MailBody?, Never>] = [:]
    private var selectionBodyTask: Task<Void, Never>?

    private func fetchedBody(_ id: String) async -> MailBody? {
        if let existing = bodyLoads[id] { return await existing.value }
        let provider = mail
        let task = Task { try? await provider.peekBody(of: id) }
        bodyLoads[id] = task
        let result = await task.value
        bodyLoads[id] = nil
        return result
    }

    // У списка и видимых реплик одна очередь. Не ставим десятки запросов
    // перед чтением выбранного письма.
    private func previewBody(of id: String, skipCached: Bool) async -> MailBody? {
        // Кэш может ответить за долю миллисекунды. Ждём окончания чтения
        // без таймера и после каждого пробуждения отдаём приоритет выбору.
        while !Task.isCancelled {
            if skipCached, listPreviews[id] != nil { return nil }
            if selectedID == id, let body { return body }
            if let existing = bodyLoads[id] { return await existing.value }
            if let selectionBodyTask {
                await selectionBodyTask.value
            } else if let previewTask {
                _ = await previewTask.value
            } else {
                let task = Task {
                    defer { previewTask = nil }
                    return await fetchedBody(id)
                }
                previewTask = task
                return await task.value
            }
        }
        return nil
    }

    func listMailPreview(for item: TimelineItem) async -> ListMailPreview? {
        let id = item.id
        if let preview = listPreviews[id] { return preview }
        let source = mail
        guard let info = item.mail, let body = await previewBody(of: id, skipCached: true) else { return listPreviews[id] }
        let addresses = source.ownAddresses
        let recipients = (info.to + info.cc).filter { $0.normalizedAddress.map(addresses.contains) == true }
        let configuredNames = accounts.map(\.me).compactMap(\.name)
        let names = configuredNames + recipients.compactMap(\.name)
        let preview = await Task.detached(priority: .utility) {
            let text = ReplyHistory.stripQuoted(MailModel.plainText(body))
            let excerpt = String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(360))
            let mentionsMe = info.from.normalizedAddress.map(addresses.contains) != true
                && MailMention.matches(body, addresses: addresses, names: names)
            return ListMailPreview(text: excerpt, mentionsMe: mentionsMe)
        }.value
        guard source === mail else { return nil }
        if listPreviews.count >= 1000 { listPreviews.removeAll() }
        listPreviews[id] = preview
        return preview
    }

    /// Предпросмотр соседних реплик не меняет прочитанность. У обычных
    /// вложений оставляем только имена, встроенные картинки входят в текст.
    func conversationPreview(for item: TimelineItem) async -> (message: ConversationMessage, files: [String])? {
        let id = item.id
        let letter: MailBody?
        if selectedID == id {
            if body == nil { await selectionBodyTask?.value }
            guard !Task.isCancelled, selectedID == id else { return nil }
            letter = body
        } else {
            letter = await previewBody(of: id, skipCached: false)
        }
        guard let letter, !Task.isCancelled else { return nil }
        let sender = item.mail?.from.name
        return await Task.detached(priority: .utility) {
            let files = letter.attachments.filter { $0.contentID == nil }.map { AttachmentSaver.safeName($0.name) }
            return (ConversationMessage(letter, sender: sender), files)
        }.value
    }

    func loadChatChain(_ anchor: TimelineItem, known: [TimelineItem], liveID: UUID? = nil) async
        -> (letters: [TimelineItem], incomplete: Bool)? {
        let source = mail
        let revision = chatHistoryRevision
        let folders = chatFolders(for: anchor).filter { [.inbox, .sent, .archive, .other].contains($0.role) }
        let allowed = Set(folders.map(\.id))
        let combined = source is CombinedMailProvider
        let subject = ThreadGrouping.searchSubject(anchor.title)
        let account = anchor.mail?.accountID
        let provider = account.flatMap { providers[$0] as (any MailProvider)? } ?? source
        let accepts: @Sendable (TimelineItem) -> Bool = { letter in
            guard letter.mail?.accountID == account, let folder = Self.chatFolderID(letter, combined: combined) else { return false }
            return allowed.contains(folder)
        }
        // Пока читаются и расшифровываются заголовки всех папок, уже можно
        // показать ответы, известные из открытого чата. Для подтверждения
        // архивации используем только полный результат.
        async let local = provider.localMessages()
        if let liveID, known.count > 1 {
            let hidden = trashed.union(archiving)
            let first = await Task.detached(priority: .userInitiated) {
                let visible = known.filter { !hidden.contains($0.id) && accepts($0) }
                return ConversationChain.letters(around: anchor, among: visible)
            }.value
            guard !Task.isCancelled, source === mail, chatContext.chain?.id == liveID,
                  revision == chatHistoryRevision else { return nil }
            if first.count > 1 { chatContext.chain?.letters = first }
        }
        let history = await local
        guard !Task.isCancelled, source === mail, revision == chatHistoryRevision else { return nil }
        let excluded = trashed.union(archiving)
        let groups = [known, chatMoves.context, allMail, folderItems, conversationSent, history]
        let (candidates, cached) = await Task.detached(priority: .userInitiated) {
            var candidates: [TimelineItem] = []
            for group in groups {
                candidates.append(contentsOf: group.lazy.filter { !excluded.contains($0.id) && accepts($0) })
            }
            let cached: [TimelineItem]? = liveID == nil ? nil : ConversationChain.letters(around: anchor, among: candidates)
            return (candidates, cached)
        }.value
        guard !Task.isCancelled, source === mail, revision == chatHistoryRevision else { return nil }
        if let liveID, let cached {
            guard chatContext.chain?.id == liveID else { return nil }
            if chatContext.chain?.letters != cached { chatContext.chain?.letters = cached }
        }
        var extra: [TimelineItem] = []
        var incomplete = folders.isEmpty || subject.isEmpty
        if !subject.isEmpty {
            for folder in folders {
                guard !Task.isCancelled, source === mail else { return nil }
                do { extra += try await source.conversationCandidates(subject: subject, inFolder: folder.id) }
                catch { incomplete = true }
            }
        }
        guard !Task.isCancelled, source === mail else { return nil }
        let rejected = trashed.union(archiving)
        let resolved = await Task.detached(priority: .userInitiated) { [extra] in
            let additions = extra.filter { !rejected.contains($0.id) && accepts($0) }
            if additions.isEmpty, let cached { return cached }
            return ConversationChain.letters(around: anchor, among: candidates + additions)
        }.value
        guard !Task.isCancelled, source === mail, revision == chatHistoryRevision else { return nil }
        return (resolved, incomplete)
    }

    /// Ищем во всех пользовательских папках, в том числе в отправленных.
    func relatedLetters(to item: TimelineItem) async -> (items: [TimelineItem], incomplete: Bool) {
        var known = allMail + folderItems + liveMatches + (searchResults ?? []) + dashboardInboxHistory + dashboardFolderItems.values.flatMap { $0 }
        known.insert(item, at: 0)
        let subject = ThreadGrouping.searchSubject(item.title)
        var incomplete = false
        if !subject.isEmpty {
            do {
                let accountID = item.mail?.accountID
                let source: any MailProvider = accountID.flatMap { providers[$0] as (any MailProvider)? } ?? mail
                let folders = try await source.folders()
                for folder in folders where folder.role != .drafts {
                    if Task.isCancelled { break }
                    if let account = accountName(of: item), let name = folder.accountName, account != name { continue }
                    do { known += try await source.conversationCandidates(subject: subject, inFolder: folder.id) }
                    catch { incomplete = true }
                }
            } catch { incomplete = true }
        }
        var seen = Set<String>()
        known = known.filter { candidate in
            candidate.mail?.accountID == item.mail?.accountID && seen.insert(candidate.id).inserted
        }
        let thread = ThreadGrouping.group(known, time: \.time).first { $0.items.contains { $0.id == item.id } }
        var messageIDs = Set<String>()
        let selectedMessageID = item.mail?.messageID?.lowercased()
        let letters = (thread?.items ?? [item]).filter { candidate in
            guard let id = candidate.mail?.messageID?.lowercased(), !id.isEmpty else { return true }
            if id == selectedMessageID { return candidate.id == item.id }
            return messageIDs.insert(id).inserted
        }
        return (letters, incomplete)
    }

    /// Разделы по датам — у «Не разобрано», папок и результатов поиска;
    /// `nil`, если разделы выключены. Дату задаёт первая строка диалога.
    private var sectionCache: (threads: [MailThread], states: [String: LocalState], day: Date, sections: [(section: DateSection, threads: [MailThread])])?

    var listSections: [(section: DateSection, threads: [MailThread])]? {
        guard groupByDate, relatedTarget == nil else { return nil }
        let threads = listThreads
        let today = calendar.startOfDay(for: now)
        if let cached = sectionCache, cached.threads == threads, cached.states == states, cached.day == today { return cached.sections }
        let byHead = Dictionary(threads.map { ($0.head.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sections = DateSections.group(threads.map(\.head), time: effectiveTime(of:), now: now, calendar: calendar)
            .map { group in (section: group.section, threads: group.items.compactMap { byHead[$0.id] }) }
        sectionCache = (threads, states, today, sections)
        return sections
    }

    /// Строки списка в порядке показа: у диалога — первое письмо и, если он
    /// раскрыт, остальные.
    func rows(of threads: [MailThread]) -> [ListRow] {
        if showsMailConversations {
            // Секции уже получены из listThreads. Не запускаем поиск и
            // сортировку ещё раз для каждой даты.
            let index = conversationCache?.result ?? conversations
            return threads.compactMap { thread in
                index.target(of: thread).map { ListRow(item: $0, thread: thread, isMember: false) }
            }
        }
        let searching = isSearchingThreads
        let openAll = options.demo && options.openThreads
        var rows: [ListRow] = []
        rows.reserveCapacity(threads.count)
        for thread in threads {
            let grouped = thread.count > 1
            let open = grouped && threadDisclosure.isOpen(thread.key, searching: searching, openAll: openAll)
            rows.append(ListRow(item: thread.head, thread: grouped ? thread : nil, isMember: false, expanded: open))
            if open {
                for item in thread.items.dropFirst() {
                    rows.append(ListRow(item: item, thread: thread, isMember: true, expanded: true))
                }
            }
        }
        return rows
    }

    private var isSearchingThreads: Bool {
        if relatedTarget != nil { return true }
        return showsDashboard ? !dashboardSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : !effectiveSearch.isEmpty
    }

    func isThreadOpen(_ key: String) -> Bool {
        threadDisclosure.isOpen(key, searching: isSearchingThreads, openAll: options.demo && options.openThreads)
    }

    func toggleThread(_ key: String) {
        withAnimation(Motion.quick) {
            // От порядка видимых строк зависят также навигация сохранённого
            // фильтра и порядок писем в панели множественного выделения.
            if showsDashboard || !multiSelection.isEmpty { objectWillChange.send() }
            if isSearchingThreads {
                threadDisclosure.collapsedInSearch.formSymmetricDifference([key])
            } else {
                threadDisclosure.expanded.formSymmetricDifference([key])
            }
        }
    }

    /// В диалоге есть непрочитанное письмо.
    func hasUnread(_ thread: MailThread) -> Bool {
        thread.items.contains { $0.kind == .mail && !isRead($0) }
    }

    func toggleSection(_ section: DateSection) {
        withAnimation(HoverMotion.animation) {
            if collapsedSections.contains(section.key) {
                collapsedSections.remove(section.key)
            } else {
                collapsedSections.insert(section.key)
            }
        }
    }

    /// Что видно в списке: без писем свёрнутых разделов и свёрнутых диалогов —
    /// по ним ходят стрелки.
    var visibleListItems: [TimelineItem] {
        if showsTodayQueue { return [] }
        if showsDashboard { return rows(of: dashboardThreads).map(\.item) }
        guard let sections = listSections else { return rows(of: listThreads).map(\.item) }
        return sections.filter { !collapsedSections.contains($0.section.key) }
            .flatMap { rows(of: $0.threads).map(\.item) }
    }

    /// Письма открытой папки до фильтров поиска и меток.
    private var folderBaseCache: (source: [TimelineItem], trashed: Set<String>, states: [String: LocalState], mode: ListMode, now: Date, items: [TimelineItem])?

    var folderListBase: [TimelineItem] {
        if let cached = folderBaseCache, cached.source == folderItems, cached.trashed == trashed,
           cached.states == states, cached.mode == listMode, cached.now == now { return cached.items }
        let base = folderItems.filter { !trashed.contains($0.id) }
        let items: [TimelineItem]
        if listMode != .inbox {
            items = base
        } else {
            // Унесённое в архив и отложенное уходит из Входящих сразу, не
            // дожидаясь сервера; отложенное вернётся в свой срок.
            items = base.filter { item in
                let local = states[item.id]
                if local?.archivedAt != nil || item.mail?.movedAway == true { return false }
                return local?.snoozedUntil.map { $0 <= now } ?? true
            }
        }
        folderBaseCache = (folderItems, trashed, states, listMode, now, items)
        return items
    }

    private func filteredListItems(_ input: ListInput) -> [TimelineItem] {
        var result = input.source
        if !input.excluded.isEmpty { result.removeAll { input.excluded.contains($0.id) } }
        if let filter = input.label { result.removeAll { label(of: $0) != filter } }
        let query = MailSearchQuery(input.search)
        guard !query.isEmpty else { return result }
        result.removeAll { !query.matches($0) }
        if input.label != nil { return result }
        // К загруженному добавляется найденное по кэшу во всей папке.
        var known = Set(result.map(\.id))
        result += input.extra.filter { !input.excluded.contains($0.id) && query.matches($0) && known.insert($0.id).inserted }
        return result.sorted { effectiveTime(of: $0) > effectiveTime(of: $1) }
    }

    // MARK: - Заметки на день

    private var noteFiles: MarkdownNoteStore? { notesFolder.map(MarkdownNoteStore.init(root:)) }
    private var dailyNoteFiles: MarkdownNoteStore? { dailyNotesFolder.map(MarkdownNoteStore.init(root:)) }

    func noteStore(for key: String) -> MarkdownNoteStore? { NoteKeys.isDayKey(key) ? dailyNoteFiles : noteFiles }
    func noteFolder(for key: String) -> URL? { noteStore(for: key)?.root }

    private func configureNotes() {
        do {
            let root: URL
            if options.demo {
                root = FileManager.default.temporaryDirectory.appendingPathComponent("TrudaybookNotes-" + UUID().uuidString).appendingPathComponent("Notes")
            } else if let path = UserDefaults.standard.string(forKey: "notesFolder") {
                root = URL(fileURLWithPath: path, isDirectory: true)
            } else {
                root = try ItemStateStore.defaultURL().deletingLastPathComponent().appendingPathComponent("Notes", isDirectory: true)
            }
            // Выбранную человеком папку не создаём заново, если диск отключён.
            if options.demo || UserDefaults.standard.string(forKey: "notesFolder") == nil {
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            notesFolder = root
            if options.demo {
                dailyNotesFolder = root.appendingPathComponent("Daily", isDirectory: true)
                if let dailyNotesFolder { try FileManager.default.createDirectory(at: dailyNotesFolder, withIntermediateDirectories: true) }
            } else {
                // Старый каталог уже может содержать ежедневные файлы. Сохраняем
                // его как исходный путь, пока человек не выберет отдельную папку.
                dailyNotesFolder = UserDefaults.standard.string(forKey: "dailyNotesFolder").map { URL(fileURLWithPath: $0, isDirectory: true) } ?? root
                noteDailyTemplate = UserDefaults.standard.string(forKey: "noteDailyTemplate") ?? ""
                noteFreeTemplate = UserDefaults.standard.string(forKey: "noteFreeTemplate") ?? ""
                noteAITitles = UserDefaults.standard.bool(forKey: "noteAITitles")
                if UserDefaults.standard.string(forKey: "dailyNotesFolder") == nil {
                    UserDefaults.standard.set(root.path, forKey: "dailyNotesFolder")
                }
            }
            if !options.demo, store.meta("notesMarkdownMigrated") == nil {
                for note in store.allNotes() {
                    let files = noteStore(for: note.key) ?? MarkdownNoteStore(root: root)
                    let markdown = NoteRichText.markdown(text: note.text, rich: store.richNote(for: note.key))
                    let key: String
                    if NoteKeys.isFreeKey(note.key) {
                        let title = (NoteKeys.title(of: note.text) ?? String(localized: "Новая заметка"))
                            .replacingOccurrences(of: "/", with: "-")
                            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                        let name = title.isEmpty ? "Note" : String(title.prefix(45))
                        key = files.key(for: name + (NoteKeys.parse(name) == nil ? "" : " - Note") + ".md")
                    } else { key = note.key }
                    if let existing = try files.read(key) {
                        if existing.text == markdown { continue }
                        let original = try files.url(for: key).deletingPathExtension().lastPathComponent
                        let suffix = note.key.replacingOccurrences(of: NoteKeys.freePrefix, with: "")
                        let imported = files.key(for: original + " - " + suffix + ".md")
                        if (try files.read(imported))?.text == markdown { continue }
                        try files.write(markdown, key: imported, at: note.updated, createOnly: true)
                    } else { try files.write(markdown, key: key, at: note.updated, createOnly: true) }
                }
                try store.setMeta("notesMarkdownMigrated", "1")
            }
            refreshNoteDays()
        } catch { errorMessage = String(localized: "Папка заметок недоступна: \(error.localizedDescription)") }
    }

    func chooseNotesFolder(daily: Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = daily ? dailyNotesFolder : notesFolder
        panel.prompt = String(localized: "Выбрать папку")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            _ = try MarkdownNoteStore(root: url).entries(in: "")
            if daily { dailyNotesFolder = url } else { notesFolder = url }
            if !options.demo { UserDefaults.standard.set(url.path, forKey: daily ? "dailyNotesFolder" : "notesFolder") }
            refreshNoteDays()
            noteRevision += 1
        } catch { errorMessage = String(localized: "Папка заметок недоступна: \(error.localizedDescription)") }
    }

    func refreshNoteDays() {
        let notes = (try? dailyNoteFiles?.entries(in: ""))?.notes ?? []
        noteDays = Set(notes.filter { NoteKeys.isDayKey($0.key) && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map(\.key))
    }

    func noteURL(_ key: String) -> URL? { try? noteStore(for: key)?.url(for: key) }

    func readNote(_ key: String) throws -> StoredNote? {
        guard let files = noteStore(for: key) else { throw CocoaError(.fileReadNoSuchFile) }
        return try files.read(key)
    }

    /// Шаблон применяется только при первом открытии записи, которую ещё
    /// не создали. Просмотр календаря или запрос ассистента файл не создают.
    func prepareDailyNote(_ key: String) {
        guard NoteKeys.isDayKey(key), !noteDailyTemplate.isEmpty, let parsed = NoteKeys.parse(key, calendar: calendar) else { return }
        do {
            guard let files = dailyNoteFiles, try files.read(key) == nil else { return }
            let text = MarkdownNotes.template(noteDailyTemplate, date: key, title: Format.dayTitle(parsed.date))
            _ = saveNote(text.hasSuffix("\n") ? text : text + "\n", key: key, expected: "")
        } catch { errorMessage = String(localized: "Заметка не сохранилась: \(error.localizedDescription)") }
    }

    func note(for day: Date) -> String { noteContent(noteKey(.day, for: day)) }

    func setNote(_ text: String, for day: Date) { saveNote(text, key: noteKey(.day, for: day)) }

    func noteContent(_ key: String) -> String { (try? readNote(key))?.text ?? "" }

    /// Сохраняем исходный Markdown без преобразования; при изменении файла
    /// другим редактором текущая правка остаётся в поле и показывается ошибка.
    @discardableResult
    func saveNote(_ text: String, key: String, origin: AnyObject? = nil, expected: String? = nil) -> Bool {
        do {
            guard let noteFiles = noteStore(for: key) else { throw CocoaError(.fileWriteNoPermission) }
            let previous = try noteFiles.read(key)
            if let expected, (previous?.text ?? "") != expected {
                errorMessage = String(localized: "Файл заметки изменён вне приложения. Скопируйте свои правки и обновите список.")
                return false
            }
            try noteFiles.write(text, key: key, createOnly: previous == nil)
        } catch {
            errorMessage = String(localized: "Заметка не сохранилась: \(error.localizedDescription)")
            return false
        }
        NotificationCenter.default.post(name: .noteEdited, object: origin, userInfo: ["key": key])
        if NoteKeys.isDayKey(key) {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { noteDays.remove(key) }
            else { noteDays.insert(key) }
            trunook.noteChanged(key)
        }
        return true
    }

    func createNote(in folder: String, from text: String = "") -> String? {
        do {
            guard let noteFiles else { throw CocoaError(.fileWriteNoPermission) }
            return try noteFiles.createFreeNote(in: folder, from: text, template: noteFreeTemplate,
                                                date: noteKey(.day, for: now), fallbackTitle: String(localized: "Новая заметка"),
                                                dailyRoot: dailyNoteFiles?.root)
        } catch { errorMessage = String(localized: "Заметка не сохранилась: \(error.localizedDescription)"); return nil }
    }

    func renameNote(_ key: String, title: String, expected: String) -> String? {
        do {
            guard !NoteKeys.isDayKey(key), let files = noteFiles, try files.read(key)?.text == expected else { return nil }
            let finalTitle = NoteKeys.isDayKey(title) && noteURL(key)?.deletingLastPathComponent().path == dailyNoteFiles?.root.path ? title + " - " + String(localized: "Заметка") : title
            return try files.rename(key, to: finalTitle)
        } catch { errorMessage = String(localized: "Заметка не сохранилась: \(error.localizedDescription)"); return nil }
    }

    func deleteNote(_ key: String) -> Bool {
        do {
            guard let files = noteStore(for: key) else { throw CocoaError(.fileWriteNoPermission) }
            try files.trash(key)
            refreshNoteDays()
            noteRevision += 1
            return true
        } catch { errorMessage = String(localized: "Заметка не сохранилась: \(error.localizedDescription)"); return false }
    }

    func noteKey(_ period: NotePeriod, for date: Date) -> String {
        NoteKeys.key(period, for: date, calendar: calendar)
    }

    /// Что пойдёт в повестку дня: встречи и напоминания этого дня (из всех
    /// календарей, а не только показанного дня) и неразобранные письма.
    func agendaInput(for day: Date) async -> DayAgenda.Input {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let items = await calendarSource.items(from: start, to: end)
        let letters = unresolved.filter { $0.kind == .mail }
        return DayAgenda.input(dayItems: items, letters: letters, isImportant: isImportantLetter)
    }

    /// Тестовый режим: заметки рабочих дней месяца — для снимка итогов.
    func seedDemoNotes() {
        guard options.demo else { return }
        guard let noteFiles, let dailyNoteFiles, !demoNotesSeeded else { return }
        demoNotesSeeded = true
        for (key, text) in Demo.dayNotes(around: now, calendar: calendar) {
            try? dailyNoteFiles.write(text, key: key, createOnly: true)
        }
        let folder = String(localized: "Проекты")
        if let url = try? noteFiles.directory(folder) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        let planKey = noteFiles.fileKey(for: folder + "/" + String(localized: "План.md"))
        let heading = String(localized: "План проекта")
        let first = String(localized: "Согласовать сроки")
        let second = String(localized: "Собрать требования")
        let step = String(localized: "Задача")
        let status = String(localized: "Статус")
        var plan = ["---", "tags: [project, work]", "---", "# " + heading, "", "- [ ] " + first, "- [x] " + second,
                    "  - " + String(localized: "Следующий шаг"), "", "| \(step) | \(status) |", "| --- | --- |",
                    "| **\(first)** | " + String(localized: "В работе") + " |", "| \(second) | " + String(localized: "Готово") + " |", "", "#project"].joined(separator: "\n")
        if let source = NSApp.applicationIconImage.tiffRepresentation, let rep = NSBitmapImageRep(data: source),
           let png = rep.representation(using: .png, properties: [:]), let path = try? noteFiles.saveImage(png, noteKey: planKey) {
            plan += "\n\n![Trudaybook](\(path))\n"
        }
        let ideas = ["# " + String(localized: "Идеи к квартальному плану"), String(localized: "Сократить согласования до двух кругов"), "#ideas"].joined(separator: "\n")
        try? noteFiles.write(plan, key: planKey, createOnly: true)
        try? noteFiles.write(ideas, key: noteFiles.fileKey(for: String(localized: "Идеи.md")), createOnly: true)
        let nested = folder + "/" + String(localized: "Материалы")
        if let url = try? noteFiles.directory(nested) { try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        try? noteFiles.write("# " + String(localized: "Материалы") + "\n#project", key: noteFiles.fileKey(for: nested + "/" + String(localized: "План.md")), createOnly: true)
        refreshNoteDays()
    }

    private var demoNotesSeeded = false

    // MARK: - Виджеты

    /// Сводка для виджетов: встречи сегодня и завтра (из всех календарей, не
    /// только показанного дня), неразобранное, погода этого часа.
    func publishWidgets(forceCalendar: Bool = false) {
        guard !options.demo else { return }
        if widgets.calendarIsStale(now: now, force: forceCalendar) {
            let start = calendar.startOfDay(for: now)
            let end = calendar.date(byAdding: .day, value: 2, to: start) ?? start.addingTimeInterval(2 * 86_400)
            // Отметка — сразу, чтобы полминутный такт не просил снова, пока грузится.
            widgets.setCalendar([], at: now)
            Task {
                let items = await calendarSource.items(from: start, to: end)
                widgets.setCalendar(items, at: now)
                publishWidgets()
            }
            return
        }
        var weather: WidgetSnapshot.Weather?
        if let forecast = weekWeather, forecast.isFresh(at: now), let code = forecast.code(at: now, calendar: calendar) {
            let hour = forecast.hours.filter { $0.time <= now }.max { $0.time < $1.time }
            let day = forecast.day(now, calendar: calendar)
            weather = WidgetSnapshot.Weather(code: code, temperature: hour?.temperature, max: day?.max, min: day?.min)
        }
        widgets.publish(now: now, unresolved: inboxUnread, isImportant: isImportantLetter, weather: weather)
    }

    /// Важное письмо — высокий приоритет или метка «Важное».
    func isImportantLetter(_ item: TimelineItem) -> Bool {
        priority(of: item) == .high || label(of: item) == .important
    }

    /// Заметка дня по ключу `ГГГГ-ММ-ДД`: текст и когда правили.
    func dayNote(_ key: String) -> (text: String, updated: Date?) {
        let note = try? readNote(key)
        return (note?.text ?? "", note?.updated)
    }

    /// Заметку дня поправили в Trunook — забрать с его временем правки.
    func importNote(_ text: String, dayKey key: String, at date: Date) {
        do {
            guard let dailyNoteFiles else { return }
            try dailyNoteFiles.write(text, key: key, at: date)
            let has = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if has { noteDays.insert(key) } else { noteDays.remove(key) }
            noteRevision += 1
        } catch {
            DebugLog.write("Trunook: заметка дня не забралась")
        }
    }

    func hasNote(_ day: Date) -> Bool {
        noteDays.contains(ItemStateStore.dayKey(day, calendar: calendar))
    }

    // MARK: - Приоритеты

    /// Выбор человека, а без него — важность от отправителя.
    func priority(of item: TimelineItem) -> Priority {
        priorities[item.id] ?? item.mail?.senderPriority ?? .none
    }

    func setPriority(_ priority: Priority, for id: String) {
        // Совпало с важностью от отправителя — выбор не нужен, так сам
        // уровень и поменяется, если письмо придёт заново.
        let sender = item(id)?.mail?.senderPriority ?? .none
        let stored: Priority? = priority == sender ? nil : priority
        let previous = priorities[id]
        do {
            try store.setPriority(stored, for: id)
            priorities[id] = stored
            if previous != stored {
                registerUndo(String(localized: "Приоритет")) { $0.setPriority(previous ?? sender, for: id) }
            }
        } catch {
            errorMessage = String(localized: "Приоритет не сохранился: \(error.localizedDescription)")
        }
    }

    // MARK: - Метки и пересказ (модель Trunook)

    /// Метка письма: поставленная человеком или Trunook, иначе — по правилу.
    private struct RuleLabel {
        let address: String?
        let bulk: Bool
        let automatic: Bool
        let label: MailLabel?
    }
    private var ruleLabels: [String: RuleLabel] = [:]

    private func ruleLabel(of item: TimelineItem) -> MailLabel? {
        guard let info = item.mail else { return nil }
        if let stored = ruleLabels[item.id], stored.address == info.from.address,
           stored.bulk == info.isBulk, stored.automatic == info.isAutomatic { return stored.label }
        let guessed = MailLabelRules.guess(info)
        if ruleLabels.count >= 12_000 { ruleLabels.removeAll(keepingCapacity: true) }
        ruleLabels[item.id] = RuleLabel(address: info.from.address, bulk: info.isBulk, automatic: info.isAutomatic, label: guessed)
        return guessed
    }

    func label(of item: TimelineItem) -> MailLabel? {
        guard item.kind == .mail else { return nil }
        return labels[item.id]?.label ?? ruleLabel(of: item)
    }

    func labelSource(of item: TimelineItem) -> MailLabelSource? {
        labels[item.id]?.source ?? (ruleLabel(of: item) == nil ? nil : .rule)
    }

    /// Сколько неразобранных писем с такой меткой — для фильтра.
    /// Сколько писем с меткой во Входящих — для фильтра над списком.
    private var inboxLabelCache: (items: [TimelineItem], labels: [String: StoredLabel], counts: [MailLabel: Int])?

    var inboxLabelCounts: [MailLabel: Int] {
        let items = folderListBase
        if let cached = inboxLabelCache, cached.items == items, cached.labels == labels { return cached.counts }
        var counts: [MailLabel: Int] = [:]
        for item in items {
            if let label = label(of: item) { counts[label, default: 0] += 1 }
        }
        inboxLabelCache = (items, labels, counts)
        return counts
    }

    func setLabel(_ label: MailLabel?, for id: String, source: MailLabelSource = .user) {
        let stored = label.map { StoredLabel(label: $0, source: source) }
        do {
            try store.setLabel(stored, for: id, now: now)
            labels[id] = stored
        } catch {
            errorMessage = String(localized: "Метка не сохранилась: \(error.localizedDescription)")
        }
    }

    /// Включён ли ИИ: кнопки пересказа, шаблона, повестки видны. Почему
    /// модель всё же не ответит (нет Ollama, нет модели), скажет сама просьба.
    var aiEnabled: Bool { ai.enabled }

    /// Пересказ открытого письма местной моделью.
    func summarize(_ item: TimelineItem, again: Bool = false) {
        guard item.kind == .mail, let body, selectedID == item.id else { return }
        // Готовый или идущий пересказ не просим заново; неудавшийся — можно.
        if !again, let state = summaries[item.id] {
            if case .failed = state {} else { return }
        }
        let text = MailModel.plainText(body)
        guard !text.isEmpty else {
            summaries[item.id] = .failed(code: "empty", message: String(localized: "В письме нет текста для пересказа."))
            return
        }
        summaries[item.id] = .loading
        let info = item.mail
        func recipients(_ people: [Person]) -> [ModelPrompts.Recipient] {
            people.map { person in
                let display = [person.name, person.address.map { "<\($0)>" }].compactMap { $0 }.joined(separator: " ")
                return ModelPrompts.Recipient(display: display, isReader: isMine(person))
            }
        }
        // Кто читает: имя ящика, куда пришло письмо, и все свои адреса.
        let account = info.flatMap { mail in accounts.first { $0.id == mail.accountID } } ?? accounts.first
        let reader = ModelPrompts.Reader(name: account?.me.name, addresses: ownAddresses)
        let prompt = ModelPrompts.summary(subject: item.title, from: info.map { recipients([$0.from])[0].display } ?? "",
                                          to: recipients(info?.to ?? []), cc: recipients(info?.cc ?? []),
                                          reader: reader, text: text, language: AppLanguage.code, compact: ai.backend == .builtin)
        // В журнал — только где стоит читающий, без адресов и текста.
        let toList = recipients(info?.to ?? []), ccList = recipients(info?.cc ?? [])
        let inTo = toList.contains(where: \.isReader), inCc = ccList.contains(where: \.isReader), alone = toList.count == 1
        Task {
            switch await ai.complete(prompt, purpose: "пересказ письма, \(text.count) знаков, читающий \(inTo ? (alone ? "единственный в «Кому»" : "в «Кому»") : inCc ? "в копии" : "не в получателях")", precise: true) {
            case .success(let answer):
                if let summary = ModelPrompts.summaryText(answer) {
                    summaries[item.id] = .ready(summary)
                } else {
                    summaries[item.id] = .failed(code: "empty", message: String(localized: "Модель вернула пустой ответ."))
                }
            case .failure(let failure):
                summaries[item.id] = .failed(code: failure.code, message: failure.message)
            }
        }
    }

    /// Пересказ выделенного в письме или описании встречи. В журнал — только
    /// сколько знаков, сам текст — нет.
    func summarizeSelection(_ text: String) async -> Result<String, ReplyTemplateError> {
        if let problem = ai.problem {
            return .failure(.init(code: "disabled", message: problem))
        }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return .failure(.init(code: "empty", message: String(localized: "Выделите текст, который пересказать.")))
        }
        let prompt = ModelPrompts.selectionSummary(text, language: AppLanguage.code)
        switch await ai.complete(prompt, purpose: "пересказ выделенного, знаков \(text.count)", precise: true) {
        case .success(let answer):
            guard let summary = ModelPrompts.summaryText(answer) else {
                return .failure(.init(code: "empty", message: String(localized: "Модель вернула пустой ответ.")))
            }
            return .success(summary)
        case .failure(let failure):
            return .failure(.init(code: failure.code, message: failure.message))
        }
    }

    /// Правка выделенного в письме местной моделью. В журнал — только что
    /// и сколько знаков, сам текст — нет.
    func rewrite(_ text: String, _ action: ModelPrompts.Rewrite) async -> Result<String, ReplyTemplateError> {
        if let problem = ai.problem {
            return .failure(.init(code: "disabled", message: problem))
        }
        guard text.count <= ModelPrompts.maxRewriteText else {
            return .failure(.init(code: "long", message: String(localized: "Выделено слишком много — модель правит до \(ModelPrompts.maxRewriteText) знаков за раз.")))
        }
        let prompt = ModelPrompts.rewrite(text, action, language: AppLanguage.code)
        switch await ai.complete(prompt, purpose: "правка текста (\(action.rawValue)), знаков \(text.count)", precise: true) {
        case .success(let answer):
            guard let result = ModelPrompts.rewriteText(answer, original: text) else {
                return .failure(.init(code: "empty", message: String(localized: "Модель вернула пустой текст.")))
            }
            guard ModelPrompts.keepsFacts(result, from: text, exact: true) else {
                return .failure(.init(code: "facts", message: String(localized: "Модель изменила число, ссылку или пометку. Исходный текст сохранён.")))
            }
            return .success(result)
        case .failure(let failure):
            return .failure(.init(code: failure.code, message: failure.message))
        }
    }

    func completionHistory(for letter: TimelineItem, quote: String?) async -> [String] {
        guard let account = letter.mail?.accountID, !trashed.contains(letter.id) else { return [] }
        let provider = (providers[account] as (any MailProvider)?) ?? mail
        let combined = mail is CombinedMailProvider
        let allowed = Set(folders.filter { [.inbox, .sent, .archive, .other].contains($0.role) }.map(\.id))
        let excluded = trashed.union(archiving)
        var known = chatContext.chain?.letters ?? []
        known += chatMoves.context
        known += conversationSent
        known += folderItems
        known += liveMatches
        known += searchResults ?? []
        known += allMail
        let original = quote ?? (selectedID == letter.id ? body?.text : nil)
        return await MailCompletionHistory.texts(for: letter, original: original, among: known, provider: provider) { item in
            guard !excluded.contains(item.id), let folder = Self.chatFolderID(item, combined: combined) else { return false }
            return allowed.contains(folder)
        }
    }

    /// Шаблон опирается на последнее письмо и прошлую переписку. Непрочитанные
    /// письма из истории берём по фрагменту, чтобы не менять их отметку.
    func prepareReplyTemplate(for item: TimelineItem, body: MailBody? = nil, model: String? = nil) async -> Result<String, ReplyTemplateError> {
        let generation = ai.generation
        guard item.kind == .mail, let info = item.mail else {
            return .failure(.init(code: "kind", message: String(localized: "Шаблон ответа готовится только на письмо.")))
        }
        if let problem = ai.problem {
            return .failure(.init(code: "disabled", message: problem))
        }
        let letter: MailBody
        if let body { letter = body }
        else if let fetched = try? await mail.peekBody(of: item.id) { letter = fetched }
        else {
            return .failure(.init(code: "body", message: String(localized: "Письмо не открылось — шаблон не подготовить.")))
        }
        let text = MailModel.excerpt(ReplyHistory.stripQuoted(MailModel.plainText(letter)), limit: MailModel.maxReplyText)
        guard !text.isEmpty else {
            return .failure(.init(code: "empty", message: String(localized: "В письме нет текста, на который можно ответить.")))
        }

        // Сама по себе тема «Re: Договор» не доказывает, что в шаблон
        // можно подставить сведения из чужой переписки или другого ящика.
        var known = allMail + folderItems + liveMatches
        if let request = sentRequest, request == lastSentRequest, !sentHistoryIncomplete {
            known += conversationSent
        } else if let folders = try? await mail.folders() {
            let combined = mail is CombinedMailProvider
            for folder in folders where folder.role == .sent && (!combined || folder.id.hasPrefix(info.accountID + ":")) {
                known += (try? await mail.messages(inFolder: folder.id, limit: 300)) ?? []
            }
        }
        let older = ConversationChain.letters(around: item, among: known)
            .filter { $0.time < item.time }.sorted { $0.time < $1.time }
        var texts: [String: String] = [:]
        for earlier in older.suffix(MailModel.maxHistoryLetters) {
            guard !Task.isCancelled, let earlierInfo = earlier.mail else { continue }
            if isMine(earlierInfo.from) || isRead(earlier), let body = try? await mail.peekBody(of: earlier.id) {
                texts[earlier.id] = MailModel.plainText(body)
            } else if !earlierInfo.snippet.isEmpty {
                texts[earlier.id] = earlierInfo.snippet
            }
        }
        let history = ReplyHistory.letters(older: older, texts: texts, isMine: isMine)
        guard ai.generation == generation, !Task.isCancelled else {
            return .failure(.init(code: "cancelled", message: String(localized: "Остановлено.")))
        }

        let prompt = ModelPrompts.reply(subject: item.title, from: info.from.formatted, text: text, history: history,
                                        date: { ISO8601DateFormatter().string(from: $0) }, language: AppLanguage.code)
        switch await ai.chat([.init(.user, prompt)], model: model, purpose: "шаблон ответа, писем в истории \(history.count)",
                             temperature: LocalAI.preciseTemperature) {
        case .success(let answer):
            guard let template = ModelPrompts.checkedReply(answer, latest: text, language: AppLanguage.code) else {
                return .failure(.init(code: "decision", message: String(localized: "Нужно ваше решение. Наберите его в двух словах и выберите «Написать по тезисам».")))
            }
            let source = ([item.title, info.from.formatted, text] + history.map(\.text)).joined(separator: "\n")
            guard ModelPrompts.keepsFacts(template, from: source, exact: false) else {
                return .failure(.init(code: "facts", message: String(localized: "В ответе модели есть числа или ссылки, которых нет в переписке. Черновик не изменён.")))
            }
            return .success(template)
        case .failure(let failure):
            return .failure(.init(code: failure.code, message: failure.message))
        }
    }

    /// Разметить неразобранные письма местной моделью.
    ///
    /// Берутся письма без метки от человека или модели и без метки по
    /// правилу: рассылку по `List-Unsubscribe` модель не угадает лучше
    /// заголовка. Пачки короткие, чтобы не задерживать другие запросы.
    func labelUnresolved(manual: Bool) {
        if case .running = labeling { return }
        if let problem = ai.problem {
            if manual { labeling = .failed(problem) }
            return
        }
        let pending = unresolved.filter { item in
            guard item.kind == .mail, let mail = item.mail else { return false }
            return labels[item.id] == nil && MailLabelRules.guess(mail) == nil
        }
        guard !pending.isEmpty else {
            if manual { labeling = .finished(count: 0) }
            return
        }
        labeling = .running(done: 0, total: pending.count)
        let generation = ai.generation
        DebugLog.write("ИИ: разметка — писем \(pending.count)")
        Task {
            var done = 0
            var labelled = 0
            for start in stride(from: 0, to: pending.count, by: MailModel.batchSize) {
                guard generation == ai.generation else { labeling = .idle; return }
                let batch = Array(pending[start ..< min(start + MailModel.batchSize, pending.count)])
                let (letters, ids) = MailModel.letters(batch)
                let prompt = ModelPrompts.labels(letters, language: AppLanguage.code)
                switch await ai.complete(prompt, purpose: "метки, писем \(letters.count)", precise: true,
                                         format: ModelPrompts.labelFormat(letters)) {
                case .success(let answer):
                    // Источник `.trunook` — имя метки «от модели» в базе; переименовать
                    // значило бы потерять уже поставленные.
                    for (key, label) in ModelPrompts.labels(in: answer, keys: Set(ids.keys)) {
                        guard let itemID = ids[key], MailLabelRules.trunookMayWrite(over: labels[itemID]) else { continue }
                        setLabel(label, for: itemID, source: .trunook)
                        labelled += 1
                    }
                case .failure(let failure):
                    DebugLog.write("ИИ: разметка прервана — \(failure.code)")
                    labeling = .failed(failure.message)
                    return
                }
                done += batch.count
                labeling = .running(done: done, total: pending.count)
            }
            DebugLog.write("ИИ: разметка готова — метки у \(labelled)")
            labeling = .finished(count: labelled)
        }
    }

    /// Сама — не чаще раза в десять минут и только если это разрешено.
    private func autoLabel() {
        guard ai.enabled, ai.autoLabel || options.labelMail, !options.demo || options.labelMail else { return }
        if let lastAutoLabel, now.timeIntervalSince(lastAutoLabel) < 600 { return }
        // Сама разметка движок не будит: модель на гигабайты в памяти ради
        // меток в фоне — не то, чего ждут от почты.
        guard ai.isRunning, ai.activeModel != nil else { return }
        lastAutoLabel = now
        labelUnresolved(manual: false)
    }

    /// Поиск по тексту писем на сервере — в открытой папке.
    func searchOnServer() {
        let text = effectiveSearch
        guard !text.isEmpty else { return }
        let folder = listFolderID
        isLoadingList = true
        Task {
            defer { isLoadingList = false }
            do {
                let found = try await mail.search(text, inFolder: folder, fullText: true)
                guard effectiveSearch == text, listFolderID == folder else { return }
                searchResults = found
                recompute()
            } catch {
                errorMessage = String(localized: "Поиск не удался: \(MailAccounts.describe(error))")
            }
        }
    }

    func item(_ id: String?) -> TimelineItem? {
        guard let id else { return nil }
        if showsMailConversations, let moved = chatMoves.item(id) { return moved }
        // Ответ из «Отправленных» доступен для чтения, но не попадает на таймлайн.
        return byID[id] ?? conversationSent.first { $0.id == id }
    }

    var selectedItem: TimelineItem? { item(selectedID) }

    /// Есть ли что показать в правой панели — тогда чат с ассистентом
    /// делит колонку с ней, а не занимает её целиком.
    var inspectorHasContent: Bool { draft != nil || multiSelection.count > 1 || selectedItem != nil }

    func status(of item: TimelineItem) -> ItemStatus {
        StatusRules.status(of: item, local: states[item.id], now: now)
    }

    func effectiveTime(of item: TimelineItem) -> Date {
        StatusRules.effectiveTime(of: item, local: states[item.id])
    }

    func availability(of action: ItemAction, for item: TimelineItem) -> Availability {
        if action == .archive, item.kind == .mail {
            if chatMoves.destination(item.id) != nil { return .disabled(String(localized: "Письмо уже перемещено")) }
            if chatFolder(for: item)?.role == .archive {
                return .disabled(String(localized: "Письмо уже в архиве"))
            }
        }
        return StatusRules.availability(of: action, for: item, local: states[item.id], now: now)
    }

    private func loadBody() {
        selectionBodyTask?.cancel()
        selectionBodyTask = nil
        if body != nil { body = nil }
        if eventBody != nil { eventBody = nil }
        if invitation != nil { invitation = nil }
        if !invitationDayEvents.isEmpty { invitationDayEvents = [] }
        if let item = selectedItem, item.kind == .event {
            let id = item.id
            Task {
                let loaded: MailBody?
                do {
                    loaded = try await calendarSource.richDescription(of: item)
                } catch {
                    // Текст из календаря остаётся — без оформления, но описание есть.
                    DebugLog.write("описание встречи не загрузилось: \(MailAccounts.describe(error))")
                    loaded = nil
                }
                guard selectedID == id else { return }
                eventBody = loaded
            }
            return
        }
        guard let item = selectedItem, item.kind == .mail else { return }
        let id = item.id
        selectionBodyTask = Task {
            let loaded = await fetchedBody(id)
            guard !Task.isCancelled else { return }
            selectionBodyTask = nil
            guard selectedID == id else { return }
            body = loaded
            // Ожидающие тело письма не должны ждать ещё и ответа календаря.
            if loaded?.calendar != nil {
                Task {
                    guard selectedID == id else { return }
                    await loadInvitation(from: loaded, itemID: id)
                }
            }
        }
        if mailReadMode == .selection { requestRead(item, read: true) }
    }

    // MARK: - Отмены встреч

    /// Письма об отмене встреч среди неразобранных: номер письма → отмена.
    /// Встреча, к которой относится такое письмо, в календаре зачёркнута,
    /// пока её не удалят кнопкой (или письмо не разберут иначе).
    @Published private(set) var cancellations: [String: Invitation] = [:]
    /// Что удаляется сейчас — письмо или встреча.
    @Published private(set) var removingCancelled: String?
    /// Приглашения, уже проверенные на отмену: тело каждого — один раз.
    private var checkedInvitations: Set<String> = []
    @Published private(set) var checkingCancellations = false

    /// Найти отмены среди неразобранных приглашений. Тело письма берётся из
    /// кэша, а нет его — с сервера; по одному письму, без спешки.
    private func refreshCancellations() {
        let open = Set(unresolved.map(\.id))
        let gone = cancellations.keys.filter { !open.contains($0) }
        if !gone.isEmpty {
            for id in gone { cancellations[id] = nil; checkedInvitations.remove(id) }
            // Снятие локальной отмены требует исходных данных календаря.
            calendarRevision += 1
            Task { await reload() }
        }
        let pending = unresolved.filter { $0.kind == .mail && isInvitation($0) && !checkedInvitations.contains($0.id) }
        guard !checkingCancellations, !pending.isEmpty else { return }
        checkingCancellations = true
        Task {
            var found = false
            for letter in pending.prefix(20) {
                checkedInvitations.insert(letter.id)
                guard let invitation = await invitation(in: letter.id) else { continue }
                if invitation.method == .request || invitation.method == .cancel { todayInvitations[letter.id] = invitation }
                guard invitation.method == .cancel else { continue }
                cancellations[letter.id] = invitation
                found = true
            }
            checkingCancellations = false
            if found {
                DebugLog.write("отмены встреч: писем об отмене \(cancellations.count)")
                refreshCalendarDecorations()
            }
            refreshCancellations()
        }
    }

    /// Встречи — со своим цветом (`EventColors`) и зачёркнутые, если к ним
    /// есть письмо об отмене. `fresh` — только что из календаря: их цвет —
    /// цвет календаря, его запоминаем, чтобы вернуть, когда свой цвет снимут.
    private func decorate(_ items: [TimelineItem], fresh: Bool = true) -> [TimelineItem] {
        guard !cancellations.isEmpty || !eventColorOverrides.isEmpty || !fresh else { return items }
        return items.map { item in
            guard item.kind == .event, case .event(var info) = item.detail else { return item }
            var marked = item
            // Без записи — цвет на встрече ещё календарный: свой ставится
            // только здесь, и тогда же запоминается прежний.
            if fresh || calendarColors[item.id] == nil { calendarColors[item.id] = item.color }
            let base = calendarColors[item.id] ?? item.color
            marked.color = EventColors.color(of: item, in: eventColorOverrides) ?? base
            if !info.isCancelled, cancellations.values.contains(where: { MeetingCancellation.matches(item, $0) }) {
                info.isCancelled = true
                marked.detail = .event(info)
            }
            return marked
        }
    }

    private func refreshCalendarDecorations() {
        weekItems = decorate(weekItems, fresh: false)
        events = decorate(events, fresh: false)
        monthItems = decorate(monthItems, fresh: false)
        dayCalendarPanelItems = decorate(dayCalendarPanelItems, fresh: false)
        todayAgenda = decorate(todayAgenda, fresh: false)
        recompute()
        calendarRevision += 1
        meetingAlerts.refresh(force: true)
    }

    // MARK: - Свой цвет встречи

    /// Свои цвета встреч и серий: ключ `EventColors` → цвет.
    @Published private(set) var eventColorOverrides: [String: RGB] = [:]
    /// Цвет календаря у встреч, которым поставили свой, — вернуть его без
    /// новой загрузки календаря.
    private var calendarColors: [String: RGB?] = [:]

    /// Чей цвет на встрече: свой вхождения, своей серии или календаря (`nil`).
    func eventColorScope(of item: TimelineItem) -> EventColors.Scope? {
        EventColors.scope(of: item, in: eventColorOverrides)
    }

    /// Поставить встрече (или всей серии) свой цвет; `nil` — цвет календаря.
    func setEventColor(_ color: RGB?, for item: TimelineItem, scope: EventColors.Scope) {
        let changes = EventColors.changes(setting: color, for: item, scope: scope)
        let previous = changes.map { (key: $0.key, color: eventColorOverrides[$0.key]) }
        guard restoreEventColors(changes.map { (key: $0.key, color: $0.color) }) else { return }
        registerUndo(String(localized: "Цвет встречи")) { model in
            let current = previous.map { (key: $0.key, color: model.eventColorOverrides[$0.key]) }
            if model.restoreEventColors(previous) {
                model.registerUndo(String(localized: "Цвет встречи")) { _ = $0.restoreEventColors(current) }
            }
        }
        DebugLog.write("цвет встречи: \(color == nil ? "как у календаря" : "свой")\(scope == .series ? ", серия" : "")")
    }

    /// Записать цвета встреч (`nil` — как у календаря). `false` — не сохранилось.
    private func restoreEventColors(_ colors: [(key: String, color: RGB?)]) -> Bool {
        do {
            for change in colors {
                try store.setEventColor(change.color?.hex, for: change.key)
                eventColorOverrides[change.key] = change.color
            }
        } catch {
            errorMessage = String(localized: "Цвет встречи не сохранился: \(error.localizedDescription)")
            return false
        }
        refreshCalendarDecorations()
        return true
    }

    /// Встреча в календаре, которую отменяет письмо; `nil` — её там уже нет.
    func cancelledEvent(for cancellation: Invitation) async -> TimelineItem? {
        await events(onDayOf: cancellation.recurrenceID ?? cancellation.start)
            .first { MeetingCancellation.matches($0, cancellation) }
    }

    /// «Удалить из календаря» в письме об отмене: встреча — из календаря
    /// (без рассылки: встреча чужая и уже отменена), письмо — в архив.
    /// Встречи в календаре уже нет — письмо просто уходит в архив.
    func removeCancelledMeeting(letterID: String, cancellation given: Invitation? = nil) {
        guard let cancellation = given ?? cancellations[letterID], removingCancelled == nil else { return }
        removingCancelled = letterID
        Task {
            defer { removingCancelled = nil }
            if let event = await cancelledEvent(for: cancellation) {
                do {
                    try await calendarSource.delete(event, scope: MeetingCancellation.scope(for: cancellation, event: event))
                    DebugLog.write("отмена встречи: встреча удалена из календаря")
                } catch {
                    errorMessage = String(localized: "Встреча не удалилась: \(MailAccounts.describe(error))")
                    return
                }
            }
            cancellations[letterID] = nil
            perform(.archive, on: letterID)
            if selectedID == letterID { selectedID = nil }
            await reload()
            await loadBusyDays()
        }
    }

    /// То же из карточки самой отменённой встречи: письма об отмене, если
    /// они есть, уходят в архив.
    func removeCancelledEvent(_ item: TimelineItem) {
        guard removingCancelled == nil else { return }
        let letters = cancellations.filter { MeetingCancellation.matches(item, $0.value) }
        let scope = letters.first.map { MeetingCancellation.scope(for: $0.value, event: item) } ?? .thisEvent
        removingCancelled = item.id
        Task {
            defer { removingCancelled = nil }
            do {
                try await calendarSource.delete(item, scope: scope)
            } catch {
                errorMessage = String(localized: "Встреча не удалилась: \(MailAccounts.describe(error))")
                return
            }
            for id in letters.keys {
                cancellations[id] = nil
                perform(.archive, on: id)
            }
            if selectedID == item.id { selectedID = nil }
            await reload()
            await loadBusyDays()
        }
    }

    // MARK: - Приглашения

    /// Приглашение из выбранного письма и встречи того дня — для карточки
    /// с «кусочком календаря».
    @Published private(set) var invitation: Invitation?
    @Published private(set) var invitationDayEvents: [TimelineItem] = []
    /// Письма, в которых нашлось приглашение, хотя заголовки о нём молчали
    /// (так пишет Google) — значок в списке после открытия.
    @Published private(set) var knownInvitations: Set<String> = []
    /// Как уже ответили — пока приложение открыто.
    @Published private(set) var invitationResponses: [String: InvitationResponse] = [:]
    @Published private(set) var respondingTo: String?

    func isInvitation(_ item: TimelineItem) -> Bool {
        item.mail?.isInvitation == true || knownInvitations.contains(item.id)
    }

    private func loadInvitation(from body: MailBody?, itemID: String) async {
        guard let ics = body?.calendar,
              let found = ICalendar.invitation(from: ics, timeZone: MailTimeZones.zone(named:)) else { return }
        invitation = found
        knownInvitations.insert(itemID)
        if found.method == .request || found.method == .cancel { todayInvitations[itemID] = found }
        let dayStart = calendar.startOfDay(for: found.start)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let events = await calendarSource.items(from: dayStart, to: dayEnd).filter { $0.kind == .event }
        if selectedID == itemID { invitationDayEvents = events }
    }

    /// Ответить на приглашение выбранного письма.
    /// `given` — приглашение не выбранного письма (ответ с плашки Trunook).
    func respond(_ response: InvitationResponse, comment: String, to itemID: String, invitation given: Invitation? = nil) {
        guard let invitation = given ?? invitation, let item = item(itemID) else { return }
        let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        respondingTo = itemID
        Task {
            defer { respondingTo = nil }
            do {
                try await mail.respond(to: itemID, invitation: invitation, response: response,
                                       comment: text.isEmpty ? nil : text)
                invitationResponses[itemID] = response
                // Ответили — письмо разобрано.
                mark(itemID) { $0.answeredAt = self.now }
                DebugLog.write("приглашение: ответ «\(response.title)» отправлен")
                await addAcceptedMeeting(invitation, response: response, for: item)
            } catch {
                errorMessage = String(localized: "Ответ не отправился: \(MailAccounts.describe(error))")
            }
        }
    }

    /// Ответ на чужую встречу прямо из её карточки — не ища письма-приглашения.
    /// Exchange отвечает своей командой по встрече; календарь macOS так не
    /// умеет — тогда организатору уходит письмо iTIP (REPLY или COUNTER) из
    /// ящика, чей адрес стоит у меня в участниках. `proposed` — новое время.
    func respondToEvent(_ item: TimelineItem, _ response: InvitationResponse, comment: String = "", proposed: DateInterval? = nil) {
        guard respondingTo == nil else { return }
        let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = text.isEmpty ? nil : text
        respondingTo = item.id
        Task {
            defer { respondingTo = nil }
            do {
                do {
                    try await calendarSource.respond(item, response: response, comment: note, proposed: proposed)
                } catch InvitationError.unsupported {
                    try await respondByMail(item, response, comment: note, proposed: proposed)
                    // Отказ: встреча уходит из календаря, как у Exchange.
                    if response == .decline, proposed == nil { try? await calendarSource.decline(item) }
                }
                eventResponses[item.id] = proposed == nil ? response : .tentative
                DebugLog.write(proposed == nil ? "встреча: ответ «\(response.title)» отправлен" : "встреча: предложено новое время")
                if response == .decline, proposed == nil, selectedID == item.id { selectedID = nil }
                await reload()
            } catch {
                errorMessage = String(localized: "Ответ не отправился: \(MailAccounts.describe(error))")
            }
        }
    }

    /// Переслать встречу можно, если адресатам будет на что ответить:
    /// Exchange пересылает её сам, календарю macOS нужны UID и организатор
    /// для письма iTIP. Отменённую пересылать незачем.
    func canForwardEvent(_ item: TimelineItem) -> Bool {
        guard let info = item.event, !info.isCancelled else { return false }
        return EventResponseBlock.viaExchange(info) || Invitation.event(item) != nil
    }

    /// Переслать встречу — например, чужую, коллеге. Exchange — своей
    /// командой (организатор узнает о пересылке, как из Outlook); календарь
    /// macOS — письмом-приглашением iTIP из ящика, чей адрес у меня
    /// в участниках: адресаты ответят организатору.
    func forwardEvent(_ item: TimelineItem, to people: [Person], comment: String, done: @escaping (Bool) -> Void = { _ in }) {
        let recipients = people.filter { $0.address?.contains("@") == true }
        guard forwardingEvent == nil, !recipients.isEmpty else { return }
        let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = text.isEmpty ? nil : text
        forwardingEvent = item.id
        Task {
            defer { forwardingEvent = nil }
            do {
                do {
                    try await calendarSource.forward(item, to: recipients, comment: note)
                } catch InvitationError.unsupported {
                    guard let invitation = Invitation.event(item) else { throw InvitationError.noOrganizer }
                    let myAddress = item.event?.attendees.first(where: \.isMe)?.person.normalizedAddress
                    guard let account = accounts.first(where: { $0.email.lowercased() == myAddress }) ?? accounts.first
                    else { throw InvitationError.unsupported }
                    var letter = ICalendar.forwardMail(of: invitation, to: recipients, comment: note)
                    letter.accountID = account.id
                    try await mail.send(letter, replyingTo: nil)
                }
                DebugLog.write("встреча: переслана, адресатов \(recipients.count)")
                done(true)
            } catch {
                errorMessage = String(localized: "Встреча не переслалась: \(MailAccounts.describe(error))")
                done(false)
            }
        }
    }

    /// Ответ, данный в этом запуске, — пока календарь macOS его не покажет
    /// (письмом он меняет только календарь организатора).
    @Published private(set) var eventResponses: [String: InvitationResponse] = [:]

    private func respondByMail(_ item: TimelineItem, _ response: InvitationResponse, comment: String?, proposed: DateInterval?) async throws {
        guard let invitation = Invitation.event(item) else { throw InvitationError.noOrganizer }
        let myAddress = item.event?.attendees.first(where: \.isMe)?.person.normalizedAddress
        let account = accounts.first { $0.email.lowercased() == myAddress } ?? accounts.first
        guard let account else { throw InvitationError.unsupported }
        var letter = if let proposed {
            try ICalendar.counterMail(to: invitation, start: proposed.start, end: proposed.end, me: account.me, comment: comment)
        } else {
            try ICalendar.replyMail(to: invitation, response: response, me: account.me, comment: comment)
        }
        letter.accountID = account.id
        try await mail.send(letter, replyingTo: nil)
    }

    /// Ящик не Exchange — сервер сам встречу в календарь не положит. Принятую
    /// (или «под вопросом») добавляем в календарь по умолчанию, если такой
    /// встречи там ещё нет. Участников не передаём — иначе календарь
    /// разослал бы им приглашения от нашего имени.
    private func addAcceptedMeeting(_ invitation: Invitation, response: InvitationResponse, for item: TimelineItem) async {
        guard response != .decline, !options.demo,
              let accountID = item.mail?.accountID,
              accounts.first(where: { $0.id == accountID })?.kind != .exchange,
              let calendarID = newEventCalendarID else { return }
        let dayEvents = await events(onDayOf: invitation.start)
        let exists = dayEvents.contains { $0.title == invitation.summary && abs($0.time.timeIntervalSince(invitation.start)) < 60 }
        guard !exists else { return }
        let draft = EventDraft(title: invitation.summary, start: invitation.start, end: invitation.end,
                               isAllDay: invitation.isAllDay, location: invitation.location ?? "",
                               notes: invitation.notes ?? "", calendarID: calendarID)
        do {
            try await calendarSource.create(draft)
            await reload()
        } catch {
            errorMessage = String(localized: "Ответ отправлен, но в календарь встреча не добавилась: \(error.localizedDescription)")
        }
    }

    /// Встречи дня, на который приходится `date`, — все календари.
    func events(onDayOf date: Date) async -> [TimelineItem] {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return await calendarSource.items(from: start, to: end).filter { $0.kind == .event }
    }

    /// Встречи и напоминания дня — для панели «Календарь дня»:
    /// на весь день сверху, дальше по времени.
    func dayCalendarItems(on date: Date) async -> [TimelineItem] {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return decorate(await calendarSource.items(from: start, to: end)
            .filter { $0.kind == .event || $0.kind == .reminder })
            .sorted { ($0.isAllDayBand ? 0 : 1, $0.time) < ($1.isAllDayBand ? 0 : 1, $1.time) }
    }

    /// Встречи дня для окошка в строке меню: из показанных календарей,
    /// отменённые письмом — зачёркнутыми, по времени начала.
    func menuBarEvents(on date: Date) async -> [TimelineItem] {
        decorate(await events(onDayOf: date))
            .sorted { ($0.isAllDay ? 0 : 1, $0.time) < ($1.isAllDay ? 0 : 1, $1.time) }
    }

    /// Ссылка текущей или ближайшей сегодня онлайн-встречи (`NearestMeeting`).
    func nearestMeetingLink() async -> MeetingLink? {
        NearestMeeting.pick(await menuBarEvents(on: now), now: now, needsLink: true)?.event?.link
    }

    /// Дни месяца, в которые есть встречи, — точки в календаре строки меню.
    func eventDays(inMonthOf date: Date) async -> Set<Date> {
        guard let interval = calendar.dateInterval(of: .month, for: date) else { return [] }
        let items = await calendarSource.items(from: interval.start, to: interval.end)
        return Set(items.filter { $0.kind == .event }.map { calendar.startOfDay(for: $0.time) })
    }

    /// Сейчас — с учётом `--now`: точный таймер автоподключения срабатывает
    /// между тиками часов, когда `now` ещё старое.
    var currentTime: Date { Date().addingTimeInterval(clockOffset) }

    func meetingAlertCandidates(now: Date) async -> [TimelineItem] {
        let meetings = await calendarSource.events(from: now.addingTimeInterval(-MeetingAlertSchedule.grace),
                                                   to: now.addingTimeInterval(30 * 60))
        return decorate(meetings).filter(MeetingAlertSchedule.isEligible)
    }

    /// Встречи вокруг этой минуты — для автоподключения: начавшиеся не позже
    /// `AutoJoinRules.grace` назад и начинающиеся в ближайшую минуту.
    /// Отменённые письмом — помечены, их правило пропустит.
    func autoJoinCandidates(now: Date) async -> [TimelineItem] {
        decorate(await calendarSource.items(from: now.addingTimeInterval(-AutoJoinRules.grace),
                                                 to: now.addingTimeInterval(90)))
            .filter { $0.kind == .event }
    }

    /// Откроется ли ссылка встречи в её начале.
    func autoJoins(_ item: TimelineItem) -> Bool {
        AutoJoinRules.isEnabled(item, overrides: autoJoinOverrides, global: autoJoinMeetings)
    }

    /// Своя отметка встречи. Совпала с общей настройкой — отметка не нужна:
    /// встреча и дальше будет как все.
    func setAutoJoin(_ enabled: Bool, for item: TimelineItem) {
        let stored: Bool? = enabled == autoJoinMeetings ? nil : enabled
        do {
            for key in AutoJoinRules.keys(of: item) {
                try store.setAutoJoin(stored, for: key)
                autoJoinOverrides[key] = stored
            }
        } catch {
            errorMessage = String(localized: "Настройка встречи не сохранилась: \(error.localizedDescription)")
        }
        Task { await autoJoin.tick() }
    }

    private static let ownLinksKey = "own_meeting_links"

    /// Добавить свою ссылку; `false` — в тексте нет ссылки на созвон.
    @discardableResult
    func addOwnMeetingLink(_ text: String) -> Bool {
        guard let link = MeetingLinkHistory.parse(text) else { return false }
        guard !ownMeetingLinks.contains(where: { $0.url == link.url }) else { return true }
        saveOwnMeetingLinks(ownMeetingLinks + [link])
        return true
    }

    func removeOwnMeetingLink(_ link: MeetingLink) {
        saveOwnMeetingLinks(ownMeetingLinks.filter { $0.url != link.url })
    }

    private func saveOwnMeetingLinks(_ links: [MeetingLink]) {
        do {
            try store.setMeta(Self.ownLinksKey, links.map(\.url.absoluteString).joined(separator: "\n"))
            ownMeetingLinks = links
        } catch {
            errorMessage = String(localized: "Ссылка не сохранилась: \(error.localizedDescription)")
        }
    }

    /// Ссылки из своих прошедших встреч за три месяца — для окна новой
    /// встречи. Будущие повторения не берём: у них та же ссылка, а дата
    /// «через месяц» в списке прошлых встреч путает.
    /// Своя: без организатора или организатор — я.
    func recentMeetingLinks() async -> [MeetingLinkHistory.Entry] {
        let events = await calendarSource.items(from: now.addingTimeInterval(-90 * 86_400), to: now)
        return MeetingLinkHistory.recent(events) { [weak self] item in
            guard let self, let info = item.event else { return false }
            guard let organizer = info.organizer else { return true }
            return self.isMine(organizer) || info.attendees.contains { $0.isMe && $0.person.normalizedAddress == organizer.normalizedAddress }
        }
    }

    /// Новая встреча: календарь не возвращает её номер, поэтому ищем
    /// только что созданную по началу и теме.
    private func setAutoJoin(_ enabled: Bool, forCreated draft: EventDraft) async {
        let created = await calendarSource.items(from: draft.start.addingTimeInterval(-1), to: draft.start.addingTimeInterval(60))
            .first { $0.kind == .event && $0.title == draft.title && abs($0.time.timeIntervalSince(draft.start)) < 1 }
        if let created {
            setAutoJoin(enabled, for: created)
        } else {
            DebugLog.write("автоподключение: новая встреча не нашлась — отметка не сохранена")
        }
    }

    /// Встречи, начинающиеся с этой минуты до `until`.
    /// Отменённые — нет: о них не напоминают.
    func upcomingEvents(until: Date) async -> [TimelineItem] {
        await calendarSource.items(from: now.addingTimeInterval(-60), to: until)
            .filter { $0.kind == .event && $0.event?.isCancelled != true }
    }

    /// Приглашение из письма, не открывая его: тело загружается отдельно.
    /// Проверка сама по себе письмо не открывает — поэтому без отметки
    /// «прочитано» на сервере.
    func invitation(in itemID: String) async -> Invitation? {
        guard let ics = (try? await mail.peekBody(of: itemID))?.calendar else { return nil }
        let found = ICalendar.invitation(from: ics, timeZone: MailTimeZones.zone(named:))
        if found != nil { knownInvitations.insert(itemID) }
        return found
    }

    // MARK: - Действия

    func perform(_ action: ItemAction, on id: String) {
        guard let item = item(id) else { return }
        if case .disabled(let reason) = availability(of: action, for: item) {
            errorMessage = reason
            return
        }
        switch (action, item.kind) {
        case (.archive, .mail):
            if showsMailConversations {
                guard let archive = chatArchive(for: item) else {
                    errorMessage = String(localized: "на сервере нет папки «Архив»")
                    return
                }
                moveChatMessage(item, to: archive)
                return
            }
            // Первое письмо диалога уходит в архив вместе со всей цепочкой.
            let chain = threadTail(ofHead: id)
            archiveMail(item, accompanying: chain)
            if !chain.isEmpty { DebugLog.write("в архив диалогом: \(chain.count + 1)") }
        case (.archive, .event):
            let before = snapshot([id])
            mark(id) { $0.doneAt = self.now }
            registerUndo(String(localized: "В архив"), notice: .archive) { $0.restore(before, select: id) }
        case (.archive, .reminder):
            // Отмена — снова «не выполнено» в «Напоминаниях» macOS.
            registerUndo(String(localized: "В архив"), notice: .archive) { model in
                model.item(id).map(model.toggleReminder)
            }
            Task {
                do {
                    try await calendarSource.setCompleted(item, true)
                    await reload()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        case (.reply, _):
            selectedID = id
            startReply(to: item, all: false)
        case (.replyAll, _):
            selectedID = id
            startReply(to: item, all: true)
        case (.decline, _):
            // Отказ уходит людям — сначала спросить.
            declineTarget = item
        case (.reschedule, _):
            selectedID = id
            rescheduleTarget = item
        }
    }

    /// `prefill` — готовый текст ответа (черновик помощника Trunook):
    /// ляжет в поле, но не уйдёт, пока его не отправят.
    func startReply(to item: TimelineItem, all: Bool, prefill: String? = nil) {
        // Ответ уже начат — продолжить его, а не завести второй черновик.
        if prefill == nil, let started = replyDraft(for: item) {
            continueReply(to: item, draft: started)
            return
        }
        let id = item.id
        Task {
            let quoted = item.kind == .mail ? try? await mail.peekBody(of: id) : nil
            guard selectedID == id else { return }
            var reply = windowReply(to: item, body: quoted, all: all)
            if let prefill { reply?.text = prefill }
            draft = reply
            draftReplyTo = item.kind == .mail ? id : nil
            draftSerial += 1
        }
    }

    func sendDraft() {
        guard let draft, !isSending else { return }
        guard !(draft.to + draft.cc + draft.bcc).isEmpty else {
            errorMessage = String(localized: "Не указан получатель")
            return
        }
        let replyTo = draftReplyTo
        let serial = draftSerial
        isSending = true
        Task {
            defer { isSending = false }
            do {
                try await mail.send(draft, replyingTo: replyTo)
                sentMailChanged()
                if let replyTo { mark(replyTo) { $0.answeredAt = self.now } }
                if draftSerial == serial { self.draft = nil; draftReplyTo = nil }
                if let id = draft.recoveryID { removeDraftRecovery(id) }
                if let handle = draft.draftHandle { await deleteDraft(handle) }
            } catch {
                errorMessage = String(localized: "Письмо не отправлено: \(MailAccounts.describe(error))")
            }
        }
    }

    func cancelDraft() {
        draft = nil
        draftReplyTo = nil
    }

    func reschedule(_ item: TimelineItem, to date: Date) {
        rescheduleTarget = nil
        if case .disabled(let reason) = availability(of: .reschedule, for: item) {
            errorMessage = reason
            return
        }
        switch item.kind {
        case .mail:
            let order = visibleListItems.map(\.id)
            let before = snapshot([item.id])
            mark(item.id) { $0.snoozedUntil = date }
            selectNeighbour(of: item.id, leaving: order)
            registerUndo(String(localized: "Отложить")) { $0.restore(before, select: item.id) }
        case .event, .reminder:
            let original = item.time
            let moved = TimelineItem.retimedID(item.id, to: date)
            registerUndo(String(localized: "Перенос")) { $0.moveBack(moved, to: original) }
            Task {
                do {
                    try await calendarSource.move(item, to: date)
                    // У встречи в идентификаторе время начала: после переноса
                    // это уже другой элемент, выбор с него снимается.
                    if item.kind == .event, selectedID == item.id { selectedID = nil }
                    await reload()
                    await loadBusyDays()
                } catch {
                    errorMessage = String(localized: "Не удалось перенести: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Перетаскивание по шкале: новое время — там, где элемент отпустили.
    func reschedule(id: String, to date: Date) {
        guard let item = item(id) else { return }
        reschedule(item, to: Self.dropTime(date))
    }

    /// Вернуть разобранное в работу: снять отметки приложения. Письмо из
    /// другой папки — во Входящие (`moveToInbox`).
    func reopen(_ id: String) {
        if item(id)?.kind == .mail { return moveToInbox(id) }
        let before = snapshot([id])
        mark(id) { $0 = LocalState() }
        registerUndo(String(localized: "Вернуть в работу")) { $0.restore(before, select: id) }
    }

    // MARK: - Папки отдельных реплик

    private nonisolated static func chatFolderID(_ item: TimelineItem, combined: Bool) -> String? {
        if let folder = MailItemID.folderID(of: item.id) { return folder }
        guard let info = item.mail, let folder = info.mailboxID else { return nil }
        return combined ? "\(info.accountID):\(folder)" : folder
    }

    func chatFolder(for item: TimelineItem) -> MailFolder? {
        if let target = chatMoves.destination(item.id) { return target }
        let id = Self.chatFolderID(item, combined: mail is CombinedMailProvider)
        return folders.first { $0.id == id }
    }

    func chatFolders(for item: TimelineItem) -> [MailFolder] {
        guard let account = item.mail?.accountID, MailItemID.account(of: item.id) == account else { return [] }
        let combined = mail is CombinedMailProvider
        let prefix = account + ":"
        return folders.filter { $0.role != .drafts && (!combined || $0.id.hasPrefix(prefix)) }
    }

    func chatArchive(for item: TimelineItem) -> MailFolder? {
        if let folder = chatFolders(for: item).first(where: { $0.role == .archive }) { return folder }
        // Exchange создаёт отсутствующий архив при первом переносе.
        guard let account = item.mail?.accountID, providers[account] is EWSMailProvider else { return nil }
        return MailFolder(id: "\(account):\(EWSMailProvider.defaultArchiveID)", name: String(localized: "Архив"), role: .archive)
    }

    private func chatMoveOrigin(_ item: TimelineItem) -> MailFolder? {
        guard !archiving.contains(item.id), !trashed.contains(item.id), !EmailFile.isFileItem(item.id),
              conversationDrafts[item.id]?.sending != true,
              let folder = chatFolder(for: item), folder.role != .drafts else { return nil }
        return folder
    }

    func canMoveChatMessage(_ item: TimelineItem) -> Bool {
        chatMoves.canMove(item) && chatMoveOrigin(item) != nil
    }

    func chatArchiveCandidates(_ chain: [TimelineItem]) -> [TimelineItem] {
        guard showsMailConversations, let first = chain.first, chatArchive(for: first) != nil else { return [] }
        return chatMoves.archiveCandidates(chain, origin: chatMoveOrigin)
    }

    func archiveChatChain(_ confirmed: [TimelineItem]) {
        // Поиск мог обновиться за время подтверждения. Не расширяем
        // выбор и не отправляем молча часть устаревшего списка.
        guard let first = confirmed.first, let archive = chatArchive(for: first),
              chatArchiveCandidates(confirmed).count == confirmed.count else {
            errorMessage = String(localized: "Список писем изменился. Откройте цепочку и проверьте её ещё раз.")
            return
        }
        moveChatMessages(confirmed, to: archive)
    }

    func moveChatMessage(_ item: TimelineItem, to destination: MailFolder) {
        guard showsMailConversations, canMoveChatMessage(item), chatFolder(for: item)?.id != destination.id,
              chatFolders(for: item).contains(destination) || chatArchive(for: item) == destination else { return }
        moveChatMessages([item], to: destination)
    }

    var quickActionLetters: [TimelineItem] {
        guard section == .mail, draft == nil, !isShowingDrafts else { return [] }
        let items = multiSelection.isEmpty ? [selectedItem].compactMap { $0 } : selectionItems
        guard items.allSatisfy({ $0.kind == .mail && !EmailFile.isFileItem($0.id) }),
              multiSelection.isEmpty || items.count == multiSelection.count else { return [] }
        return items
    }

    /// В общей папке нельзя переносить письма между разными серверами.
    /// При выборе нескольких писем показываем только общие для них цели.
    func moveDestinations(for letters: [TimelineItem]) -> [MailFolder] {
        guard let first = letters.first, letters.allSatisfy({
            $0.mail?.accountID == first.mail?.accountID && canMoveChatMessage($0)
        }) else { return [] }
        let origins = Set(letters.compactMap { chatFolder(for: $0)?.id })
        return chatFolders(for: first).filter { !origins.contains($0.id) }
    }

    func moveSelectedLetters(_ letters: [TimelineItem], to destination: MailFolder) {
        let current = quickActionLetters
        guard Set(letters.map(\.id)) == Set(current.map(\.id)),
              moveDestinations(for: current).contains(destination) else { return }
        let order = showsMailConversations ? [] : visibleListItems.map(\.id)
        clearMultiSelection()
        moveChatMessages(current, to: destination)
        if !showsMailConversations, let selectedID {
            selectNeighbour(of: selectedID, leaving: order, gone: Set(letters.map(\.id)))
            if self.selectedID == selectedID { self.selectedID = nil }
        }
    }

    private var chatMoveWorkers: [String: Task<Void, Never>] = [:]
    private var pendingChatChains: Set<String> = []
    var hasPendingChatChain: Bool { !pendingChatChains.isEmpty }

    private typealias ChatMove = (item: TimelineItem, origin: MailFolder)

    private func moveChatMessages(_ items: [TimelineItem], to destination: MailFolder) {
        let steps: [ChatMove] = items.compactMap { item in chatFolder(for: item).map { (item, $0) } }
        guard steps.count == items.count, !items.isEmpty else { return }
        let ids = items.map(\.id)
        let key = "chat-move:\(UUID().uuidString)"
        let source = mail
        let archive = destination.role == .archive
        if ids.count > 1 { pendingChatChains.insert(key) }
        chatMoves.begin(items, to: destination)
        registerUndo(archive ? String(localized: "В архив") : String(localized: "Перенос"),
                     notice: archive ? .archive : .move, count: ids.count) { [weak source] model in
            if model.cancelServer(key) {
                model.pendingChatChains.remove(key)
                if source === model.mail { model.chatMoves.cancel(ids) }
            } else if ids.count > 1 {
                model.errorMessage = String(localized: "Перенос уже начался. Вернуть письма можно через меню каждого сообщения.")
            } else {
                model.errorMessage = String(localized: "Перенос уже начался. Вернуть письмо можно через меню сообщения.")
            }
        }
        deferToServer(key) { [weak self] in
            guard let self else { return }
            // С этого момента отмена уже недоступна, но при выходе
            // из приложения нужно дождаться и оставшихся писем.
            let worker = Task { await self.performChatMoves(steps, to: destination, source: source) }
            chatMoveWorkers[key] = worker
            await worker.value
            chatMoveWorkers[key] = nil
            pendingChatChains.remove(key)
        }
    }

    private func performChatMoves(_ steps: [ChatMove], to destination: MailFolder, source: any MailProvider) async {
        var remaining = steps[...]
        var confirmed = 0
        var sentChanged = false
        var problem: String?
        while let (item, origin) = remaining.first {
            let id = item.id
            if source === mail { await readWorkers[id]?.value }
            guard source === mail, chatMoves.isPending(id), conversationDrafts[id]?.sending != true,
                  folders.contains(where: { $0.id == origin.id && $0.role == origin.role }) else {
                problem = String(localized: "Список писем изменился. Откройте цепочку и проверьте её ещё раз.")
                break
            }
            do {
                let moved = try await source.moveMessage(item, to: destination.id)
                confirmed += 1
                if origin.role == .sent || destination.role == .sent { sentChanged = true }
                if source === mail { finishChatMove(item, from: origin, to: destination, moved: moved) }
            } catch {
                problem = MailAccounts.describe(error)
                // Только отсутствие конкретного письма не затрагивает
                // следующий перенос. После обрыва связи повтор опасен.
                guard source === mail, case MailNetworkError.gone = error else { break }
                chatMoves.cancel(id)
            }
            remaining.removeFirst()
        }
        if source === mail {
            if !remaining.isEmpty { chatMoves.cancel(remaining.map { $0.item.id }) }
            if confirmed > 0 {
                // Номера обновляем сразу. Перечитывать всю историю чата
                // и «Отправленные» достаточно один раз на всю цепочку.
                if sentChanged { sentMailChanged() }
                chatHistoryRevision += 1
                scheduleLiveSearch()
                // Настоящие ящики сами вызывают mailChanged после записи кэша.
                if providers.isEmpty { await mailChanged() }
            }
        }
        if let problem {
            errorMessage = steps.count == 1
                ? String(localized: "Не удалось переместить письмо: \(problem)")
                : String(localized: "Сервер подтвердил перенос \(confirmed) из \(steps.count) писем. \(problem)")
        }
    }

    private func finishChatMove(_ item: TimelineItem, from origin: MailFolder, to destination: MailFolder,
                                moved: TimelineItem?) {
        let id = item.id
        chatMoves.finish(id, moved: moved)
        updateChainAfterMove(item, moved: moved)
        // Реальное письмо теперь в другой папке. Открытый чат сохраняет
        // цель ответа и переписку, список слева следует фильтру папки.
        if origin.id == listFolderID || listFolderID == "all:\(origin.role.rawValue)" {
            folderItems.removeAll { $0.id == id }
        }
        liveMatches.removeAll { $0.id == id }
        searchResults?.removeAll { $0.id == id }
        conversationSent.removeAll { $0.id == id }
        if let index = relatedResults.firstIndex(where: { $0.id == id }) {
            relatedResults[index] = moved ?? item
        }
        if let moved, moved.id != id {
            if let label = labels[id] { setLabel(label.label, for: moved.id, source: label.source) }
            if let priority = priorities[id] {
                do {
                    try store.setPriority(priority, for: moved.id)
                    priorities[moved.id] = priority
                } catch {
                    errorMessage = String(localized: "Приоритет не сохранился: \(error.localizedDescription)")
                }
            }
            if let draft = conversationDrafts.removeValue(forKey: id) {
                draft.relocate(to: moved.id)
                conversationDrafts[moved.id] = draft
            }
            if manualReadSuppression.remove(id) != nil { manualReadSuppression.insert(moved.id) }
            if selectedID == id {
                updatingChatSelection = true
                selectedID = moved.id
                updatingChatSelection = false
                if body == nil { loadBody() }
            }
        }
        if destination.role == .inbox, let moved {
            if item.time < mailCutoff { loadMail(since: item.time) }
            mark(moved.id) { $0 = LocalState(reopenedAt: self.now) }
        } else if origin.role == .inbox && destination.role != .trash && destination.role != .junk {
            mark(id) { $0.archivedAt = self.now }
        } else {
            recompute()
        }
    }

    // MARK: - Переместить во Входящие

    /// `Message-ID` писем, которые унесли во Входящие на сервере: там у них
    /// новый номер, и отметку «вернули» получает новая копия при загрузке.
    private var pendingReopen: Set<String> = []

    /// Есть ли смысл в «Вернуть в работу»: письмо — если оно не во Входящих
    /// (свои письма не в счёт: перенос унёс бы их из «Отправленных»);
    /// встреча и напоминание — если есть отметка приложения.
    func canReopen(_ item: TimelineItem) -> Bool {
        guard item.kind == .mail else { return states[item.id] != nil }
        guard let info = item.mail, !EmailFile.isFileItem(item.id), !isMine(info.from) else { return false }
        if showsMailConversations {
            return canMoveChatMessage(item) && chatFolder(for: item)?.role != .inbox
        }
        // Письмо таймлайна лежит в кэше Входящих — даже унесённое в архив:
        // по этой копии сервер его не найдёт. Переносят его из папки архива.
        if allMail.contains(where: { $0.id == item.id }) || dashboardInboxHistory.contains(where: { $0.id == item.id }) || todayPinnedHistory.contains(where: { $0.id == item.id }) ||
            (detachedDashboardInbox && detachedDashboardItem?.id == item.id) { return false }
        return !(listMode == .inbox && folderItems.contains { $0.id == item.id })
    }

    /// Письмо из архива или другой папки — во Входящие на сервере. Новая
    /// копия получает отметку «вернули»: она перекрывает и «отвечено»
    /// с сервера, и порог старых писем, — письмо снова ждёт разбора.
    func moveToInbox(_ id: String) {
        guard chatMoves.destination(id) == nil else { return }
        guard let item = item(id), let info = item.mail, !EmailFile.isFileItem(id), canReopen(item) else { return }
        if showsMailConversations, let inbox = chatFolders(for: item).first(where: { $0.role == .inbox }) {
            moveChatMessage(item, to: inbox)
            return
        }
        if item.time < mailCutoff { loadMail(since: item.time) }
        if let messageID = info.messageID { pendingReopen.insert(messageID) }
        folderItems.removeAll { $0.id == id }
        searchResults?.removeAll { $0.id == id }
        if selectedID == id { selectedID = nil }
        recompute()
        Task {
            do {
                try await mail.moveToInbox(id, messageID: info.messageID)
                await reload()
                let waiting = info.messageID.map { pendingReopen.contains($0) } == true
                DebugLog.write("письмо перенесено во Входящие" + (waiting ? ", во Входящих ещё не видно" : ""))
            } catch {
                if let messageID = info.messageID { pendingReopen.remove(messageID) }
                errorMessage = String(localized: "Письмо не удалось вернуть во Входящие: \(MailAccounts.describe(error))")
                await reloadList()
            }
        }
    }

    /// Письмо старше порога «Не разобрано» — почту грузить и с его дня,
    /// иначе вернувшееся письмо в списке не появится. Помнится между
    /// запусками, пока такие письма ждут разбора.
    private func loadMail(since date: Date) {
        let day = calendar.startOfDay(for: date)
        guard reopenedSince.map({ day < $0 }) ?? true else { return }
        reopenedSince = day
    }

    private var reopenedSince: Date? {
        get { store.meta("reopened_since").flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) }
        set { try? store.setMeta("reopened_since", newValue.map { String($0.timeIntervalSince1970) } ?? "") }
    }

    /// После загрузки почты: новым копиям перенесённых писем — отметку
    /// «вернули»; старое окно загрузки — забыть, когда старых вернутых
    /// писем в работе не осталось.
    private func applyReopened() {
        if !pendingReopen.isEmpty {
            for item in allMail {
                guard let messageID = item.mail?.messageID, pendingReopen.contains(messageID) else { continue }
                pendingReopen.remove(messageID)
                mark(item.id) { $0 = LocalState(reopenedAt: self.now) }
            }
        }
        guard reopenedSince != nil, pendingReopen.isEmpty else { return }
        let waiting = allMail.contains { item in
            item.time < mailCutoff && states[item.id]?.reopenedAt != nil
                && StatusRules.status(of: item, local: states[item.id], now: now) == .open
        }
        if !waiting { reopenedSince = nil }
    }

    /// Письмо разобрано без ответа и архива — просто отметка приложения.
    func markDone(_ id: String) {
        let before = snapshot([id])
        mark(id) { $0.doneAt = self.now }
        registerUndo(String(localized: "Разобрано")) { $0.restore(before, select: id) }
    }

    /// Кружок напоминания на таймлайне: выполнено ↔ не выполнено — прямо
    /// в «Напоминаниях» macOS.
    @Published private(set) var busyReminders: Set<String> = []

    func toggleReminder(_ item: TimelineItem) {
        guard item.kind == .reminder, busyReminders.insert(item.id).inserted else { return }
        let done = status(of: item).isDone
        if done, states[item.id]?.doneAt != nil { mark(item.id) { $0.doneAt = nil } }
        let id = item.id
        // Отмена — та же галочка обратно; во время отмены это запишется повтором.
        registerUndo(String(localized: "Напоминание")) { model in model.item(id).map(model.toggleReminder) }
        Task {
            defer { busyReminders.remove(id) }
            do {
                try await calendarSource.setCompleted(item, !done)
                await reload()
                if showsTodayQueue { await loadTodayAgenda() }
            } catch {
                errorMessage = String(localized: "Напоминание не отметилось: \(error.localizedDescription)")
            }
        }
    }

    private func mark(_ id: String, _ change: @escaping (inout LocalState) -> Void) {
        do {
            let before = unresolved.count
            let state = try store.update(id, now: now, change)
            states[id] = state.isEmpty ? nil : state
            recompute()
            trunook.userChangedUnresolved(from: before, to: unresolved.count)
        } catch {
            errorMessage = String(localized: "Отметка не сохранилась: \(error.localizedDescription)")
        }
    }

    // MARK: - Создание

    /// Все точки входа создания используют один контекст, включая меню и клавиши.
    func create(_ kind: CreateButton.Kind) {
        switch kind {
        case .mail:
            startNewMail()
        case .event, .reminder:
            // За пределами календаря создаём на сегодня, сохраняя открытый день и письмо.
            let date = section == .calendar || (section == .home && !showsDashboard) ? day : calendar.startOfDay(for: now)
            if kind == .event {
                startNewEvent(at: defaultEventStart(on: date))
            } else {
                let due = calendar.isDate(date, inSameDayAs: now)
                    ? Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 3600).rounded(.up) * 3600)
                    : date.addingTimeInterval(10 * 3600)
                startNewReminder(at: due)
            }
        case .phone, .note:
            guard draft == nil else {
                errorMessage = String(localized: "Сохраните или завершите письмо перед сменой раздела")
                return
            }
            if kind == .phone {
                PhoneListChoice.shared.keypadExpanded = true
                if section == .home {
                    phoneOpen = true
                    assistantOpen = false
                    dayCalendarOpen = false
                } else { show(.phone) }
                phone.dialFocusRequest += 1
            } else {
                show(.notes)
                notesSectionState.newNote(model: self)
            }
        }
    }

    private func defaultEventStart(on date: Date) -> Date {
        if !calendar.isDate(date, inSameDayAs: now) {
            let hour = section == .calendar && (calendarSpan == .month || calendarSpan == .year) ? workHours.lowerBound : 10
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date) ?? date
        }
        let step: TimeInterval = 30 * 60
        return Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / step).rounded(.up) * step)
    }

    /// Письмо, на которое отвечаем, — `nil` у нового письма.
    var draftItem: TimelineItem? { draftReplyTo.flatMap(item) ?? (draft != nil ? selectedItem : nil) }

    func startNewMail(to people: [Person] = [], subject: String = "", text: String = "") {
        let outgoing = OutgoingMail(to: people, subject: subject, text: text, accountID: newMailAccountID)
        if composeInWindow || draft != nil || (section != .home && section != .mail) || LetterWindow.key != nil || ComposeWindow.isKey {
            // Отдельное окно: правая панель остаётся тому, что в ней открыто,
            // а писать удобнее поверх любого раздела.
            ComposeWindow.show(outgoing, model: self)
        } else {
            assistantOpen = false
            phoneOpen = false
            dayCalendarOpen = false
            selectedID = nil
            draftReplyTo = nil
            draft = outgoing
            draftSerial += 1
        }
    }

    /// Ящик для нового письма: выбранный по умолчанию, если он ещё подключён.
    var newMailAccountID: String? {
        accounts.first { $0.id == defaultAccountID }?.id ?? accounts.first?.id
    }

    /// Календарь для новой встречи: по умолчанию, иначе Exchange, иначе первый.
    var newEventCalendarID: String? {
        eventCalendars.first { $0.id == defaultCalendarID }?.id
            ?? eventCalendars.first(where: { $0.supportsAttendees })?.id ?? eventCalendars.first?.id
    }

    var newReminderListID: String? {
        reminderLists.first { $0.id == defaultReminderListID }?.id ?? reminderLists.first?.id
    }

    /// Календари, куда можно добавить встречу: сначала Exchange (там
    /// приглашения), потом остальные.
    var eventCalendars: [CalendarSourceInfo] {
        calendarSources
            .filter { $0.kind == .events && $0.isWritable && !hiddenCalendars.contains($0.id) }
            .sorted { ($0.supportsAttendees ? 0 : 1, $0.group, $0.title) < ($1.supportsAttendees ? 0 : 1, $1.group, $1.title) }
    }

    var reminderLists: [CalendarSourceInfo] {
        calendarSources.filter { $0.kind == .reminders && $0.isWritable }
    }

    /// Новая встреча: с ближайших получаса выбранного дня (или с `start`), на полчаса.
    func startNewEvent(at start: Date? = nil, attendees: [Person] = []) {
        guard !keepCaptureEditor() else { return }
        defer { eventEditor?.reminderListID = newReminderListID }
        let begin = start ?? defaultEventStart(on: day)
        let draft = EventDraft(start: begin, end: begin.addingTimeInterval(Double(newEventMinutes) * 60),
                               calendarID: newEventCalendarID, attendees: attendees)
        eventEditor = EventEditorRequest(draft: draft, editing: nil)
    }

    /// Новая встреча с заполненными полями — из карточки ассистента.
    /// Сохраняет и рассылает приглашения человек сам, в окне встречи.
    func startNewEvent(title: String, start: Date, end: Date?, attendees: [Person], location: String) {
        guard !keepCaptureEditor() else { return }
        let draft = EventDraft(title: title, start: start,
                               end: end ?? start.addingTimeInterval(Double(newEventMinutes) * 60),
                               location: location, calendarID: newEventCalendarID, attendees: attendees)
        eventEditor = EventEditorRequest(draft: draft, editing: nil)
        eventEditor?.reminderListID = newReminderListID
    }

    /// MCP передаёт поля обычному редактору. Уже открытую форму не подменяем.
    func openMCPEvent(_ draft: EventDraft) -> Bool {
        guard eventEditorAvailable else { return false }
        let calendars = eventCalendars.filter { draft.attendees.isEmpty || $0.supportsAttendees }
        guard let target = calendars.first(where: { $0.id == newEventCalendarID }) ?? calendars.first else { return false }
        var proposed = draft
        proposed.calendarID = target.id
        eventEditor = EventEditorRequest(draft: proposed, editing: nil)
        eventEditor?.reminderListID = newReminderListID
        return true
    }

    private var eventEditorAvailable: Bool { eventEditor == nil && !isSavingEvent }

    /// Другой запрос из приложения не должен подменять уже переданное выделение.
    private func keepCaptureEditor() -> Bool {
        guard eventEditor?.capture != nil else { return false }
        EventEditorWindow.bringForward(model: self)
        return true
    }

    static func hasCaptureLink(_ draft: EventDraft) -> Bool {
        !CaptureLinkConsent.links(in: draft).isEmpty
    }

    /// Панель не владеет текущим письмом, редактором календаря и выбранным днём.
    /// Смену раздела можно запросить только при открытии созданной заметки.
    func commitCapture(_ action: CaptureAction) async throws {
        guard !isCommittingCapture else {
            throw CalendarError.notAllowed(String(localized: "Дождитесь окончания записи."))
        }
        isCommittingCapture = true
        defer { isCommittingCapture = false }
        switch action {
        case .reminder(let draft):
            try await createCapturedReminder(draft)
        case .event(let draft, let consent, let openEditor):
            let route = try CaptureMeeting.route(draft, calendars: eventCalendars, editorAvailable: eventEditorAvailable,
                                                 autoJoin: autoJoinMeetings, linkConsent: consent, openEditor: openEditor)
            switch route {
            case .save:
                try await createCapturedMeeting(draft)
            case .editor(let approval):
                eventEditor = EventEditorRequest(draft: draft, editing: nil, reminderListID: newReminderListID,
                                                 capture: approval)
            }
        case .mail(let proposed):
            guard (accounts.contains(where: { $0.id == proposed.accountID }) && !isMissingAccount(proposed))
                    || (options.demo && accounts.isEmpty && proposed.accountID == nil) else {
                throw CalendarError.notAllowed(String(localized: "Выберите доступный ящик отправителя."))
            }
            // Из выделения разрешены только видимые поля нового письма. Данные
            // ответа, вложения, HTML и идентификаторы старого черновика не переносим.
            var outgoing = newDraft(to: proposed.to, subject: proposed.subject, text: proposed.text)
            outgoing.accountID = proposed.accountID
            ComposeWindow.show(outgoing, model: self, fromCapture: true)
        case .note(let title, let text, let folder, let open):
            do {
                guard let noteFiles else { throw CocoaError(.fileWriteNoPermission) }
                let key = try noteFiles.createFreeNote(in: folder, title: title, body: text, template: noteFreeTemplate,
                                                      date: noteKey(.day, for: currentTime), dailyRoot: dailyNoteFiles?.root)
                if options.demo { demoCapturedNotes += 1 }
                finishCapturedNote(key, open: open)
            } catch {
                throw CalendarError.notAllowed(String(localized: "Заметка не сохранилась: \(error.localizedDescription)"))
            }
        }
    }

    private func createCapturedReminder(_ draft: ReminderDraft) async throws {
        guard !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CalendarError.notAllowed(String(localized: "Укажите название напоминания."))
        }
        guard reminderLists.contains(where: { $0.id == draft.listID }) else {
            throw CalendarError.unavailableDestination(.reminders)
        }
        try await calendarSource.createReminder(draft)
        Task { await reload() }
    }

    private func createCapturedMeeting(_ draft: EventDraft) async throws {
        try await calendarSource.create(draft)
        // Запись уже завершена. Закрытие панели не должно ждать загрузки
        // всей почты и занятости за месяц с удалённого сервера.
        Task {
            await reload()
            await loadBusyDays()
        }
    }

    /// Внешний редактор обслуживает только свой запрос. Согласие на ссылку
    /// сверяем повторно после правок в окне и изменений в настройках.
    func saveCaptureEditor(_ request: EventEditorRequest, draft: EventDraft, consent: CaptureLinkConsent?,
                           reminder: ReminderDraft? = nil) async throws {
        guard request.capture != nil, eventEditor?.id == request.id, !isSavingEvent else {
            throw CalendarError.notAllowed(String(localized: "Закончите работу в открытом редакторе встречи или напоминания."))
        }
        isSavingEvent = true
        defer { isSavingEvent = false }
        if let reminder {
            try await createCapturedReminder(reminder)
        } else {
            let current = CaptureLinkConsent(draft, autoJoin: autoJoinMeetings)
            _ = try CaptureMeeting.route(draft, calendars: eventCalendars, editorAvailable: true,
                                         autoJoin: autoJoinMeetings, linkConsent: current == consent ? current.autoJoin : nil)
            try await createCapturedMeeting(draft)
        }
        if eventEditor?.id == request.id { eventEditor = nil }
    }

    // MARK: - Ассистенту

    /// Дописать в конец заметки дня (`nil` — сегодня). Открытые редакторы
    /// этой заметки перечитают её сами (`noteEdited`).
    func appendToNote(_ addition: String, day: Date? = nil) -> Bool {
        let key = noteKey(.day, for: day ?? now)
        do {
            let text = try readNote(key)?.text ?? ""
            return saveNote(text + (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + addition, key: key, expected: text)
        } catch {
            errorMessage = String(localized: "Заметка не сохранилась: \(error.localizedDescription)")
            return false
        }
    }

    /// Текст заметки дня — ассистенту, чтобы видел, что уже записано.
    func noteText(for day: Date) -> String {
        noteContent(noteKey(.day, for: day))
    }

    /// Текст письма из кэша или с сервера — для приложенного к вопросу.
    func letterText(_ id: String) async -> String? {
        guard let body = try? await mail.peekBody(of: id) else { return nil }
        return MailModel.plainText(body)
    }

    /// Письма из кэша, где встречаются слова вопроса. Отправитель весит
    /// больше всего («что писал Орлов»), потом тема, потом остальное.
    func letters(matching words: [String], limit: Int = 10) -> [TimelineItem] {
        guard !words.isEmpty else { return [] }
        let scored: [(TimelineItem, Int)] = allMail.compactMap { item in
            guard let mail = item.mail else { return nil }
            let from = mail.from.formatted.lowercased()
            let subject = item.title.lowercased()
            let rest = ([mail.snippet] + mail.to.map(\.formatted) + mail.cc.map(\.formatted)).joined(separator: " ").lowercased()
            let score = words.reduce(0) { sum, word in
                sum + (from.contains(word) ? 3 : subject.contains(word) ? 2 : rest.contains(word) ? 1 : 0)
            }
            return score > 0 ? (item, score) : nil
        }
        return scored.sorted { ($0.1, $0.0.time) > ($1.1, $1.0.time) }.prefix(limit).map(\.0)
    }

    /// Письма для `/mail слова`: все слова — в теме или у отправителя,
    /// свежие сверху. Без слов — неразобранные, потом свежие.
    func searchLetters(_ query: String, limit: Int = 8, includeSnippet: Bool = false,
                       excluding: String? = nil) -> [TimelineItem] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            var seen = Set<String>()
            return (unresolved.filter { $0.kind == .mail } + recentLetters(limit: limit))
                .filter { seen.insert($0.id).inserted }.prefix(limit).map { $0 }
        }
        return allMail
            .filter { item in
                guard let mail = item.mail, item.id != excluding else { return false }
                if includeSnippet, mail.movedAway || item.time > now { return false }
                return ChatCommand.matches(query, in: [item.title, mail.from.formatted, includeSnippet ? mail.snippet : ""])
            }
            .sorted { $0.time > $1.time }
            .prefix(limit).map { $0 }
    }

    /// Последние письма из кэша — свежие сверху.
    func recentLetters(limit: Int = 20) -> [TimelineItem] {
        Array(allMail.sorted { $0.time > $1.time }.prefix(limit))
    }

    /// Ящик могли отключить, пока открыто окно письма. После удаления
    /// последнего ящика тестовый источник не должен принять реальный черновик.
    private func isMissingAccount(_ draft: OutgoingMail) -> Bool {
        guard !options.demo, let id = draft.accountID else { return false }
        return providers[id] == nil
    }

    /// Отправить письмо из отдельного окна (не черновик правой панели).
    /// Ошибку — словами, для самого окна.
    func send(_ draft: OutgoingMail, replyingTo: String? = nil) async -> String? {
        if isMissingAccount(draft) { return String(localized: "Выберите доступный ящик отправителя.") }
        guard !(draft.to + draft.cc + draft.bcc).isEmpty else { return String(localized: "Не указан получатель") }
        sendingInWindows += 1
        defer { sendingInWindows -= 1 }
        do {
            try await mail.send(draft, replyingTo: replyingTo)
            sentMailChanged()
            if let id = draft.recoveryID { removeDraftRecovery(id) }
            if let replyingTo { mark(replyingTo) { $0.answeredAt = self.now } }
            if let handle = draft.draftHandle { await deleteDraft(handle) }
            return nil
        } catch {
            return String(localized: "Письмо не отправлено: \(MailAccounts.describe(error))")
        }
    }

    /// Черновик нового письма для отдельного окна — с ящиком по умолчанию.
    func newDraft(to people: [Person], subject: String, text: String) -> OutgoingMail {
        OutgoingMail(to: people, subject: subject, text: text, accountID: newMailAccountID)
    }

    /// Свои адреса во всех ящиках — ассистенту, чтобы знал, кто «я».
    var ownAddresses: [String] { mail.ownAddresses.sorted() }

    /// Встречи и напоминания за период — для контекста ассистента.
    func calendarItems(from: Date, to: Date) async -> [TimelineItem] {
        decorate(await calendarSource.items(from: from, to: to))
    }

    /// Общий календарь при обычном чтении обращается к Exchange. В палитре
    /// используем его уже загруженные встречи и отдельную выборку macOS.
    func quickCalendarItems(in span: Range<Date>, extraDay: Bool = false) async -> [TimelineItem] {
        if options.demo {
            return await systemCalendar.items(from: span.lowerBound, to: span.upperBound)
        }
        let local = await EventKitCalendar.localSearchItems(in: span, hidden: hiddenCalendars,
                                                           includeReminders: !extraDay)
        guard !Task.isCancelled else { return [] }
        return extraDay ? local : local + exchangeCalendars.values.flatMap(\.localSearchItems)
    }

    var quickNavigationProblem: String? {
        if draft != nil { return String(localized: "Сохраните или завершите письмо перед сменой раздела") }
        if notesSectionState.session.hasUnsavedEdits {
            return String(localized: "Правки не сохранены. Скопируйте текст перед обновлением.")
        }
        return nil
    }

    func openQuickDay(_ date: Date, selecting item: TimelineItem? = nil) {
        show(.calendar, restore: false)
        assistantOpen = false
        dayCalendarOpen = false
        phoneOpen = false
        showCalendar(.day)
        show(day: date)
        // Если искали вне открытого месяца, карточка должна стать доступна
        // сразу, пока обычная загрузка дня ещё ждёт сервер.
        if let item { byID[item.id] = decorate([item]).first }
        selectedID = item?.id
    }

    /// Человек по тому, как его назвала модель: адрес («Имя <a@b>» или
    /// просто адрес) — как есть; имя — только если оно однозначно находится
    /// среди отправителей известных писем. Выдуманный адрес из имени не
    /// собираем: письмо ушло бы не тому.
    func person(matching text: String) -> Person? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let open = trimmed.lastIndex(of: "<"), let close = trimmed.lastIndex(of: ">"), open < close {
            let address = String(trimmed[trimmed.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
            let name = String(trimmed[..<open]).trimmingCharacters(in: CharacterSet(charactersIn: " \""))
            return address.contains("@") ? Person(name: name.isEmpty ? nil : name, address: address) : nil
        }
        if trimmed.contains("@") { return Person(name: nil, address: trimmed) }
        let lower = trimmed.lowercased()
        var found: [String: Person] = [:]
        for item in allMail {
            guard let mail = item.mail else { continue }
            for person in [mail.from] + mail.to + mail.cc {
                guard let address = person.normalizedAddress, let name = person.name?.lowercased(),
                      name == lower || name.hasPrefix(lower + " ") else { continue }
                found[address] = person
            }
        }
        return found.count == 1 ? found.values.first : nil
    }

    /// Длительность новой встречи — из настроек, по умолчанию полчаса.
    @Published var newEventMinutes = UserDefaults.standard.object(forKey: "newEventMinutes") as? Int ?? 30 {
        didSet { UserDefaults.standard.set(newEventMinutes, forKey: "newEventMinutes") }
    }

    /// Что несёт «+», которую тащат на календарь: не элемент, а новая встреча.
    /// Ссылка, а не строка: строкой переносятся элементы, и по типу ещё до
    /// броска видно, что тащат «+» — можно рисовать заготовку встречи.
    /// Что несёт «Создать», когда её тащат на таймлайн: дорожка решает,
    /// письмо это или встреча.
    static let newItemURL = URL(string: "trudaybook://new-item")!

    /// Элемент, который сейчас тащат по шкале (`ListDragSource`), — чтобы
    /// показать, на какое время он встанет. Не `@Published`: перерисовывать
    /// всё окно ради него нечего — видно только `draggingCalendarItem`.
    var dragging: TimelineItem? {
        didSet {
            let calendarItem = dragging.map { $0.kind != .mail } ?? false
            if calendarItem != draggingCalendarItem { draggingCalendarItem = calendarItem }
        }
    }
    /// Тащат встречу или напоминание — полосы «на весь день» видны заранее,
    /// чтобы было понятно, куда бросить.
    @Published private(set) var draggingCalendarItem = false
    /// Заготовку новой встречи ведут удержанием мыши — полосы тоже видны:
    /// в полосу её можно завести, и встреча будет на весь день.
    @Published var holdArmed = false
    /// Над какой полосой сейчас заготовка, которую ведут удержанием.
    @Published var holdAllDayStrip: String?
    /// Полосы «на весь день» на экране — где (в координатах окна) и чей день.
    /// Удержание мыши — жест, а не перетаскивание: полоса сама его не видит,
    /// и заготовка узнаёт, что над полосой, отсюда.
    var allDayStrips: [String: (day: Date, frame: CGRect)] = [:]

    var showsAllDayStrips: Bool { draggingCalendarItem || holdArmed }

    func allDayStrip(at point: CGPoint) -> (id: String, day: Date)? {
        allDayStrips.first { $0.value.frame.contains(point) }.map { ($0.key, $0.value.day) }
    }

    /// Новая встреча на весь день — «Создать» или заготовку завели в полосу дня.
    func startNewEvent(allDayOn date: Date) {
        guard !keepCaptureEditor() else { return }
        let start = calendar.startOfDay(for: date)
        startNewEvent(at: start)
        eventEditor?.draft.isAllDay = true
        eventEditor?.draft.start = start
        eventEditor?.draft.end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
    }

    /// Время под курсором при броске — до пяти минут, как и перенос.
    static func dropTime(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 300).rounded() * 300)
    }

    /// Перенос встречи с участниками ждёт подтверждения: им уйдёт
    /// обновлённое приглашение.
    struct PendingMove: Identifiable {
        let id = UUID()
        let item: TimelineItem
        let date: Date
        /// Брошено в шапку дня — встреча станет событием на весь день.
        var allDay = false
    }
    @Published var pendingMove: PendingMove?

    func confirmMove() {
        guard let move = pendingMove else { return }
        pendingMove = nil
        if move.allDay {
            makeAllDay(move.item, on: move.date)
        } else {
            reschedule(move.item, to: move.date)
        }
    }

    /// Встречу или напоминание бросили в шапку дня — на весь этот день.
    func dropAllDay(_ id: String, on day: Date) {
        guard let item = item(id) else {
            DebugLog.write("бросок в шапку дня: элемент не найден")
            return
        }
        DebugLog.write("бросок в шапку дня: \(item.kind.rawValue)")
        // Письмо на весь день не отложить — для него есть шкала.
        guard item.kind != .mail else { return }
        let start = calendar.startOfDay(for: day)
        if item.isAllDay, calendar.isDate(item.time, inSameDayAs: start) { return }
        if case .disabled(let reason) = availability(of: .reschedule, for: item) {
            errorMessage = reason
            return
        }
        if hasGuests(item) {
            pendingMove = PendingMove(item: item, date: start, allDay: true)
            return
        }
        makeAllDay(item, on: start)
    }

    /// Сделать встречу событием на весь день (у повторяющейся — только это
    /// вхождение), напоминание — со сроком без времени.
    func makeAllDay(_ item: TimelineItem, on day: Date) {
        let start = calendar.startOfDay(for: day)
        Task {
            do {
                switch item.kind {
                case .reminder:
                    try await calendarSource.setAllDay(item, on: start)
                case .event:
                    var draft = try await calendarSource.draft(for: item)
                    draft.isAllDay = true
                    draft.start = start
                    draft.end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
                    try await calendarSource.update(item, to: draft, scope: .thisEvent)
                    // Время начала — в идентификаторе встречи: это уже другой элемент.
                    if selectedID == item.id { selectedID = nil }
                case .mail:
                    return
                }
                await reload()
                await loadBusyDays()
            } catch {
                errorMessage = String(localized: "Не удалось сделать на весь день: \(MailAccounts.describe(error))")
            }
        }
    }

    /// Есть ли у встречи участники, кроме меня.
    func hasGuests(_ item: TimelineItem) -> Bool {
        item.event?.attendees.contains { !$0.isMe } == true
    }

    /// Бросили элемент на шкалу — перенести на это время. Письмо — только
    /// вперёд: вернуть его в прошлое значило бы оставить неразобранным.
    func dropItem(_ id: String, at date: Date) {
        guard let item = item(id) else {
            DebugLog.write("бросок на шкалу: элемент не найден")
            return
        }
        DebugLog.write("бросок на шкалу: \(item.kind.rawValue)")
        if item.kind == .mail, date <= now { return }
        let when = Self.dropTime(date)
        if item.kind == .event, when == item.time { return }
        // С участниками — сначала спросить: перенос уйдёт им приглашением.
        if hasGuests(item), availability(of: .reschedule, for: item).isEnabled {
            pendingMove = PendingMove(item: item, date: when)
            return
        }
        reschedule(item, to: when)
    }

    /// Письмо брошено на дорожку встреч — напоминание о нём на это время
    /// в списке по умолчанию: тема письма, отправитель и ссылка, которая
    /// открывает письмо в Trudaybook. Само письмо не меняется. Текст письма
    /// в напоминание не идёт — оно уйдёт в «Напоминания» iCloud.
    func remind(aboutLetter id: String, at date: Date) {
        guard let item = item(id), let info = item.mail else { return }
        let when = Self.dropTime(date)
        guard when > now else { return }
        var link = URLComponents()
        link.scheme = "trudaybook"
        link.host = "item"
        link.queryItems = [URLQueryItem(name: "id", value: id)]
        let notes = [String(localized: "Письмо от \(info.from.display)"), link.url?.absoluteString]
            .compactMap { $0 }.joined(separator: "\n")
        let draft = ReminderDraft(title: item.title.isEmpty ? String(localized: "Письмо без темы") : item.title,
                                  due: when, hasTime: true, notes: notes, listID: newReminderListID)
        Task {
            do {
                try await calendarSource.createReminder(draft)
                DebugLog.write("бросок на шкалу: из письма — напоминание")
                await reload()
            } catch {
                errorMessage = String(localized: "Напоминание не сохранилось: \(error.localizedDescription)")
            }
        }
    }

    /// Новая встреча там, куда бросили «+» или где подержали мышь: время —
    /// вниз до четверти часа, затем окно редактирования.
    /// Бросок в клетку дня месяца: на весь день — на весь этот день,
    /// со временем — на этот день в то же время.
    func drop(_ id: String, onDay day: Date) {
        guard let item = item(id) else {
            DebugLog.write("бросок в день месяца: элемент не найден")
            return
        }
        if item.isAllDay {
            dropAllDay(id, on: day)
            return
        }
        let time = calendar.dateComponents([.hour, .minute], from: item.time)
        guard let date = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day) else { return }
        dropItem(id, at: date)
    }

    func startNewEvent(dropped date: Date) {
        startNewEvent(at: Self.snapToQuarter(date))
    }

    // MARK: - Почта и календарь по умолчанию

    /// Ссылка `mailto:` или файл `.ics` от macOS — Trudaybook назначен
    /// почтой или календарём по умолчанию (или файл открыли в нём).
    func open(urls: [URL]) {
        for url in urls {
            if url.scheme == "trudaybook" {
                openFromWidget(url)
            } else if let link = MailtoLink.parse(url) {
                startNewMail(to: link.to)
                draft?.cc = link.cc
                draft?.bcc = link.bcc
                draft?.subject = link.subject
                draft?.text = link.body
                DebugLog.write("открыта ссылка mailto: адресатов \(link.to.count + link.cc.count + link.bcc.count)")
            } else if url.isFileURL, EmailFile.isEmailFile(url) {
                LetterWindow.open(file: url, model: self)
            } else if url.isFileURL {
                openCalendarFile(url)
            }
        }
    }

    // MARK: - Письмо в отдельном окне

    /// Тело письма, которое не выбрано в главном окне, — для окна письма.
    func letterBody(of id: String) async -> MailBody? {
        await fetchedBody(id)
    }

    /// Совпадения отправителя с одним из своих адресов недостаточно:
    /// письмо могло прийти из другого подключённого ящика.
    private func continuingSent(_ item: TimelineItem) -> Bool {
        if let folder = MailItemID.folderID(of: item.id) {
            return folders.contains { $0.id == folder && $0.role == .sent }
        }
        // У тестового провайдера имя папки не входит в идентификатор.
        if conversationSent.contains(where: { $0.id == item.id }) { return true }
        let current = listFolderID
        return folders.contains { $0.id == current && $0.role == .sent } && folderItems.contains { $0.id == item.id }
    }

    /// Единый выбор адресата для панели и отдельного окна.
    func windowReply(to item: TimelineItem, body: MailBody?, all: Bool) -> OutgoingMail? {
        var reply = ReplyBuilder.reply(to: item, body: body, all: all, ownAddresses: mail.ownAddresses,
                                       continuingSent: continuingSent(item))
        reply?.accountID = senderAccount(for: item)
        return reply
    }

    // MARK: - Черновики

    private func configureDraftRecovery(key: Data) {
        guard !options.demo, !recoveryDurable, let sealer = DataSealer(keyData: key) else { return }
        do {
            let folder = try SQLiteDatabase.applicationSupportURL("DraftRecovery")
            let store = try DraftRecoveryStore(directory: folder, sealer: sealer)
            for record in recoveryStore.all { try store.save(record) }
            recoveryStore = store
            recoveryDurable = true
            publishDraftRecovery()
        } catch { DebugLog.write("черновики: локальное хранилище недоступно") }
    }

    func registerDraftRecovery(_ id: UUID, flush: @escaping () -> Void) {
        activeRecoveries[id] = flush
        publishDraftRecovery()
    }

    func releaseDraftRecovery(_ id: UUID) {
        activeRecoveries[id] = nil
        publishDraftRecovery()
    }

    @discardableResult
    func saveDraftRecovery(_ record: DraftRecoveryStore.Record) -> Bool {
        do {
            try recoveryStore.save(record)
            unwrittenRecoveries[record.id] = nil
            publishDraftRecovery()
            return options.demo || recoveryDurable
        } catch {
            unwrittenRecoveries[record.id] = record
            publishDraftRecovery()
            DebugLog.write("черновик: локальная запись не удалась")
            return false
        }
    }

    func removeDraftRecovery(_ id: UUID) {
        unwrittenRecoveries[id] = nil
        do { try recoveryStore.remove(id); publishDraftRecovery() }
        catch { errorMessage = String(localized: "Не удалось удалить локальную копию черновика") }
    }

    private func publishDraftRecovery() {
        let visible = (recoveryStore.all.filter { unwrittenRecoveries[$0.id] == nil } + unwrittenRecoveries.values)
            .filter { activeRecoveries[$0.id] == nil }.sorted { $0.updated > $1.updated }
        if recoverableDrafts != visible { recoverableDrafts = visible }
    }

    func recoverDraft(_ record: DraftRecoveryStore.Record) {
        guard activeRecoveries[record.id] == nil else { return }
        if !options.demo, let accountID = record.mail.accountID, !accounts.contains(where: { $0.id == accountID }) {
            errorMessage = String(localized: "Подключите ящик, чтобы продолжить черновик.")
            return
        }
        var mail = record.mail
        mail.recoveryID = record.id
        ComposeWindow.show(mail, model: self, replyingTo: record.replyID)
    }

    func flushDraftRecovery() -> Bool {
        for flush in Array(activeRecoveries.values) { flush() }
        for record in Array(unwrittenRecoveries.values) { _ = saveDraftRecovery(record) }
        return options.demo || (unwrittenRecoveries.isEmpty && (recoveryDurable || recoveryStore.all.isEmpty))
    }

    /// Сохранить черновик в «Черновики» ящика. Ошибка — словами, для окна письма.
    func saveDraft(_ mail: OutgoingMail) async -> Result<String, ReplyTemplateError> {
        if isMissingAccount(mail) {
            return .failure(.init(code: "draft", message: String(localized: "Выберите доступный ящик отправителя.")))
        }
        if options.demo, options.demoDraftFailure {
            return .failure(.init(code: "draft", message: String(localized: "Не удалось обновить")))
        }
        do {
            let handle = try await self.mail.saveDraft(mail)
            DebugLog.write("черновик сохранён: получателей \((mail.to + mail.cc + mail.bcc).count), вложений \(mail.attachments.count)")
            if isShowingDrafts { await reloadList() }
            await loadReplyDrafts()
            return .success(handle)
        } catch {
            DebugLog.write("черновик не сохранён: \(MailAccounts.describe(error))")
            return .failure(.init(code: "draft", message: String(localized: "Черновик не сохранён: \(MailAccounts.describe(error))")))
        }
    }

    func deleteDraft(_ handle: String) async {
        do {
            try await mail.deleteDraft(handle)
            DebugLog.write("черновик убран")
            if isShowingDrafts { await reloadList() }
            await loadReplyDrafts()
        } catch {
            DebugLog.write("черновик не убран: \(MailAccounts.describe(error))")
        }
    }

    /// Начатый ответ на письмо — черновик в «Черновиках».
    func replyDraft(for item: TimelineItem) -> TimelineItem? {
        guard item.kind == .mail, hasReplyDraft(item) else { return nil }
        return ReplyDrafts.draft(for: item, in: draftItems)
    }

    func hasReplyDraft(_ item: TimelineItem) -> Bool {
        item.mail?.messageID.map(replyDraftTargets.contains) ?? false
    }

    /// Продолжить начатый ответ прямо у письма: цитата — из самого письма,
    /// свой текст, адреса, тема и вложения — из черновика; сохранение
    /// заменит эту версию.
    func continueReply(to item: TimelineItem, draft started: TimelineItem, inWindow: Bool = false) {
        guard let info = started.mail else { return }
        let id = item.id
        Task {
            let quoted = try? await mail.peekBody(of: id)
            guard let saved = try? await mail.peekBody(of: started.id) else {
                errorMessage = String(localized: "Черновик не открылся")
                return
            }
            let handle = await mail.draftHandle(of: started.id)
            guard inWindow || selectedID == id || selectedID == nil || selectedID == started.id,
                  var reply = ReplyBuilder.reply(to: item, body: quoted, all: false, ownAddresses: mail.ownAddresses) else { return }
            reply.to = info.to
            reply.cc = info.cc
            reply.subject = started.title
            reply.text = ReplyDrafts.ownText(saved.plainText, attribution: reply.quote?.attribution)
            reply.attachments = saved.attachments
            reply.accountID = info.accountID
            reply.draftHandle = handle
            if inWindow {
                ComposeWindow.show(reply, model: self, replyingTo: id, item: item)
                return
            }
            if selectedID != id { selectedID = id }
            draft = reply
            draftReplyTo = id
            draftSerial += 1
        }
    }

    /// Письмо из открытой внизу папки «Черновики».
    func isDraft(_ item: TimelineItem) -> Bool {
        isShowingDrafts && folderItems.contains { $0.id == item.id }
    }

    /// Внизу открыта папка «Черновики».
    var isShowingDrafts: Bool {
        guard case .folder(let id) = listMode else { return false }
        return folders.first { $0.id == id }?.role == .drafts
    }

    /// Письмо из «Черновиков» — продолжить в отдельном окне: правая панель
    /// остаётся папке. Текст — простой: оформление чужой программы
    /// в поле ввода не переносим (HTML в поле — это и загрузки из сети).
    func continueDraft(_ item: TimelineItem, inWindow: Bool = true) {
        guard let info = item.mail else { return }
        // Ответ на известное письмо — продолжить у самого письма, с цитатой.
        if let target = ReplyDrafts.target(of: item),
           let original = (allMail + liveMatches).first(where: { $0.mail?.messageID == target }) {
            continueReply(to: original, draft: item, inWindow: inWindow)
            return
        }
        Task {
            do {
                let body = try await mail.peekBody(of: item.id)
                var draft = OutgoingMail(to: info.to, cc: info.cc, subject: item.title, text: body.plainText,
                                         inReplyTo: info.inReplyTo, references: info.references, accountID: info.accountID,
                                         attachments: body.attachments)
                draft.draftHandle = await mail.draftHandle(of: item.id)
                ComposeWindow.show(draft, model: self)
            } catch {
                errorMessage = String(localized: "Черновик не открылся: \(MailAccounts.describe(error))")
            }
        }
    }

    /// Нажатие по виджету: `trudaybook://today`, `…/unresolved`,
    /// `…/item?id=…`. Схему может позвать и сайт — поэтому только показать,
    /// ничего не менять.
    private func openFromWidget(_ url: URL) {
        switch url.host {
        case "today":
            showToday()
        case "unresolved", "inbox":
            // «unresolved» — ссылка виджетов до 1.2.
            showToday()
            show(list: .inbox)
        case "item":
            guard let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "id" })?.value, id.count < 2000 else { return }
            open(itemID: id)
        default:
            break
        }
    }

    /// Встреча из файла `.ics` — окном новой встречи. Текст файла в журнал
    /// не пишется; большой файл (выгрузка календаря) не читается.
    private func openCalendarFile(_ url: URL) {
        guard !keepCaptureEditor() else { return }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= CalendarFile.maxSize, let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let draft = CalendarFile.draft(fromICS: text, calendarID: newEventCalendarID, timeZone: MailTimeZones.zone(named:))
        else {
            errorMessage = String(localized: "В файле нет встречи, которую можно открыть.")
            return
        }
        DebugLog.write("открыт файл календаря")
        show(day: draft.start)
        eventEditor = EventEditorRequest(draft: draft, editing: nil)
        eventEditor?.reminderListID = newReminderListID
    }

    /// `--drop-preview` для снимка (только в тестовом режиме): `15:30` —
    /// заготовка встречи, `mail` — «Создать» над дорожкой писем,
    /// `move:15:30` — куда встанет выбранное, если его отпустить здесь.
    func debugDropGhost(on dayStart: Date, lane: DropLane) -> DropGhost? {
        guard options.demo, let text = options.dropPreview, calendar.isDate(dayStart, inSameDayAs: day) else { return nil }
        if text == "mail" { return lane == .mail ? .newMail : nil }
        if text.hasPrefix("move:") {
            guard lane == .events, let item = selectedItem, let time = debugTime(String(text.dropFirst(5)), on: dayStart) else { return nil }
            return item.kind == .mail ? .remind(item, time) : .move(item, time)
        }
        guard lane == .events, let time = debugTime(text, on: dayStart) else { return nil }
        return .newEvent(time)
    }

    private func debugTime(_ text: String, on dayStart: Date) -> Date? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: dayStart)
    }

    static func snapToQuarter(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 900).rounded(.down) * 900)
    }

    /// Встречу — в редактор; у повторяющейся — вместе с правилом серии.
    func startEditing(_ item: TimelineItem) {
        guard !keepCaptureEditor() else { return }
        let previousEditor = eventEditor?.id
        Task {
            do {
                let draft = try await calendarSource.draft(for: item)
                // За время чтения календаря уже могли открыть другой черновик.
                guard eventEditor?.id == previousEditor else { return }
                eventEditor = EventEditorRequest(draft: draft, editing: item)
            } catch {
                errorMessage = String(localized: "Встреча не открылась: \(MailAccounts.describe(error))")
            }
        }
    }

    /// Встречу с этими людьми — например, из письма.
    func startMeeting(with item: TimelineItem) {
        guard !keepCaptureEditor() else { return }
        guard let info = item.mail else { return startNewEvent() }
        let people = ([info.from] + info.to + info.cc).filter { !isMine($0) }
        var unique: [Person] = []
        for person in people where !unique.contains(where: { $0.normalizedAddress == person.normalizedAddress }) {
            unique.append(person)
        }
        startNewEvent(attendees: unique)
        eventEditor?.draft.title = ReplyBuilder.replySubject(item.title).replacingOccurrences(of: "Re: ", with: "")
    }

    /// Сохранить встречу. `true` — получилось, редактор можно закрыть.
    /// `autoJoin` — своя отметка «открыть ссылку в начале», если её меняли.
    func saveEvent(_ request: EventEditorRequest, draft: EventDraft, scope: RecurrenceScope,
                   autoJoin: Bool? = nil) async -> Bool {
        isSavingEvent = true
        defer { isSavingEvent = false }
        do {
            if let item = request.editing {
                try await calendarSource.update(item, to: draft, scope: scope)
                if let autoJoin { setAutoJoin(autoJoin, for: item) }
                // Идентификатор вхождения содержит время начала — после правки
                // это уже другой элемент.
                if selectedID == item.id { selectedID = nil }
            } else {
                try await calendarSource.create(draft)
                if let autoJoin { await setAutoJoin(autoJoin, forCreated: draft) }
            }
            if eventEditor?.id == request.id { eventEditor = nil }
            show(day: draft.start)
            await reload()
            await loadBusyDays()
            return true
        } catch {
            errorMessage = String(localized: "Встреча не сохранилась: \(MailAccounts.describe(error))")
            return false
        }
    }

    /// Что случится при «Отклонить» — для окна подтверждения.
    func declineDescription(_ item: TimelineItem) -> (title: String, button: String, message: String) {
        switch item.detail {
        case .reminder:
            return (String(localized: "Удалить напоминание «\(item.title)»?"), String(localized: "Удалить"), String(localized: "Оно удалится и из «Напоминаний»."))
        case .event(let info):
            let guests = info.attendees.contains { !$0.isMe }
            if info.canEdit {
                return (guests ? String(localized: "Отменить встречу «\(item.title)»?") : String(localized: "Удалить встречу «\(item.title)»?"),
                        guests ? String(localized: "Отменить встречу") : String(localized: "Удалить"),
                        guests ? String(localized: "Участники получат отмену, встреча уйдёт из календаря.") : String(localized: "Встреча уйдёт из календаря."))
            }
            let viaExchange = info.calendarID?.hasPrefix("ews-cal:") == true
            let byMail = info.myResponse != nil && Invitation.event(item) != nil
            return (String(localized: "Отклонить встречу «\(item.title)»?"), String(localized: "Отклонить"),
                    viaExchange || byMail ? String(localized: "Организатор получит отказ, встреча уйдёт из календаря.")
                                : String(localized: "Встреча уйдёт из календаря «\(info.calendarTitle)»."))
        case .mail:
            return ("", "", "")
        }
    }

    func confirmDecline(_ item: TimelineItem) {
        declineTarget = nil
        // Чужая встреча — отказ организатору и у календаря macOS (письмом),
        // а не тихое удаление у себя.
        if let info = item.event, !info.canEdit, info.myResponse != nil {
            respondToEvent(item, .decline)
            return
        }
        Task {
            do {
                try await calendarSource.decline(item)
                if selectedID == item.id { selectedID = nil }
                await reload()
                await loadBusyDays()
            } catch {
                errorMessage = String(localized: "Не получилось: \(MailAccounts.describe(error))")
            }
        }
    }

    /// Удалить можно из календаря, который разрешает правку, — и чужую
    /// встречу тоже: она уйдёт только из своего календаря.
    func canDelete(_ item: TimelineItem) -> Bool {
        guard let info = item.event else { return false }
        return calendarSources.first { $0.id == info.calendarID }?.isWritable ?? info.canEdit
    }

    func deleteEvent(_ item: TimelineItem, scope: RecurrenceScope) {
        deleteEventTarget = nil
        Task {
            do {
                try await calendarSource.delete(item, scope: scope)
                if selectedID == item.id { selectedID = nil }
                await reload()
                await loadBusyDays()
            } catch {
                errorMessage = String(localized: "Встреча не удалилась: \(MailAccounts.describe(error))")
            }
        }
    }

    /// Новое напоминание — в том же окне, что и встреча, с переключателем.
    func startNewReminder(at date: Date? = nil, proposal: ReminderDraft? = nil) {
        guard !keepCaptureEditor() else { return }
        let due = proposal?.due ?? date ?? (calendar.isDate(day, inSameDayAs: now)
            ? Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 3600).rounded(.up) * 3600)
            : day.addingTimeInterval(10 * 3600))
        let draft = EventDraft(title: proposal?.title ?? "", start: due, end: due.addingTimeInterval(30 * 60),
                               notes: proposal?.notes ?? "", calendarID: newEventCalendarID)
        eventEditor = EventEditorRequest(draft: draft, editing: nil, kind: .reminder,
                                         reminderListID: proposal?.listID ?? newReminderListID,
                                         reminderHasDue: proposal == nil || proposal?.due != nil,
                                         reminderHasTime: proposal?.hasTime ?? true)
    }

    func saveReminder(_ draft: ReminderDraft, editorID: UUID? = nil) async -> Bool {
        do {
            try await calendarSource.createReminder(draft)
            if let editorID, eventEditor?.id == editorID { eventEditor = nil }
            if let due = draft.due { show(day: due) }
            await reload()
            return true
        } catch {
            errorMessage = String(localized: "Напоминание не сохранилось: \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Люди и занятость

    /// Мой адрес в календаре встречи — для строки «Вы» в планировщике.
    func myAddress(forCalendar id: String?) -> String? {
        if let id, id.hasPrefix("ews-cal:") {
            let accountID = String(id.dropFirst("ews-cal:".count))
            return accounts.first { $0.id == accountID }?.email
        }
        return accounts.first(where: { $0.kind == .exchange })?.email ?? accounts.first?.email ?? Demo.me.address
    }

    /// Если нужный Exchange отключили, не передаём его адреса другому серверу.
    func schedulingService(forCalendar id: String?) -> SchedulingService? {
        if options.demo { return scheduling }
        guard let id else { return nil }
        return exchangeCalendars.values.first { $0.calendarID == id }?.service
    }

    /// Занятость за сутки дня `day` — моя и участников.
    func availability(for people: [Person], calendarID: String?, day: Date) async -> [String: PersonAvailability] {
        guard let service = schedulingService(forCalendar: calendarID), !Task.isCancelled else { return [:] }
        // Своё имя может оказаться и среди выделенных адресов. Одинаковые
        // ключи недопустимы в словаре, в том числе в ветке сетевой ошибки.
        var seen = Set<String>()
        let addresses = ([myAddress(forCalendar: calendarID)] + people.map(\.address))
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        let start = calendar.startOfDay(for: day)
        do {
            return try await service.availability(of: addresses, from: start, to: start.addingTimeInterval(86_400))
        } catch {
            return Dictionary(uniqueKeysWithValues: addresses.map {
                ($0, PersonAvailability(problem: MailAccounts.describe(error)))
            })
        }
    }

    /// Подсказки для поля «Кому» и участников: переписка, Контакты,
    /// адресная книга Exchange. Свои адреса не предлагаются.
    func suggestions(for text: String, calendarID: String? = nil) async -> [Person] {
        let needle = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return [] }
        func matches(_ person: Person) -> Bool {
            (person.name ?? "").lowercased().contains(needle) || (person.address ?? "").lowercased().contains(needle)
        }
        let recent = (allMail + folderItems).compactMap(\.mail).flatMap { [$0.from] + $0.to + $0.cc }.filter(matches)
        let contacts = options.demo ? [] : await PeopleSearch.contacts(matching: needle)
        guard !Task.isCancelled else { return [] }
        let service = calendarID == nil ? scheduling : schedulingService(forCalendar: calendarID)
        let directory = needle.count >= 2 ? ((try? await service?.searchDirectory(text)) ?? []) : []

        var result: [Person] = []
        var seen = mail.ownAddresses
        for person in directory + contacts + recent {
            guard let address = person.normalizedAddress, !seen.contains(address) else { continue }
            seen.insert(address)
            result.append(person)
            if result.count >= 12 { break }
        }
        return result
    }

    // MARK: - Подписи

    /// Подписи ящиков: в тестовом режиме — в памяти, иначе в UserDefaults.
    @Published private var demoSignatures: [String: String] = [:]
    @Published var signatureInReplies = UserDefaults.standard.object(forKey: "signatureInReplies") as? Bool ?? true {
        didSet { if !options.demo { UserDefaults.standard.set(signatureInReplies, forKey: "signatureInReplies") } }
    }

    private static func signatureKey(_ accountID: String?) -> String { "signature.\(accountID ?? "default")" }

    func signature(for accountID: String?) -> String {
        if options.demo { return demoSignatures[Self.signatureKey(accountID)] ?? "" }
        return UserDefaults.standard.string(forKey: Self.signatureKey(accountID)) ?? ""
    }

    func setSignature(_ text: String, for accountID: String?) {
        objectWillChange.send()
        if options.demo {
            demoSignatures[Self.signatureKey(accountID)] = text
        } else {
            UserDefaults.standard.set(text, forKey: Self.signatureKey(accountID))
        }
    }

    /// Подпись для черновика: у ответа — если так настроено.
    func signatureForDraft(accountID: String?, isReply: Bool) -> String {
        guard !isReply || signatureInReplies else { return "" }
        return signature(for: accountID).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Подпись с оформлением и картинками — файлом RTFD в папке приложения
    // (картинкам не место в UserDefaults); простой текст — рядом, как раньше:
    // им подписан ответ из уведомления, где оформления нет.
    private var demoRichSignatures: [String: NSAttributedString] = [:]
    private var richSignatureCache: [String: NSAttributedString?] = [:]

    private static func signatureFile(_ accountID: String?) -> URL? {
        let name = signatureKey(accountID).map { $0.isLetter || $0.isNumber || "._-@".contains($0) ? $0 : "_" }
        return try? SQLiteDatabase.applicationSupportURL(String(name) + ".rtfd")
    }

    func richSignature(for accountID: String?) -> NSAttributedString? {
        let key = Self.signatureKey(accountID)
        if options.demo { return demoRichSignatures[key] }
        if let cached = richSignatureCache[key] { return cached }
        let loaded = Self.signatureFile(accountID).flatMap { try? Data(contentsOf: $0) }
            .flatMap { NoteRichText.decode($0, type: .rtfd) }
        richSignatureCache[key] = loaded
        return loaded
    }

    func setSignature(rich: NSAttributedString, for accountID: String?) {
        let key = Self.signatureKey(accountID)
        let plain = rich.string.replacingOccurrences(of: "\u{FFFC}", with: "")
        setSignature(plain, for: accountID)
        let empty = rich.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if options.demo {
            demoRichSignatures[key] = empty ? nil : rich
            return
        }
        richSignatureCache[key] = empty ? .some(nil) : rich
        guard let file = Self.signatureFile(accountID) else { return }
        if empty {
            try? FileManager.default.removeItem(at: file)
        } else if let data = NoteRichText.rtf(rich, type: .rtfd) {
            do {
                try data.write(to: file, options: .atomic)
            } catch {
                errorMessage = String(localized: "Подпись не сохранилась: \(error.localizedDescription)")
            }
        }
    }

    /// Подпись для черновика с оформлением; без оформления — простым текстом.
    /// Пустые строки по краям срезаются, как у простой.
    func richSignatureForDraft(accountID: String?, isReply: Bool) -> NSAttributedString {
        guard !isReply || signatureInReplies else { return NSAttributedString() }
        guard let rich = richSignature(for: accountID) else {
            return NoteRichText.plain(signatureForDraft(accountID: accountID, isReply: isReply))
        }
        let string = rich.string as NSString
        let blank = CharacterSet.whitespacesAndNewlines
        var start = 0, end = string.length
        while start < end, let scalar = Unicode.Scalar(string.character(at: start)), blank.contains(scalar) { start += 1 }
        while end > start, let scalar = Unicode.Scalar(string.character(at: end - 1)), blank.contains(scalar) { end -= 1 }
        return rich.attributedSubstring(from: NSRange(location: start, length: end - start))
    }

    // MARK: - Уведомления

    func previewMailAlert(_ mode: String) {
        guard options.demo else { return }
        notifier.isEnabled = true
        notifier.toPopup = true
        notifier.toMac = false
        notifier.toTrunook = false
        notifier.playSound = false
        notifier.showPreview = mode != "private"
        let count = mode == "batch" ? 5 : 1
        let letters = Array(dayItems.filter { $0.kind == .mail }.prefix(count))
        if letters.isEmpty { notifier.sendTest() }
        else { notifier.notify(letters, account: { self.accountName(of: $0) }) }
    }

    /// Новые письма с прошлой загрузки: непрочитанные, не свои и свежие —
    /// дозагрузка старых дней при листании назад уведомлять не должна.
    private func noticeNewMail() {
        autoLabel()
        let ids = Set(allMail.map(\.id))
        defer { knownMailIDs = (knownMailIDs ?? []).union(ids) }
        guard let known = knownMailIDs, !options.demo else { return }
        let fresh = allMail.filter { item in
            guard !known.contains(item.id), let info = item.mail else { return false }
            return !info.isRead && !isMine(info.from) && item.time > now.addingTimeInterval(-3600)
        }
        guard !fresh.isEmpty else { return }
        DebugLog.write("уведомления: новых писем \(fresh.count)")
        if trunook.holdForFocus(fresh) { return }
        let ownPlaque = trunook.newMail(fresh)
        notifier.notify(fresh, ownPlaque: ownPlaque) { [weak self] item in self?.accountName(of: item) }
    }

    /// Выбранное письмо ушло из списка (архив, корзина, отложено) — выбрать
    /// следующее под ним, а у последнего — предыдущее. Иначе справа оставалось
    /// убранное письмо, и после ⌘E приходилось щёлкать следующее руками.
    /// `order` — список до действия; выбранное не из списка (с таймлайна)
    /// остаётся как есть.
    func selectNeighbour(of id: String, leaving order: [String], gone: Set<String> = []) {
        guard selectedID == id, let index = order.firstIndex(of: id) else { return }
        let remaining = Set(visibleListItems.map(\.id)).subtracting(gone)
        guard !remaining.contains(id) else { return }
        let after = order[(index + 1)...].first { remaining.contains($0) }
        let before = order[..<index].reversed().first { remaining.contains($0) }
        selectedID = after ?? before
    }

    /// Стрелками — к соседнему: в нижнем списке, если выбранное в нём,
    /// иначе по таймлайну дня в порядке времени.
    func moveSelection(by step: Int) {
        if showsDashboard, !dashboardReaderIDs.isEmpty { stepDashboardReader(step); return }
        let list = visibleListItems
        let current = selectedRowID
        let timeline = showsDashboard ? [] : dayItems.filter { !$0.isAllDayBand }.sorted { effectiveTime(of: $0) < effectiveTime(of: $1) }
        let sequence: [TimelineItem]
        if let id = current, !list.contains(where: { $0.id == id }), timeline.contains(where: { $0.id == id }) {
            sequence = timeline
        } else {
            sequence = list.isEmpty ? timeline : list
        }
        guard !sequence.isEmpty else { return }
        let index = sequence.firstIndex { $0.id == current }
        let next = index.map { min(max($0 + step, 0), sequence.count - 1) } ?? 0
        selectedID = sequence[next].id
    }

    // MARK: - Несколько писем

    /// При смене вида или появлении нового ответа открытое письмо может
    /// оказаться в середине переписки. Стрелки идут от её видимой строки.
    private var selectedRowID: String? {
        guard showsMailConversations, let id = selectedID, let index = conversationCache?.result,
              let thread = index.thread(containing: id) else { return selectedID }
        return index.target(of: thread)?.id ?? id
    }

    /// При смене вида то же письмо может оказаться внутри другой группы.
    /// Раскрываем только её, сохраняя исходную цель ответа и строку поиска.
    func revealMailRowAfterViewChange() -> String? {
        guard section == .mail, !showsDashboard, !isShowingDrafts, let selectedID,
              let thread = listThreads.first(where: { $0.items.contains { $0.id == selectedID } }) else { return nil }
        if !showsMailConversations, thread.head.id != selectedID, !isThreadOpen(thread.key) {
            if isSearchingThreads { threadDisclosure.collapsedInSearch.remove(thread.key) }
            else { threadDisclosure.expanded.insert(thread.key) }
        }
        if !collapsedSections.isEmpty,
           let group = listSections?.first(where: { $0.threads.contains { $0.head.id == thread.head.id } }),
           collapsedSections.contains(group.section.key) {
            collapsedSections.remove(group.section.key)
        }
        return selectedRowID
    }

    func isSelected(_ id: String) -> Bool {
        multiSelection.isEmpty ? selectedID == id : multiSelection.contains(id)
    }

    /// Выделенное в порядке списка — для панели «Выбрано N».
    var selectionItems: [TimelineItem] {
        guard !multiSelection.isEmpty else { return [] }
        let order = Dictionary(visibleListItems.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let known = multiSelection.compactMap(item)
        return known.sorted { (order[$0.id] ?? .max) < (order[$1.id] ?? .max) }
    }

    /// Щелчок по строке списка: с ⇧ — выделить подряд от прежней строки,
    /// с ⌘ — добавить или убрать одну, без них — выбрать одну.
    func click(_ item: TimelineItem, extend: Bool, toggle: Bool, thread: MailThread? = nil) {
        // Обычный щелчок не требует повторной группировки всех писем и прокрутки.
        if !extend && !toggle {
            if let thread, thread.head.id == item.id, !showsMailConversations, !isThreadOpen(thread.key) {
                toggleThread(thread.key)
            }
            if selectedID != item.id { clickedSelectionID = item.id; selectedID = item.id }
            else if !multiSelection.isEmpty { multiSelection = [] }
            return
        }
        let order = visibleListItems.map(\.id)
        if extend, let anchor = selectionAnchor ?? selectedRowID,
           let from = order.firstIndex(of: anchor), let to = order.firstIndex(of: item.id) {
            let range = Set(order[min(from, to)...max(from, to)])
            if range.count > 1 {
                multiSelection = range
                selectionAnchor = anchor
                selectionEdge = item.id
            } else {
                multiSelection = []
                selectedID = item.id
            }
        } else if toggle, let current = selectedRowID, order.contains(item.id) {
            var chosen = multiSelection.isEmpty ? [current] : multiSelection
            if chosen.contains(item.id) { chosen.remove(item.id) } else { chosen.insert(item.id) }
            if chosen.count > 1 {
                multiSelection = chosen
                selectionAnchor = item.id
                selectionEdge = item.id
            } else if let only = chosen.first {
                multiSelection = []
                selectedID = only
            }
        } else {
            multiSelection = []
            selectedID = item.id
        }
    }

    func shouldScrollToSelection(_ id: String) -> Bool {
        let clicked = clickedSelectionID == id
        clickedSelectionID = nil
        return !clicked
    }

    /// ⇧↑ / ⇧↓ — растянуть выделение: двигается дальний от якоря край.
    func extendSelection(by step: Int) {
        let list = visibleListItems
        guard let anchor = selectionAnchor ?? selectedRowID, list.contains(where: { $0.id == anchor }) else {
            return moveSelection(by: step)
        }
        let edgeID = multiSelection.isEmpty ? anchor : (selectionEdge ?? anchor)
        guard let edge = list.firstIndex(where: { $0.id == edgeID }) else { return }
        click(list[min(max(edge + step, 0), list.count - 1)], extend: true, toggle: false)
    }

    func clearMultiSelection() {
        multiSelection = []
        selectionAnchor = nil
    }

    /// MCP работает с одним найденным письмом, даже если интерфейс группирует диалоги.
    func isMCPInboxLetter(_ item: TimelineItem) -> Bool {
        let current = self.item(item.id) ?? item
        return current.kind == .mail && current.mail?.movedAway != true && !trashed.contains(item.id)
            && !archiving.contains(item.id) && availability(of: .archive, for: current).isEnabled
    }

    func queueMCPArchive(_ item: TimelineItem) -> Bool {
        guard isMCPInboxLetter(item), item.id != draftReplyTo else { return false }
        archiveMail(item, accompanying: [])
        return true
    }

    private func archiveMail(_ item: TimelineItem, accompanying chain: [TimelineItem]) {
        let order = visibleListItems.map(\.id)
        let tail = chain.map(\.id)
        let before = snapshot([item.id] + tail)
        archiveLetter(item)
        for letter in chain { archiveLetter(letter) }
        selectNeighbour(of: item.id, leaving: order, gone: Set(tail))
        registerUndo(String(localized: "В архив"), notice: .archive, count: chain.count + 1) {
            $0.restore(before, select: item.id)
        }
    }

    /// Письмо — в архив: отметка сразу, перенос на сервере — следом.
    private func archiveLetter(_ item: TimelineItem) {
        let id = item.id
        mark(id) { $0.archivedAt = self.now }
        // Уже ушло из Входящих (вернули в работу, а теперь снова в архив) —
        // на сервере переносить нечего.
        guard item.mail?.movedAway != true else { return }
        archiving.insert(id)
        // На сервер — не сразу: пока идут секунды отмены, письмо остаётся
        // во Входящих, и ⌘Z возвращает его без второго переноса.
        deferToServer("archive:\(id)") { [weak self] in
            guard let self else { return }
            defer { archiving.remove(id) }
            do {
                try await mail.archive(id)
                liveMatches.removeAll { $0.id == id }
                searchResults?.removeAll { $0.id == id }
                if conversationSent.contains(where: { $0.id == id }) {
                    conversationSent.removeAll { $0.id == id }
                    sentMailChanged()
                }
                if showsDashboard { await loadDashboardFolders() }
            } catch {
                // Письмо могла уже убрать другая программа: Outlook, приняв
                // приглашение, кладёт его в «Удалённые», и перенос отсюда его
                // не находит. Свежий список с сервера — сразу, не ждать опроса.
                let gone = await refreshAfterFailure(of: item, error: error)
                if gone {
                    DebugLog.write("архив: письма уже нет во Входящих — убрано другой программой")
                } else {
                    mark(id) { $0.archivedAt = nil }
                    errorMessage = String(localized: "Письмо не удалось переложить в архив: \(MailAccounts.describe(error))")
                }
            }
        }
    }

    /// После отказа сервера — обновить ящик письма. `true` — письма там
    /// больше нет (сервер так и ответил или оно пропало из списка): человеку
    /// не о чем сообщать, оно уже разобрано.
    private func refreshAfterFailure(of item: TimelineItem, error: Error) async -> Bool {
        let reportedGone: Bool = if case MailNetworkError.gone = error { true } else { false }
        if let accountID = item.mail?.accountID, let provider = providers[accountID] {
            try? await provider.refresh()
        }
        await reload()
        await reloadList()
        return reportedGone || self.item(item.id) == nil
    }

    /// Остальные письма диалога, если `id` — его первое (видимое) письмо.
    /// Свои письма не трогаются: их «архив» перенёс бы их из «Отправленных».
    func threadTail(ofHead id: String) -> [TimelineItem] {
        // Просмотр истории не даёт действию над письмом затрагивать соседние.
        guard !showsMailConversations else { return [] }
        guard relatedTarget == nil, !showsDashboard, !showsTodayQueue, groupThreads, let thread = listThreads.first(where: { $0.head.id == id }), thread.count > 1 else { return [] }
        let matchingIDs = Set(listItems.map(\.id))
        return thread.items.dropFirst().filter { letter in
            guard matchingIDs.contains(letter.id) else { return false }
            guard let info = letter.mail, !isMine(info.from) else { return false }
            return availability(of: .archive, for: letter).isEnabled
        }
    }

    /// Выделенное — в архив: письма, встречи и напоминания, что можно разобрать.
    func archiveSelection() {
        if showsMailConversations, !chatsByPerson {
            requestChatArchive(for: selectionItems)
            return
        }
        let items = selectionItems.filter { availability(of: .archive, for: $0).isEnabled }
        clearMultiSelection()
        // Проверка — на каждом шаге: письмо диалога могло уйти в архив вместе
        // с первым письмом, и второй раз о нём сообщать незачем.
        for item in items where availability(of: .archive, for: item).isEnabled { perform(.archive, on: item.id) }
        DebugLog.write("в архив пачкой: \(items.count)")
    }

    /// Письма из выделения (или выбранное) — в «Корзину» ящика.
    /// Не навсегда: вернуть можно из «Корзины» в любой почте.
    func trash(_ ids: [String]) {
        let letters = ids.compactMap(item).filter {
            $0.kind == .mail && !EmailFile.isFileItem($0.id) && chatMoves.destination($0.id) == nil
        }
        guard !letters.isEmpty else { return }
        let gone = Set(letters.map(\.id))
        let order = visibleListItems.map(\.id)
        let timeline = allMail.filter { gone.contains($0.id) }
        trashed.formUnion(gone)
        clearMultiSelection()
        let selected = selectedID.flatMap { gone.contains($0) ? $0 : nil }
        recompute()
        if let selected {
            selectNeighbour(of: selected, leaving: order, gone: gone)
            if self.selectedID == selected { self.selectedID = nil }
        }
        // На сервер — после секунд отмены: до тех пор ⌘Z просто покажет
        // письма снова, и в «Корзину» они не попадут вовсе.
        let key = "trash:\(UUID().uuidString)"
        registerUndo(String(localized: "В корзину"), notice: .trash, count: letters.count) {
            $0.untrash(key, letters: letters, timeline: timeline, select: selected)
        }
        deferToServer(key) { [weak self] in
            guard let self else { return }
            var failed: [String] = []
            var lastError: Error?
            for letter in letters {
                do {
                    try await mail.trash(letter.id)
                } catch {
                    failed.append(letter.id)
                    lastError = error
                }
            }
            DebugLog.write("в корзину: \(letters.count - failed.count) из \(letters.count)")
            if let lastError {
                trashed.subtract(failed)
                errorMessage = failed.count == 1
                    ? String(localized: "Письмо не удалось удалить: \(MailAccounts.describe(lastError))")
                    : String(localized: "Не удалось удалить писем: \(failed.count) — \(MailAccounts.describe(lastError))")
            }
            await reload()
            await reloadList()
        }
    }

    // MARK: - Отмена (⌘Z)

    /// Столько ждёт перенос письма на сервере (архив, корзина): в эти
    /// секунды ⌘Z или «Отменить» возвращает всё, и на сервере ничего не
    /// происходит. Дольше — письмо надолго застряло бы во Входящих Outlook.
    static let undoGrace: Duration = .seconds(10)

    /// Записать шаг в историю отмены окна. `action` сам возвращает как было;
    /// если он зовёт действия с отменой, они запишутся повтором (⇧⌘Z).
    /// `notice` — показать плашку «Отменить»: шаги одного нажатия (архив
    /// пачкой) — одна плашка со счётом.
    func registerUndo(_ name: String, notice kind: UndoNotice.Kind? = nil, count: Int = 1,
                      _ action: @escaping @MainActor (AppModel) -> Void) {
        undo.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.undoNotice = nil
                action(model)
            }
        }
        undo.setActionName(name)
        guard let kind, !undo.isUndoing, !undo.isRedoing else { return }
        // Открытая группа — то же нажатие: прибавить к плашке, а не заменить.
        if var notice = undoNotice, notice.kind == kind, undo.groupingLevel > 0, noticeGroupOpen {
            notice.count += count
            undoNotice = notice
            return
        }
        let notice = UndoNotice(kind: kind, count: count)
        undoNotice = notice
        noticeGroupOpen = true
        DispatchQueue.main.async { [weak self] in self?.noticeGroupOpen = false }
        Task { [weak self] in
            try? await Task.sleep(for: Self.undoGrace)
            if self?.undoNotice?.id == notice.id { self?.undoNotice = nil }
        }
    }

    /// «Отменить» на плашке — то же, что ⌘Z в главном окне.
    func undoFromNotice() {
        UndoMenuTarget.perform(redo: false, on: undo)
    }

    /// Отметки до действия — чтобы отмена вернула ровно их.
    private func snapshot(_ ids: [String]) -> [String: LocalState] {
        Dictionary(ids.map { ($0, states[$0] ?? LocalState()) }, uniquingKeysWith: { first, _ in first })
    }

    /// Вернуть отметки. Письмо, чей перенос в архив ещё ждёт, так и
    /// остаётся во Входящих; уже перенесённое — в «Архиве» на сервере,
    /// а здесь снова в работе, как после «Вернуть в работу».
    private func restore(_ before: [String: LocalState], select id: String?) {
        for (key, state) in before {
            if cancelServer("archive:\(key)") { archiving.remove(key) }
            mark(key) { $0 = state }
        }
        if let id, item(id) != nil { selectedID = id }
    }

    /// Отмена «В корзину»: пока письма не ушли на сервер — показать снова.
    private func untrash(_ key: String, letters: [TimelineItem], timeline: [TimelineItem], select id: String?) {
        guard cancelServer(key) else {
            errorMessage = String(localized: "Письма уже в «Корзине» на сервере — вернуть их можно из папки «Корзина».")
            return
        }
        trashed.subtract(letters.map(\.id))
        // `recompute` уже вычеркнул их из писем дня — вернуть.
        let known = Set(allMail.map(\.id))
        allMail += timeline.filter { !known.contains($0.id) }
        recompute()
        if let id { selectedID = id }
        DebugLog.write("в корзину: отменено, писем \(letters.count)")
    }

    /// Отмена переноса: встречу или напоминание — на прежнее время.
    /// У встречи с участниками — снова вопрос: им уйдёт ещё одно приглашение.
    private func moveBack(_ id: String, to date: Date) {
        guard let moved = item(id) else {
            errorMessage = String(localized: "Перенесённое не нашлось — верните его на место вручную.")
            return
        }
        if hasGuests(moved), availability(of: .reschedule, for: moved).isEnabled {
            pendingMove = PendingMove(item: moved, date: date)
        } else {
            reschedule(moved, to: date)
        }
    }

    /// Отложить работу с сервером на секунды отмены.
    private func deferToServer(_ key: String, _ run: @escaping @MainActor () async -> Void) {
        let task = Task { [weak self] in
            try? await Task.sleep(for: Self.undoGrace)
            guard !Task.isCancelled, let pending = self?.pendingServer.removeValue(forKey: key) else { return }
            await pending.run()
        }
        pendingServer[key] = (task, run)
    }

    /// `true` — перенос ещё не начинался и теперь не начнётся.
    private func cancelServer(_ key: String) -> Bool {
        guard let pending = pendingServer.removeValue(forKey: key) else { return false }
        pending.task.cancel()
        return true
    }

    var hasPendingServer: Bool { !pendingServer.isEmpty || !readWorkers.isEmpty || !chatMoveWorkers.isEmpty }

    /// Выход из программы: отложенное — на сервер сейчас, иначе письма
    /// вернулись бы во Входящие при следующем запуске.
    func flushServer() async {
        let all = pendingServer
        pendingServer = [:]
        for pending in all.values {
            pending.task.cancel()
            await pending.run()
        }
        undoNotice = nil
        for task in Array(chatMoveWorkers.values) { await task.value }
        for task in Array(readWorkers.values) { await task.value }
    }

    /// Что удалит ⌘⌫: выделенные письма или выбранное.
    var trashTargets: [String] {
        let ids = multiSelection.isEmpty ? [selectedID].compactMap { $0 } : Array(multiSelection)
        // Если кнопка в шапке недоступна, ⌫ тоже не должен удалять
        // письмо из Корзины или часть уже перемещаемой группы.
        guard draft == nil, ids.allSatisfy({ id in
            guard let letter = item(id), letter.kind == .mail, !isDraft(letter) else { return false }
            return !EmailFile.isFileItem(id) && chatFolder(for: letter)?.role != .trash && chatMoves.destination(id) == nil
        }) else { return [] }
        return ids
    }

    func isRead(_ item: TimelineItem) -> Bool {
        pendingReadFlags[item.id] ?? item.mail?.isRead ?? false
    }

    func beginLetterExposure(_ id: String) { manualReadSuppression.remove(id) }

    func toggleRead(_ item: TimelineItem) {
        manualReadSuppression.insert(item.id)
        requestRead(item, read: !isRead(item))
    }

    @Published private(set) var markingReadFolders: Set<String> = []

    private func isMarkingFolder(of item: TimelineItem) -> Bool {
        guard !markingReadFolders.isEmpty, let folder = chatFolder(for: item) else { return false }
        return markingReadFolders.contains(folder.id) || markingReadFolders.contains("all:\(folder.role.rawValue)")
    }

    func markAllRead(in folder: MailFolder) {
        guard markingReadFolders.insert(folder.id).inserted else { return }
        let source = mail
        let folderIDs = folder.id.hasPrefix("all:")
            ? Set(folders.filter { $0.accountName != nil && $0.role == folder.role }.map(\.id))
            : [folder.id]
        let combined = source is CombinedMailProvider
        func includes(_ item: TimelineItem) -> Bool {
            guard item.mail?.movedAway != true, let id = Self.chatFolderID(item, combined: combined) else { return false }
            return folderIDs.contains(id)
        }
        let workers = readWorkers.filter { id, _ in item(id).map(includes) == true }.values
        Task {
            defer { markingReadFolders.remove(folder.id) }
            for worker in workers { await worker.value }
            guard source === mail else { return }
            do {
                try await source.markAllRead(inFolder: folder.id)
                guard source === mail else { return }
                let ids = Set(byID.values.filter(includes).map(\.id))
                applyReadFlag(true, ids: ids)
            } catch {
                guard source === mail else { return }
                errorMessage = String(localized: "Не удалось прочитать все письма в папке: \(MailAccounts.describe(error))")
            }
            await mailChanged()
        }
    }

    /// Таймер принадлежит видимой области чтения: при смене письма SwiftUI
    /// отменяет задачу. Ручная отметка также отменяет автоматическую для этой области.
    func readAfterExposure(_ item: TimelineItem, key: MailReadExposure) async {
        guard key.mode != .manual, key.ready, !manualReadSuppression.contains(item.id) else { return }
        if key.mode == .delay {
            do { try await Task.sleep(for: .seconds(key.seconds)) } catch { return }
        }
        guard !Task.isCancelled, mailReadMode == key.mode, readDelaySeconds == key.seconds, !manualReadSuppression.contains(item.id) else { return }
        requestRead(self.item(item.id) ?? item, read: true)
    }

    private func requestRead(_ item: TimelineItem, read: Bool) {
        guard item.kind == .mail, !EmailFile.isFileItem(item.id), !chatMoves.needsSync(item.id),
              !isMarkingFolder(of: item), isRead(item) != read else { return }
        let id = item.id
        pendingReadFlags[id] = read
        guard readWorkers[id] == nil else { return }
        readWorkers[id] = Task {
            defer { readWorkers[id] = nil }
            while let desired = pendingReadFlags[id] {
                do {
                    try await mail.setRead(desired, itemID: id)
                    applyReadFlag(desired, id: id)
                } catch {
                    if pendingReadFlags[id] == desired {
                        pendingReadFlags[id] = nil
                        errorMessage = String(localized: "Не удалось изменить прочитанность: \(MailAccounts.describe(error))")
                        scheduleReadPublication()
                        return
                    }
                }
                if pendingReadFlags[id] == desired { pendingReadFlags[id] = nil }
                scheduleReadPublication()
            }
        }
    }

    private var readPublication: Task<Void, Never>?

    private func scheduleReadPublication() {
        guard readPublication == nil else { return }
        readPublication = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self else { return }
            self.readPublication = nil
            self.trunook.publishState()
            self.publishWidgets()
            await self.updateFolderList()
        }
    }

    private func applyReadFlag(_ read: Bool, id: String) {
        applyReadFlag(read, ids: [id])
    }

    private func applyReadFlag(_ read: Bool, ids: Set<String>) {
        func changed(_ item: TimelineItem) -> TimelineItem? {
            guard ids.contains(item.id), case .mail(var info) = item.detail, info.isRead != read else { return nil }
            info.isRead = read
            var result = item
            result.detail = .mail(info)
            return result
        }
        func updated(_ items: [TimelineItem]) -> [TimelineItem]? {
            var result: [TimelineItem]?
            for index in items.indices {
                guard let item = changed(items[index]) else { continue }
                if result == nil { result = items }
                result?[index] = item
            }
            return result
        }
        for id in ids {
            if let item = byID[id], let value = changed(item) { byID[id] = value }
            chatHistory?.setRead(read, id: id)
            if chatMoves.item(id) != nil { chatMoves.setRead(read, id: id) }
        }
        if let value = updated(allMail) { allMail = value }
        if let value = updated(dashboardInboxHistory) { dashboardInboxHistory = value }
        if let item = detachedDashboardItem, let value = changed(item) { detachedDashboardItem = value }
        if let value = updated(overdue) { overdue = value }
        if let value = updated(folderItems) { folderItems = value }
        if let value = updated(liveMatches) { liveMatches = value }
        if let searchResults, let value = updated(searchResults) { self.searchResults = value }
        if let value = updated(relatedResults) { relatedResults = value }
        if let value = updated(conversationSent) { conversationSent = value }
        if let chain = chatContext.chain, let value = updated(chain.letters) { chatContext.chain?.letters = value }
        for (key, items) in dashboardFolderItems {
            if let value = updated(items) { dashboardFolderItems[key] = value }
        }
        if let value = updated(weekItems) { weekItems = value }
        if let value = updated(monthItems) { monthItems = value }
        if let value = updated(dayItems) { dayItems = value }
        if let value = updated(unresolved) { unresolved = value }
    }

    /// В заметках и телефоне выбранного не видно — открытое извне
    /// (уведомление, Trunook, строка меню) показывается на домашней.
    /// Почта и календарь показывают выбранное справа сами.
    func revealSelection() {
        if let item = selectedItem { selectTimelineItem(item) }
        else if section == .notes || section == .phone { show(.home) }
    }

    /// Открыть элемент из уведомления: его день и его карточку (и ответ).
    func open(itemID: String, reply: Bool = false, prefill: String? = nil) {
        Task {
            if let item = item(itemID) { show(day: effectiveTime(of: item)) }
            await reload()
            if let item = item(itemID) { selectTimelineItem(item) }
            if reply, let item = item(itemID) { startReply(to: item, all: false, prefill: prefill) }
        }
    }

    /// «Ответить всем» или «Переслать» из превью письма в Trunook: день
    /// письма, его карточка и черновик.
    func openCompose(itemID: String, forward: Bool) {
        Task {
            if let item = item(itemID) { show(day: effectiveTime(of: item)) }
            await reload()
            guard let item = item(itemID) else { return }
            selectTimelineItem(item)
            if forward { startForward(of: item) } else { startReply(to: item, all: true) }
        }
    }

    /// Черновик пересылки: получателей вписывает человек.
    func startForward(of item: TimelineItem) {
        let id = item.id
        Task {
            let body = try? await mail.peekBody(of: id)
            guard selectedID == id else { return }
            var forward = ReplyBuilder.forward(item, body: body)
            forward?.accountID = senderAccount(for: item)
            draft = forward
            draftReplyTo = nil
            // Открыт ответ — окно письма заводится заново, уже пересылкой.
            draftSerial += 1
            DebugLog.write("пересылка: черновик, вложений \(forward?.attachments.count ?? 0)")
        }
    }

    func windowForward(_ item: TimelineItem, body: MailBody?) -> OutgoingMail? {
        var forward = ReplyBuilder.forward(item, body: body)
        forward?.accountID = senderAccount(for: item)
        return forward
    }

    /// «Напомнить через час» из превью: письмо откладывается, как переносом.
    private func snoozeFromNotification(_ id: String, for seconds: TimeInterval) {
        Task {
            if item(id) == nil { await reload() }
            guard let item = item(id) else { return }
            reschedule(item, to: now.addingTimeInterval(seconds))
            DebugLog.write("уведомления: письмо отложено на \(Int(seconds / 60)) мин")
        }
    }

    private func archiveFromNotification(_ id: String) {
        Task {
            if item(id) == nil { await reload() }
            perform(.archive, on: id)
            DebugLog.write("уведомления: письмо — в архив")
        }
    }

    /// Ответ, набранный прямо в уведомлении macOS: уходит сразу, с цитатой
    /// и подписью, как из окна ответа.
    func quickReply(to id: String, text: String) async {
        if item(id) == nil { await reload() }
        guard let letter = item(id) else {
            errorMessage = String(localized: "Письмо для ответа не найдено — возможно, его уже убрали")
            return
        }
        let quoted = try? await mail.peekBody(of: id)
        guard var reply = ReplyBuilder.reply(to: letter, body: quoted, all: false, ownAddresses: mail.ownAddresses) else { return }
        reply.accountID = senderAccount(for: letter)
        let signature = signatureForDraft(accountID: reply.accountID, isReply: true)
        reply.text = signature.isEmpty ? text : text + "\n\n" + signature
        do {
            try await mail.send(reply, replyingTo: id)
            sentMailChanged()
            mark(id) { $0.answeredAt = self.now }
            DebugLog.write("уведомления: быстрый ответ отправлен")
        } catch {
            errorMessage = String(localized: "Ответ не отправлен: \(MailAccounts.describe(error))")
            NSApp.activate()
        }
    }

    // MARK: - Навигация

    var isToday: Bool { calendar.isDate(day, inSameDayAs: now) }

    func show(day newDay: Date) {
        let start = calendar.startOfDay(for: newDay)
        guard start != day else { return }
        day = start
        if !calendar.isDate(start, equalTo: monthAnchor, toGranularity: .month) {
            monthAnchor = start
            Task { await loadBusyDays() }
        }
        Task { await reload() }
    }

    /// ⌘[ ⌘] и стрелки у даты: в неделе — на неделю.
    func shiftDay(_ offset: Int) {
        let step = showsWeek ? offset * 7 : offset
        if let target = calendar.date(byAdding: .day, value: step, to: day) { show(day: target) }
    }

    /// Сегодня на экране: этот день или неделя с ним.
    var showsToday: Bool {
        showsWeek ? weekDays.contains { calendar.isDate($0, inSameDayAs: now) } : isToday
    }

    /// Двойной щелчок по дню недели — этот день целиком.
    func openDay(_ date: Date) {
        timelineSpan = .day
        show(day: date)
    }

    /// «Сегодня» и ⌘T, когда сегодня уже на экране: шкала возвращается
    /// к красной линии. Раньше кнопка в этом случае гасла и казалась сломанной.
    @Published private(set) var nowScrollRequest = 0

    func showToday() {
        show(day: now)
        nowScrollRequest += 1
    }

    func shiftMonth(_ offset: Int) {
        guard let target = calendar.date(byAdding: .month, value: offset, to: monthAnchor) else { return }
        monthAnchor = target
        Task { await loadBusyDays() }
    }

    func zoom(by factor: Double) {
        setHourWidth(hourWidth * factor)
    }

    /// Масштаб руками — кнопками, клавишами или щипком.
    func setHourWidth(_ value: Double) {
        zoomedByHand = true
        hourWidth = max(TimelineScale.clampHourWidth(value), hourWidthFloor)
    }

    /// Шкала дня — под высоту таймлайна: видно `visibleHours` часов.
    /// Час по высоте — половина `hourWidth` (`VerticalTimelineView.hourHeight`).
    func fitTimeline(height: Double) {
        guard height > 0 else { return }
        timelineViewport = height
        guard !zoomedByHand else { return }
        let fitted = max(TimelineScale.clampHourWidth(height * 2 / Double(max(visibleHours, 1))), hourWidthFloor)
        if abs(fitted - hourWidth) > 0.5 { hourWidth = fitted }
    }

    /// Рабочие часы по порядку: конец позже начала.
    var workHours: ClosedRange<Int> {
        let start = min(max(workStart, 0), 23)
        return start...max(min(workEnd, 24), start + 1)
    }

    /// Дни с встречами за год — для обзора года; грузятся при его открытии.
    @Published private(set) var yearBusy: (year: Int, days: Set<Date>)?

    func loadYearBusy(_ year: Int) async {
        guard yearBusy?.year != year || calendar.component(.year, from: now) == year,
              let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let end = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else { return }
        let items = await calendarSource.items(from: start, to: end)
        guard !Task.isCancelled else { return }
        yearBusy = (year, Set(items.filter { $0.kind == .event }.map { calendar.startOfDay(for: $0.time) }))
    }

    private func loadBusyDays() async {
        guard let interval = calendar.dateInterval(of: .month, for: monthAnchor) else { return }
        let items = await calendarSource.items(from: interval.start, to: interval.end)
        busyDays = Set(items.filter { $0.kind == .event }.map { calendar.startOfDay(for: $0.time) })
    }

    // MARK: - Отладка

    /// Снять выбор — справа снова сводка дня. Начатое письмо не трогаем:
    /// смена выбора закрыла бы его.
    /// ⌘F — курсор в поиск по почте (поле в нижней панели следит за счётчиком).
    @Published private(set) var searchFocusRequest = 0
    private var consumedSearchFocusRequest = 0

    func focusSearch() {
        guard draft == nil else { return }
        if relatedTarget != nil { clearRelated() }
        // В открытом фильтре ищем по нему. Из остальных разделов — по почте,
        // без скрытого ограничения первым фильтром дашборда.
        let inDashboardList = showsDashboard && dashboardListOpen
        assistantOpen = false
        phoneOpen = false
        dayCalendarOpen = false
        showDayOverview()
        if !inDashboardList, section != .mail { show(.mail) }
        searchFocusRequest += 1
    }

    /// Поле может появиться после смены раздела, когда сигнал уже опубликован.
    func consumeSearchFocusRequest() -> Bool {
        guard consumedSearchFocusRequest != searchFocusRequest else { return false }
        consumedSearchFocusRequest = searchFocusRequest
        return true
    }

    func showDayOverview() {
        guard draft == nil, selectedID != nil || !multiSelection.isEmpty else { return }
        selectedID = nil
        multiSelection = []
    }

    /// Подготовить окно к снимку: выбрать элемент, открыть ответ.
    func applyDebugSelection() {
        if options.demo, let count = options.probeRows, (1...5000).contains(count) {
            folderItems = Demo.sampleFolder(rows: count, now: now)
            rebuildItemIndex()
        }
        if options.demo, let probe = options.keyProbe { KeyProbe.run(probe, model: self) }
        if options.demo, let preview = options.notesPreview {
            seedDemoNotes()
            let state = notesSectionState
            let folder = String(localized: "Проекты")
            switch preview {
            case "new", "new-template", "ai-title":
                state.browse(folder, model: self)
                if preview == "new-template" { noteFreeTemplate = "# {{title}}\n\n#example\n\n" }
                if preview == "ai-title" { noteAITitles = true }
                state.newNote(model: self)
            case "daily-template":
                noteDailyTemplate = "# {{date}}\n\n- [ ] " + String(localized: "Главное") + "\n#daily"
                state.choose(.day, model: self)
                let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
                state.open(noteKey(.day, for: tomorrow), model: self)
            default:
                state.browse(preview == "folder" || preview == "tags" ? folder : "", model: self)
                if let key = state.notes.first(where: { preview == "folder" || preview == "tags" ? state.parent(of: $0.key) == folder : state.parent(of: $0.key).isEmpty })?.key {
                    state.open(key, model: self)
                }
                if preview == "tags" { state.tag = "project" }
                if preview == "settings", !options.tour { SettingsWindow.show(model: self, tab: .notes) }
            }
        }
        if options.demo, let probe = options.clickProbe {
            let parts = probe.split(separator: ",").compactMap { Double($0) }
            // Третье число — через сколько секунд щёлкнуть (по умолчанию 2):
            // щелчок после шагов `--key-probe`. Четвёртое — число щелчков.
            if (2...4).contains(parts.count) {
                DispatchQueue.main.asyncAfter(deadline: .now() + (parts.count >= 3 ? parts[2] : 2)) {
                    // Снимок редактора или настроек должен проверять именно это окно.
                    guard let window = QuickPanel.current ?? CaptureCoordinator.shared?.window ?? EventEditorWindow.current ?? SettingsWindow.current
                            ?? self.notifier.popup.window ?? NSApp.keyWindow
                            ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
                          let height = window.contentView?.bounds.height else { return }
                    NSApp.activate(ignoringOtherApps: true)
                    window.makeKeyAndOrderFront(nil)
                    let point = NSPoint(x: parts[0], y: height - parts[1])
                    DebugLog.write("проба щелчка: до щелчка выбрано \(self.selectedItem.map { "\($0.kind)" } ?? "ничего"), строк в списке \(self.listItems.count)")
                    func click(_ count: Int) {
                        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1) else { return }
                            NSApp.postEvent(event, atStart: false)
                        }
                    }
                    click(1)
                    if parts.count == 4, parts[3] == 2 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { click(2) }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        DebugLog.write("проба щелчка в \(Int(parts[0])),\(Int(parts[1])): выбрано \(self.selectedItem.map { "\($0.kind)" } ?? "ничего")")
                        if LetterWindow.current != nil { DebugLog.write("проба щелчка: письмо в отдельном окне") }
                    }
                }
            }
        }
        if options.demo, let probe = options.dragProbe {
            let parts = probe.split(separator: ",").compactMap { Double($0) }
            if parts.count == 2 || parts.count == 4 {
                // Как у пробы клавиш: копия из оболочки не впереди, а неактивное
                // окно первый щелчок тратит на то, чтобы стать активным.
                if !options.dragProbeInactive {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        NSApp.activate(ignoringOtherApps: true)
                        NSApp.windows.first { $0.isVisible && $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
                          let height = window.contentView?.bounds.height else { return }
                    let start = NSPoint(x: parts[0], y: height - parts[1])
                    let end = parts.count == 4 ? NSPoint(x: parts[2], y: height - parts[3]) : NSPoint(x: start.x + 72, y: start.y + 48)
                    func send(_ type: NSEvent.EventType, _ point: NSPoint) {
                        guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
                        DebugLog.write("проба: \(type.rawValue) в \(Int(point.x)),\(Int(point.y))")
                        // В очередь, а не `sendEvent`: вложенный цикл слежения
                        // таблицы берёт события из очереди.
                        NSApp.postEvent(event, atStart: false)
                    }
                    send(.mouseMoved, start)
                    send(.leftMouseDown, start)
                    for step in 1...12 {
                        let fraction = Double(step) / 12
                        send(.leftMouseDragged, NSPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction))
                    }
                    send(.leftMouseUp, end)
                }
            }
        }
        // Колёсико — прямо виду под точкой: так видно, кому достаётся
        // прокрутка (описание встречи отдаёт её панели).
        if options.demo, let probe = options.scrollProbe {
            let parts = probe.split(separator: ",").compactMap { Double($0) }
            if parts.count == 3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
                          let content = window.contentView,
                          let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                              wheel1: Int32(parts[2]), wheel2: 0, wheel3: 0),
                          let event = NSEvent(cgEvent: wheel) else { return }
                    let target = content.hitTest(NSPoint(x: parts[0], y: content.bounds.height - parts[1]))
                    DebugLog.write("проба прокрутки: \(target.map { String(describing: type(of: $0)) } ?? "мимо")")
                    target?.scrollWheel(with: event)
                }
            }
        }
        if options.demo, options.shift != 0 {
            for _ in 0..<abs(options.shift) { shiftDay(options.shift > 0 ? 1 : -1) }
        }
        // `--drop-preview allday` — тащат встречу: полосы «на весь день» подсвечены.
        if options.dropPreview == "allday" {
            dragging = dayItems.first { $0.kind == .event && !$0.isAllDay }
        }
        if let list = options.list { show(list: .folder(list)) }
        if let scope = options.searchScope { searchScope = scope }
        if let search = options.search { searchText = search }
        switch options.new {
        case "mail":
            startNewMail(to: [Demo.people[0]], text: options.reviewSample.map(Demo.reviewDraft(for:)) ?? "")
            if options.demo, options.snapshotPath != nil, options.rewriteSample != nil || options.subjectSample {
                draft?.text = Demo.writingSample(for: options.rewriteSample)
            }
            // `--new mail --attach` — с вложениями, для снимка плиток над текстом.
            if options.attach { draft?.attachments = LaunchOptions.demoAttachments }
        case "event": startNewEvent(attendees: Array(Demo.people[0...2]))
        case "meeting": startNewEvent()
        case "reminder": startNewReminder()
        default: break
        }
        if let count = options.multi {
            let list = visibleListItems
            if list.count > 1 {
                selectedID = list[0].id
                click(list[min(count, list.count) - 1], extend: true, toggle: false)
            }
        }
        guard let kind = options.select else { return }
        // С поиском — первое найденное: так выбирается нужное письмо.
        if options.search != nil, let found = listItems.first(where: { $0.kind == kind }) {
            selectedID = found.id
            return
        }
        let candidates = dayItems.filter { $0.kind == kind && !$0.isAllDay }
            .sorted { $0.time < $1.time }
        guard let target = candidates.first(where: { !status(of: $0).isDone }) ?? candidates.first else { return }
        selectedID = target.id
        if options.reply, !options.letter {
            startReply(to: target, all: true, prefill: options.reviewSample.map(Demo.reviewDraft(for:)) ?? options.prefill)
        }
        if options.edit { startEditing(target) }
        // `--drop-preview confirm:15:30` — вопрос перед переносом встречи
        // с участниками: первая такая, которую можно переносить.
        if let text = options.dropPreview, text.hasPrefix("confirm:"),
           let time = debugTime(String(text.dropFirst(8)), on: day),
           let movable = dayItems.first(where: { hasGuests($0) && availability(of: .reschedule, for: $0).isEnabled }) {
            selectedID = movable.id
            dropItem(movable.id, at: time)
        }
    }
}

enum CaptureAction {
    case reminder(ReminderDraft)
    case event(EventDraft, linkConsent: Bool?, openEditor: Bool)
    case mail(OutgoingMail)
    case note(title: String, text: String, folder: String, open: Bool)
}

/// Что открыто в редакторе встречи.
struct EventEditorRequest: Identifiable {
    enum Kind: Hashable { case meeting, reminder }

    let id = UUID()
    var draft: EventDraft
    /// Изменяемая встреча; `nil` — новая.
    var editing: TimelineItem?
    /// Что создаётся. У нового можно переключить — тема и описание остаются.
    var kind: Kind = .meeting
    /// Список для напоминания.
    var reminderListID: String?
    /// При уточнении предложения ассистента не назначаем время по умолчанию.
    var reminderHasDue = true
    var reminderHasTime = true
    /// Пришли из панели захвата. Запрос хранит согласие с режимом на момент показа.
    var capture: CaptureLinkConsent?
}
