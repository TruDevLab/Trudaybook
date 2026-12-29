import AppKit
import UserNotifications
import TrudaybookCore

/// Каналы уведомлений о новых письмах и их настройки.
@MainActor
final class MailNotifier: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published var isEnabled: Bool {
        didSet {
            save(isEnabled, "notifyEnabled")
            if isEnabled {
                if !hasDestination { toPopup = true }
            } else {
                popup.close()
            }
        }
    }
    @Published var toPopup: Bool {
        didSet {
            save(toPopup, "notifyPopup")
            if !toPopup { popup.close() }
            disableWithoutDestination()
        }
    }
    @Published var toMac: Bool {
        didSet {
            save(toMac, "notifyMac")
            disableWithoutDestination()
        }
    }
    @Published var toTrunook: Bool {
        didSet {
            save(toTrunook, "notifyTrunook")
            disableWithoutDestination()
        }
    }
    /// Отправитель и тема в тексте. Выключено — просто «Новое письмо».
    @Published var showPreview: Bool {
        didSet {
            save(showPreview, "notifyPreview")
            if !showPreview { popup.close() }
        }
    }
    @Published var playSound: Bool { didSet { save(playSound, "notifySound") } }
    /// Кнопки «Открыть в Trudaybook» и «Показать превью» на плашке Trunook.
    /// Прежде были «Ответить» и «В архив» — решение о письме, которого
    /// человек ещё не видел.
    @Published var trunookButtons: Bool { didSet { save(trunookButtons, "notifyTrunookButtons") } }
    /// Разрешение macOS: `nil` — ещё не узнавали.
    @Published private(set) var macStatus: UNAuthorizationStatus?

    /// Щелчок по уведомлению — открыть письмо.
    var onOpen: ((String) -> Void)?
    /// «Ответить» с текстом прямо в уведомлении macOS — отправить сразу.
    var onQuickReply: ((String, String) -> Void)?
    /// «Ответить» без текста (плашка Trunook) — открыть ответ в окне.
    var onReplyInApp: ((String) -> Void)?
    var onArchive: ((String) -> Void)?
    /// Текст письма для превью в вырезе Trunook — начало тела письма.
    var loadText: ((String) async -> String?)?
    /// Быстрые действия превью в Trunook: ответить всем, переслать,
    /// напомнить через час (архив — `onArchive`).
    var onReplyAll: ((String) -> Void)?
    var onForward: ((String) -> Void)?
    var onSnooze: ((String, TimeInterval) -> Void)?
    /// В тестовом режиме настройки не записываются.
    var persists = true
    let popup = MailAlertWindow()

    private let defaults = UserDefaults.standard
    private var hasDestination: Bool { toPopup || toMac || toTrunook }

    override init() {
        let defaults = UserDefaults.standard
        func flag(_ key: String, _ fallback: Bool) -> Bool {
            defaults.object(forKey: key) == nil ? fallback : defaults.bool(forKey: key)
        }
        let enabled = flag("notifyEnabled", true)
        let mac = flag("notifyMac", false)
        let trunook = flag("notifyTrunook", false)
        isEnabled = enabled
        toMac = mac
        toTrunook = trunook
        // Раньше в настройках можно было оставить уведомления без канала.
        toPopup = flag("notifyPopup", true) || (enabled && !mac && !trunook)
        showPreview = flag("notifyPreview", true)
        playSound = flag("notifySound", true)
        trunookButtons = flag("notifyTrunookButtons", true)
        super.init()
    }

    private func save(_ value: Bool, _ key: String) {
        if persists { defaults.set(value, forKey: key) }
    }

    private func disableWithoutDestination() {
        if isEnabled && !hasDestination { isEnabled = false }
    }

    /// Центр уведомлений есть только у приложения с бандлом — в тестах его нет.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }

    func activate() {
        center?.delegate = self
        // Кнопки под уведомлением о письме. «Ответить» — с полем ввода:
        // короткий ответ уходит, не открывая окна.
        let reply = UNTextInputNotificationAction(identifier: "reply", title: String(localized: "Ответить"), options: [],
                                                  textInputButtonTitle: String(localized: "Отправить"), textInputPlaceholder: String(localized: "Ответ"))
        let archive = UNNotificationAction(identifier: "archive", title: String(localized: "В архив"), options: [])
        center?.setNotificationCategories([
            UNNotificationCategory(identifier: "mail", actions: [reply, archive], intentIdentifiers: []),
        ])
        Task { await refreshMacStatus() }
    }

    func refreshMacStatus() async {
        guard let center else { return }
        macStatus = await center.notificationSettings().authorizationStatus
    }

    /// Спросить разрешение macOS — когда уведомления включают в настройках.
    func requestMacPermission() async {
        guard let center else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        await refreshMacStatus()
    }

    // MARK: - Trunook

    static var trunookURL: URL? { TrunookLink.appURL }
    static var trunookDownload: URL { TrunookLink.download }
    static var trunookAcceptsNotices: Bool { TrunookLink.acceptsNotices }

    // MARK: - Письма

    /// Сообщить о новых письмах. Больше трёх сразу — одним уведомлением.
    /// `ownPlaque` — письма, о которых вырез Trunook узнает своей плашкой
    /// (приглашения с «Принять»), — в него второй раз не шлём.
    func notify(_ letters: [TimelineItem], ownPlaque: Set<String> = [], account: (TimelineItem) -> String?) {
        guard isEnabled, !letters.isEmpty else { return }
        let newest = letters.sorted { $0.time > $1.time }
        let notices = newest.prefix(3).map { letter in
            let sender = letter.mail?.from.display ?? String(localized: "Новое письмо")
            return MailAlertWindow.Notice(title: showPreview ? sender : String(localized: "Новое письмо"),
                                          subtitle: account(letter), body: showPreview ? letter.title : "", itemID: letter.id)
        }
        let primary = newest.count == 1 ? notices[0] : summary(of: newest)
        let shown = showPopup(primary)
        let soundInMac = playSound && !shown
        if newest.count > 3 {
            deliver(id: "batch-\(UUID().uuidString)", notice: primary, soundInMac: soundInMac)
            return
        }
        for (index, notice) in notices.enumerated() {
            let letter = newest[index]
            deliver(id: letter.id, notice: notice, soundInMac: soundInMac && index == 0,
                    skipTrunook: ownPlaque.contains(letter.id), letter: showPreview ? letter : nil)
        }
    }

    private func summary(of newest: [TimelineItem]) -> MailAlertWindow.Notice {
        let senders = Array(NSOrderedSet(array: newest.compactMap { $0.mail?.from.display })) as? [String] ?? []
        let count = newest.count
        let title = String(localized: "\(count) \(RecurrenceRule.plural(count, String(localized: "новое письмо"), String(localized: "новых письма"), String(localized: "новых писем")))")
        let body = showPreview ? String(localized: "От: ") + senders.prefix(3).joined(separator: ", ") + (senders.count > 3 ? "…" : "") : ""
        return MailAlertWindow.Notice(title: title, subtitle: nil, body: body, itemID: newest.first?.id)
    }

    /// Пока в Trunook шёл фокус, уведомления ждали, — теперь одно общее.
    func notifyAfterFocus(_ letters: [TimelineItem], important: Int) {
        guard isEnabled, !letters.isEmpty else { return }
        let count = letters.count
        let title = String(localized: "Пока вы работали — \(count) \(RecurrenceRule.plural(count, String(localized: "письмо"), String(localized: "письма"), String(localized: "писем")))")
        let body = important > 0 ? String(localized: "Важных: \(important)") : ""
        let newest = letters.max { $0.time < $1.time }
        let notice = MailAlertWindow.Notice(title: title, subtitle: nil, body: body, itemID: newest?.id)
        let shown = showPopup(notice)
        deliver(id: "batch-focus-\(UUID().uuidString)", notice: notice, soundInMac: playSound && !shown)
    }

    /// Пробное уведомление — из настроек, чтобы увидеть, как выглядит.
    func sendTest() {
        let title = showPreview ? String(localized: "Анна Смирнова") : String(localized: "Новое письмо")
        let body = showPreview ? String(localized: "Так будет выглядеть уведомление о новом письме") : ""
        let notice = MailAlertWindow.Notice(title: title, subtitle: nil, body: body, itemID: nil)
        let shown = showPopup(notice)
        deliver(id: "test-\(UUID().uuidString)", notice: notice, soundInMac: playSound && !shown)
    }

    private func showPopup(_ notice: MailAlertWindow.Notice) -> Bool {
        guard toPopup else { return false }
        return popup.show(notice, shouldPlaySound: { [weak self] in self?.playSound == true }) { [weak self] itemID in
            LetterWindow.showMainWindow()
            self?.onOpen?(itemID)
        }
    }

    private func deliver(id: String, notice: MailAlertWindow.Notice, soundInMac: Bool,
                         skipTrunook: Bool = false, letter: TimelineItem? = nil) {
        let (title, subtitle, body, itemID) = (notice.title, notice.subtitle, notice.body, notice.itemID)
        if toTrunook, !skipTrunook {
            let text = body.isEmpty ? title : "\(title): \(body)"
            let source = subtitle ?? String(localized: "Почта")
            if trunookButtons, let itemID, !id.hasPrefix("batch"), !id.hasPrefix("test") {
                // Решать, отвечать ли и в архив ли, можно только прочитав
                // письмо: на плашке — открыть его здесь или прочитать
                // превью прямо в вырезе. Превью — только когда разрешено
                // показывать отправителя и тему.
                var buttons: [TrunookLink.Button] = [
                    .init(id: "open", title: String(localized: "Открыть в Trudaybook"), positive: true, icon: "open", opens: true),
                ]
                // Под текстом превью — быстрые действия: решать их можно,
                // уже прочитав письмо.
                let quick: [TrunookLink.Button] = [
                    .init(id: "replyAll", title: String(localized: "Ответить всем"), icon: "replyAll", opens: true),
                    .init(id: "archive", title: String(localized: "В архив"), icon: "archive"),
                    .init(id: "forward", title: String(localized: "Переслать"), icon: "forward", opens: true),
                    .init(id: "snooze1h", title: String(localized: "Через 1 час"), icon: "snooze"),
                ]
                if showPreview, letter != nil {
                    buttons.append(.init(id: "preview", title: String(localized: "Показать превью"), icon: "eye"))
                }
                let handler: (String) -> Void = { [weak self] answer in
                    switch answer {
                    // «preview» приходит от прежнего Trunook, который превью
                    // показывать не умеет, — тогда письмо открывается здесь.
                    case "open", "preview":
                        NSApp.activate()
                        self?.onOpen?(itemID)
                    case "replyAll":
                        NSApp.activate()
                        self?.onReplyAll?(itemID)
                    case "forward":
                        NSApp.activate()
                        self?.onForward?(itemID)
                    case "archive":
                        self?.onArchive?(itemID)
                    case "snooze1h":
                        self?.onSnooze?(itemID, 3600)
                    default:
                        break
                    }
                }
                guard showPreview, let letter else {
                    TrunookLink.shared.send(source: source, title: text, buttons: buttons, onAnswer: handler)
                    return deliverMac(id: id, notice: notice, sound: soundInMac)
                }
                // Текст письма — тело с сервера, но не дольше трёх секунд:
                // плашка о новом письме не должна опаздывать. Не успело —
                // начало письма из списка.
                Task { [weak self] in
                    let loaded = await self?.previewText(of: itemID)
                    let preview = Self.preview(of: letter, text: loaded)
                    TrunookLink.shared.send(source: source, title: text, buttons: buttons, preview: preview,
                                            previewActions: quick, onAnswer: handler)
                }
            } else {
                TrunookLink.shared.send(source: source, title: text)
            }
        }
        deliverMac(id: id, notice: notice, sound: soundInMac)
    }

    /// Начало тела письма, не дольше трёх секунд.
    private func previewText(of itemID: String) async -> String? {
        guard let loadText else { return nil }
        return await withTaskGroup(of: String?.self) { group in
            group.addTask { await loadText(itemID) }
            group.addTask {
                try? await Task.sleep(for: .seconds(3))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Поле `preview` плашки: от кого, тема, текст, когда пришло.
    static func preview(of letter: TimelineItem, text: String?) -> [String: String] {
        let date = DateFormatter()
        date.dateStyle = .short
        date.timeStyle = .short
        date.doesRelativeDateFormatting = true
        let body = (text?.isEmpty == false ? text : letter.mail?.snippet) ?? ""
        return [
            "from": letter.mail?.from.formatted ?? "",
            "subject": letter.title,
            "text": String(body.prefix(3000)),
            "date": date.string(from: letter.time),
        ]
    }

    /// Текст тела для превью: абзацы сохраняются, пустые строки — не больше
    /// одной подряд.
    static func previewText(_ body: MailBody) -> String {
        let text = body.plainText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: #"[ \t]+\n"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(text.prefix(3000))
    }

    private func deliverMac(id: String, notice: MailAlertWindow.Notice, sound: Bool) {
        guard toMac, let center else { return }
        let content = UNMutableNotificationContent()
        content.title = notice.title
        if let subtitle = notice.subtitle { content.subtitle = subtitle }
        content.body = notice.body
        content.threadIdentifier = "mail"
        if sound { content.sound = AlertSound.mail.macNotification }
        if let itemID = notice.itemID {
            content.categoryIdentifier = "mail"
            content.userInfo = ["itemID": itemID]
        }
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { error in
            if let error { DebugLog.write("уведомления: macOS не принял — \(error.localizedDescription)") }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Показывать и тогда, когда Trudaybook на переднем плане: письмо пришло,
    /// а окно смотрит на другой день.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        let options: UNNotificationPresentationOptions = [.banner, .list]
        return notification.request.content.sound == nil ? options : options.union(.sound)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let itemID = response.notification.request.content.userInfo["itemID"] as? String
        let action = response.actionIdentifier
        let typed = (response as? UNTextInputNotificationResponse)?.userText
        await MainActor.run {
            guard let itemID else { return NSApp.activate() }
            switch action {
            case "reply":
                let text = typed?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if text.isEmpty {
                    NSApp.activate()
                    self.onReplyInApp?(itemID)
                } else {
                    self.onQuickReply?(itemID, text)
                }
            case "archive":
                self.onArchive?(itemID)
            default:
                NSApp.activate()
                self.onOpen?(itemID)
            }
        }
    }
}
