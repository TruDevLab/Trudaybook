import SwiftUI
import AppKit
import Combine
import TrudaybookCore

/// Точка входа на AppKit, а не на `SwiftUI.App`.
///
/// Со сборкой без Xcode сцена `WindowGroup` не создаёт ни одного окна:
/// приложение запускается и молча ждёт событий (проверено журналом —
/// `NSApp.windows` пуст и через три секунды). Trunook по той же причине
/// держит окна в `NSHostingView`. Здесь так же: окно и меню собираются
/// руками, а всё содержимое — SwiftUI.
@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var keyMonitor: Any?
    private var model: AppModel?
    private var menuBar: MenuBarCalendar?
    private var hotKey: MeetingHotKey?
    private var captureSources: CaptureSources?
    private var mailMCP: MailMCPBridge?
    private var pendingURLs: [URL] = []

    static func main() {
        if let mode = CommandLine.arguments.dropFirst().first, mode == "--mcp" || mode == "--mail-mcp" {
            MailMCPSocket.runClient(demo: CommandLine.arguments.dropFirst(2).first == "--demo")
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        var options = LaunchOptions.parse(CommandLine.arguments)
        // Службу запускает macOS, аргументы процесса задать нельзя. Только
        // отдельная проверочная копия использует тестовые данные без --demo.
        if CaptureSources.testingService {
            options = LaunchOptions.parse(["Trudaybook", "--demo", "--now", "2026-09-23 10:15"])
        }
        let model = AppModel(options: options)
        self.model = model
        if model.options.demo, let appearance = model.options.appearance {
            NSApp.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        }
        let capture = CaptureCoordinator(model: model)
        CaptureCoordinator.shared = capture
        let sources = CaptureSources(model: model)
        captureSources = sources
        if model.options.demo && model.options.captureSample == "cold" {
            capture.showSample("interval", sources: sources)
        }
        let captureItem = ClosureItem(CaptureSources.menuTitle, key: "", enabled: { TourWindow.keyModel == nil }) {
            [weak sources] in sources?.captureSelection()
        }
        NSApp.mainMenu = MainMenu.build(model: model, captureItem: captureItem)
        sources.connect(to: captureItem)
        // AppKit дописывает свои пункты при первом показе меню — проверять после.
        DispatchQueue.main.async { ShortcutsWindow.logDuplicates() }

        let window = MainWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1480, height: 920),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Trudaybook"
        // Без полосы заголовка: окно одного цвета сверху донизу, панель
        // действий — на месте заголовка, кнопки окна — в её левом краю.
        // Пустая панель инструментов делает заголовок выше (52 вместо 28),
        // и кнопки окна встают по центру панели действий.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.toolbar = NSToolbar(identifier: "TrudaybookMain")
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        // Дашборд переносит карточки; ограничения остальных разделов — в MainView.
        window.minSize = NSSize(width: 720, height: 640)
        // Нажатие в неактивном окне — сразу и нажатие: письмо или встречу из
        // фонового окна иначе удавалось выбрать или утащить только со второго раза.
        let hosting = NSHostingView(rootView: MainView().environmentObject(model).allowsWindowActivationEvents(true).glassControls())
        // Размером управляет окно. Иначе при каждой смене содержимого AppKit
        // дополнительно запрашивает у всего дерева минимальный и идеальный размеры.
        hosting.sizingOptions = []
        window.contentView = hosting
        window.center()
        window.setFrameAutosaveName("TrudaybookMain")
        if let size = model.options.windowSize { window.setContentSize(size) }
        window.isReleasedWhenClosed = false
        self.window = window
        // Запуск из Служб не должен перекрывать исходное окно. Файлы и ссылки
        // поднимут главное окно сами, в том числе из очереди раннего запуска.
        let ordinaryLaunch = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool ?? true
        let showMain = (model.options.demo && !CaptureSources.testingService) || ordinaryLaunch || !pendingURLs.isEmpty
        if showMain && !capture.receivedService {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
        #if DEBUG
        if CaptureSources.testingService {
            Task {
                try? await Task.sleep(for: .seconds(4))
                let result = capture.receivedService && capture.window?.isVisible == true && !window.isVisible
                    ? "ok" : "service=\(capture.receivedService) panel=\(capture.window?.isVisible == true) main=\(window.isVisible)"
                let directory = Bundle.main.bundleURL.deletingLastPathComponent()
                try? result.write(to: directory.appendingPathComponent("service-result.txt"), atomically: true, encoding: .utf8)
                NSApp.terminate(nil)
            }
        }
        #endif
        let bridge = MailMCPBridge(model: model, window: window)
        mailMCP = bridge
        do { try bridge.start() } catch { DebugLog.write("MCP: локальный сокет недоступен") }
        EventEditorWindow.attach(model: model) { [weak self] in self?.window }
        // Значок в строке меню — у настоящего приложения; в тестовом режиме
        // только для снимка (`--menubar`), чтобы копии не плодили значков.
        if !model.options.demo || model.options.menubar { menuBar = MenuBarCalendar(model: model) }
        // ⌘Z в главном окне — архив, корзина, перенос (`AppModel.undo`).
        UndoMenuTarget.shared.history = { [weak self, weak model] window in
            window === self?.window ? model?.undo : nil
        }
        // ⌘F вне документа — в поиск по видимому списку.
        FindMenuTarget.shared.focusSearch = { [weak self, weak model] window in
            if window === ShortcutsWindow.current {
                NotificationCenter.default.post(name: ShortcutsWindow.focusSearch, object: window)
                return true
            }
            if window === SettingsWindow.current {
                NotificationCenter.default.post(name: SettingsWindow.focusSearch, object: window)
                return true
            }
            guard window === self?.window, let model else { return false }
            if model.section == .notes {
                model.assistantOpen = false
                model.dayCalendarOpen = false
                model.notesSectionState.searchFocusRequest += 1
                return true
            }
            model.focusSearch()
            return true
        }
        // Сочетание для всей системы — только у настоящего приложения: копия
        // для снимков перехватила бы его у установленного.
        if !model.options.demo {
            let hotKey = MeetingHotKey(model: model) { [weak self] in
                self?.menuBar?.show()
            }
            self.hotKey = hotKey
            MainMenu.joinMeeting = { hotKey.join() }
        }
        // Стрелки — к соседнему письму (см. `KeyNavigation`). Монитор зовётся
        // на главном потоке; событие дальше него не уходит.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            nonisolated(unsafe) let incoming = event
            let handled = MainActor.assumeIsolated { () -> Bool in
                KeyboardInteraction.shared.observe(incoming)
                guard incoming.type == .keyDown, let self, let model = self.model else { return false }
                // Esc должен закрыть видимую подсказку раньше кнопки «Отмена» письма.
                if let field = incoming.window?.firstResponder as? PastingTextView,
                   field.handleCompletionKey(incoming) { return true }
                if self.captureSources?.handleLocalKey(incoming) == true { return true }
                if let palette = QuickPanel.current, incoming.window === palette {
                    return palette.handle(incoming)
                }
                if NoteFormatting.handle(incoming) { return true }
                // В окне обучения — его тестовые данные.
                if let tour = TourWindow.active, incoming.window === tour.window {
                    return KeyNavigation.handle(incoming, window: tour.window, model: tour.model)
                }
                return KeyNavigation.handle(incoming, window: self.window, model: model)
            }
            return handled ? nil : event
        }

        DebugLog.write("запуск: демо=\(model.options.demo)")
        // Обновления — у настоящего приложения; в тестовом режиме только
        // по `--update-probe`, чтобы снимки не ходили в сеть.
        if !model.options.demo || model.options.updateProbe { model.updates.start() }
        // Проба — как по кнопке: мимо суточного срока.
        if model.options.updateProbe { model.updates.check(manual: true) }
        if let version = model.options.updatePreview { model.updates.preview(version: version) }
        Task {
            await model.start()
            if model.options.demo, model.options.snapshotPath != nil,
               Bundle.main.bundleIdentifier == "com.trudaybook.Trudaybook.demo" {
                let arguments = CommandLine.arguments
                if let flag = arguments.firstIndex(of: "--builtin-import"), flag + 1 < arguments.count {
                    await model.ai.probeImport(URL(fileURLWithPath: arguments[flag + 1]))
                }
                if arguments.contains("--builtin-probe") { await model.ai.probeBuiltin() }
            }
            if model.options.demo, CommandLine.arguments.contains("--demo-mail-mcp") { model.setMailMCPAccount(model.mailMCPBoxes.first?.accountID) }
            if model.options.demo, CommandLine.arguments.contains("--demo-calendar-mcp") { model.calendarMCPEnabled = true }
            if !pendingURLs.isEmpty {
                model.open(urls: pendingURLs)
                pendingURLs = []
            }
            if let path = model.options.openFile { model.open(urls: [URL(fileURLWithPath: path)]) }
            // Обучение — при первом запуске; пропустить можно, повторить — из настроек.
            if showMain, !capture.receivedService, !model.options.demo, !UserDefaults.standard.bool(forKey: TourWindow.shownKey) {
                TourWindow.show(main: model)
            }
            if model.options.demo, let sample = model.options.captureSample, sample != "cold" {
                capture.showSample(sample, sources: sources)
            }
            DebugLog.write("данные: на дне \(model.dayItems.count), не разобрано \(model.unresolved.count)")
            if model.options.labelMail { model.labelUnresolved(manual: true) }
            if model.options.dragProbe != nil || model.options.clickProbe != nil || model.options.keyProbe != nil,
               model.options.snapshotPath == nil, !model.options.resizeProbe, !model.options.interactionProbe {
                model.applyDebugSelection()
            }
            if model.options.assistant { model.assistantOpen = true }
            if model.options.phone { model.phoneOpen = true }
            if model.options.dayCalendar { model.dayCalendarOpen = true }
            if model.options.phoneCall { model.phone.simulateActive() }
            if model.options.incomingCall { model.phone.simulateIncoming() }
            if let mode = model.options.meetingAlertPreview { model.meetingAlerts.preview(mode, model: model) }
            if let mode = model.options.mailAlertPreview { model.previewMailAlert(mode) }
            if model.options.missed > 0 { model.phone.simulateMissed(model.options.missed) }
            if let question = model.options.ask { model.assistant.send(question) }
            if model.options.demo, model.options.interactionProbe {
                model.applyDebugSelection()
                await ResizeProbe.interactions(window, model: model)
                NSApp.terminate(nil)
                return
            }
            if model.options.demo, model.options.resizeProbe {
                model.applyDebugSelection()
                await ResizeProbe.run(window)
                NSApp.terminate(nil)
                return
            }
            if model.options.demo, model.options.mailSwitchProbe {
                await ResizeProbe.switchMail(window, model: model)
                NSApp.terminate(nil)
                return
            }
            if let path = model.options.snapshotPath {
                model.applyDebugSelection()
                if let step = model.options.tourStep { TourWindow.show(main: model, step: step) }
                if model.options.demo, model.showsMailConversations, model.options.select == .mail,
                   model.options.new == nil, !model.options.reply,
                   model.options.conversationMessage != nil || model.options.attach,
                   let item = model.selectedItem, item.kind == .mail, let draft = model.conversationDraft(for: item) {
                    if let message = model.options.conversationMessage { draft.richText = NoteRichText.plain(message) }
                    if model.options.attach { draft.files = LaunchOptions.demoAttachments }
                }
                if model.options.demo, model.options.dashboardPreview == "related", let item = model.selectedItem {
                    model.findRelated(to: item)
                }
                if let tab = model.options.settings {
                    if model.options.demo && tab == "capture-access" {
                        sources.hotKeyEnabled = true
                        sources.readSelection = true
                    }
                    let name = tab == "capture-access" ? "capture" : tab.replacingOccurrences(of: "-bottom", with: "")
                    SettingsWindow.show(model: model, tab: SettingsWindow.Tab(rawValue: name) ?? .mail)
                }
                // Дать окну дорисоваться и выполнить всю заданную пробу клавиш.
                let keySteps = model.options.keyProbe?.split(separator: ",").count ?? 0
                let snapshotDelay = keySteps > 0 ? max(2.5, 2.6 + Double(keySteps - 1) * 0.6) : 2.5
                try? await Task.sleep(for: .seconds(snapshotDelay))
                // Снимку нужен уже вставленный текст, даже у медленной модели.
                if model.options.summary || model.options.labelMail || model.options.ask != nil || model.options.tile != nil || capture.isWriting || model.demoWritingBusy {
                    let deadline = Date().addingTimeInterval(300)
                    while Date() < deadline {
                        let summaryBusy = model.options.summary
                            && model.selectedID.map { model.summaries[$0] == .loading } == true
                        var labelBusy = false
                        if case .running = model.labeling { labelBusy = true }
                        if !summaryBusy && !labelBusy && !model.assistant.busy && !capture.isWriting && !model.demoWritingBusy { break }
                        try? await Task.sleep(for: .seconds(1))
                    }
                    try? await Task.sleep(for: .seconds(0.5))
                }
                if let period = model.options.note {
                    await Self.prepareNoteWindow(model: model, period: period)
                }
                if model.options.letter, let item = model.selectedItem {
                    LetterWindow.show(item, model: model)
                    try? await Task.sleep(for: .seconds(1.5))
                    if model.options.reply { LetterWindow.key?.beginReply(model: model, all: true) }
                    if model.options.reply { try? await Task.sleep(for: .milliseconds(500)) }
                }
                if model.options.composeWindow {
                    let letter = Demo.assistantLetter
                    ComposeWindow.show(model.newDraft(to: letter.to, subject: letter.subject, text: letter.text), model: model)
                    try? await Task.sleep(for: .seconds(1.5))
                }
                if model.options.shortcuts {
                    ShortcutsWindow.show()
                    try? await Task.sleep(for: .seconds(1))
                }
                if model.options.menubar {
                    menuBar?.show()
                    try? await Task.sleep(for: .seconds(1.5))
                }
                // Редактор встречи — отдельное окно поверх главного.
                if model.options.demo && model.options.keyProbe != nil { TourWindow.logExample() }
                model.logDemoCaptureCounts()
                WindowSnapshot.write(QuickPanel.current ?? capture.window ?? IncomingCallWindow.current ?? model.meetingAlerts.window
                                     ?? model.notifier.popup.window ?? menuBar?.popoverWindow ?? EventEditorWindow.current ?? TourWindow.current
                                     ?? LetterWindow.current ?? ComposeWindow.current ?? NoteWindow.current ?? SettingsWindow.current
                                     ?? ShortcutsWindow.current
                                     ?? (model.options.demo ? window.attachedSheet : nil)
                                     ?? window, to: path)
                // Закрыть тестовый лист, чтобы завершение не ждало его кнопки.
                if model.options.demo, model.chatArchiveRequest != nil {
                    model.chatArchiveRequest = nil
                    try? await Task.sleep(for: .milliseconds(350))
                }
                if model.options.demo, let sheet = window.attachedSheet {
                    window.endSheet(sheet)
                }
                // Вызов terminate из задачи снимка блокирует очередь, на которой
                // завершается отложенный перенос. Дожидаемся его до выхода.
                if model.options.demo, model.hasPendingServer { await model.flushServer() }
                NSApp.terminate(nil)
            }
        }
    }

    /// Окно заметки для снимка: `--note day|week|month`, с повесткой
    /// (`--agenda`, `--agenda-offline`) или итогами (`--digest`) — ждём
    /// ответа Trunook, а не снимаем «готовит…».
    private static func prepareNoteWindow(model: AppModel, period: NotePeriod) async {
        NoteWindow.show(model: model)
        try? await Task.sleep(for: .seconds(1))
        let state = NoteWindow.state
        if model.options.agenda || model.options.agendaOffline {
            state.assistant.agenda(model: model, day: model.day, session: state.session, offline: model.options.agendaOffline)
        }
        let deadline = Date().addingTimeInterval(300)
        while state.assistant.isWorking, Date() < deadline {
            try? await Task.sleep(for: .seconds(1))
        }
        try? await Task.sleep(for: .seconds(0.8))
    }

    /// Ссылки `mailto:` и файлы `.ics` — когда Trudaybook почта или календарь
    /// по умолчанию. Приходят и при запуске ими, уже после `didFinishLaunching`.
    ///
    /// Запуск ради ссылки: macOS присылает её раньше `didFinishLaunching`,
    /// когда модели ещё нет, — такие ждут в очереди, иначе письмо по ссылке
    /// «написать» при закрытом Trudaybook терялось бы.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let model else {
            pendingURLs += urls
            return
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        model.open(urls: urls)
    }

    /// Главное окно ⌘W прячет (`MainWindow`), и последнее закрытое окно
    /// письма не должно выключать почту и напоминания.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Щелчок по значку в Dock — вернуть спрятанное главное окно.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag || window?.isVisible == false { window?.makeKeyAndOrderFront(nil) }
        return true
    }

    /// Архив и корзина ждут секунды отмены; выходят раньше — сначала
    /// отправить их на сервер, иначе письма вернулись бы во Входящие.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if CaptureCoordinator.shared?.isSaving == true ||
            (model?.eventEditor?.capture != nil && model?.isSavingEvent == true) { return .terminateCancel }
        if model?.hasMailInFlight == true {
            let alert = NSAlert()
            alert.messageText = String(localized: "Дождитесь окончания отправки письма")
            alert.addButton(withTitle: String(localized: "Вернуться"))
            alert.runModal()
            return .terminateCancel
        }
        if let model, !model.flushDraftRecovery() {
            let alert = NSAlert()
            alert.messageText = String(localized: "Есть несохранённые черновики")
            alert.informativeText = String(localized: "Не удалось записать черновик на этот Mac. Вернитесь к работе или завершите приложение без сохранения последних правок.")
            alert.addButton(withTitle: String(localized: "Вернуться"))
            alert.addButton(withTitle: String(localized: "Выйти без сохранения"))
            if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        }
        guard let model, model.hasPendingServer else { return .terminateNow }
        // Сервер не отвечает — не держать выход дольше нескольких секунд.
        var replied = false
        let finish = {
            guard !replied else { return }
            replied = true
            sender.reply(toApplicationShouldTerminate: true)
        }
        Task {
            await model.flushServer()
            finish()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            guard !replied else { return }
            if model.hasPendingChatChain {
                // На большом диалоге восемь секунд могут истечь между
                // двумя успешными переносами. Не обрываем их молча.
                let alert = NSAlert()
                alert.messageText = String(localized: "Перенос цепочки ещё идёт")
                alert.informativeText = String(localized: "Если выйти сейчас, часть писем может остаться в прежних папках.")
                alert.addButton(withTitle: String(localized: "Вернуться"))
                alert.addButton(withTitle: String(localized: "Выйти сейчас"))
                if alert.runModal() == .alertFirstButtonReturn, !replied {
                    replied = true
                    sender.reply(toApplicationShouldTerminate: false)
                    return
                }
            }
            finish()
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        mailMCP?.stop()
        model?.meetingAlerts.stop()
        model?.phone.shutdown()
    }
}

/// Главное меню. «Правка» обязательна: без неё в полях ввода не работают
/// ⌘C, ⌘V и ⌘A — AppKit раздаёт их через пункты меню.
@MainActor
enum MainMenu {
    /// Подключение к ближайшей встрече — у настоящего приложения.
    static var joinMeeting: (() -> Void)?

    static func build(model primary: AppModel, captureItem: NSMenuItem) -> NSMenu {
        // Пока впереди окно обучения — команды относятся к его тестовым данным.
        var model: AppModel { TourWindow.keyModel ?? primary }
        // Меню общее для всех окон, выбор — только у текущего.
        var workspace: NSWindow? {
            guard let window = NSApp.keyWindow, window.attachedSheet == nil,
                  window is MainWindow || window === TourWindow.current else { return nil }
            return window
        }
        var selectionActive: Bool {
            guard let workspace, !typing, model.draft == nil else { return false }
            return KeyNavigation.selectionVisible(in: workspace, model: model)
        }
        func bringForward() {
            if let tour = TourWindow.keyModel, tour === model { TourWindow.current?.makeKeyAndOrderFront(nil) }
            else { NSApp.windows.first { $0 is MainWindow }?.makeKeyAndOrderFront(nil) }
        }
        let main = NSMenu()

        main.addItem(submenu("Trudaybook", [
            item(String(localized: "О программе Trudaybook"), #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            ClosureItem(String(localized: "Проверить обновления…"), key: "") { UpdateActions.checkFromMenu(model: primary) },
            .separator(),
            ClosureItem(String(localized: "Настройки…"), key: ",") { SettingsWindow.show(model: primary) },
            .separator(),
            item(String(localized: "Скрыть Trudaybook"), #selector(NSApplication.hide(_:)), key: "h"),
            item(String(localized: "Скрыть остальные"), #selector(NSApplication.hideOtherApplications(_:)), key: "h", modifiers: [.command, .option]),
            .separator(),
            item(String(localized: "Завершить Trudaybook"), #selector(NSApplication.terminate(_:)), key: "q"),
        ]))

        main.addItem(submenu(String(localized: "Создать"), [
            ClosureItem(String(localized: "Найти или создать…"), key: "o",
                        enabled: { TourWindow.keyModel == nil && NSApp.modalWindow == nil && NSApp.keyWindow?.sheetParent == nil }) {
                QuickPanel.show(model: primary)
            },
            captureItem,
            ClosureItem(String(localized: "Настроить захват текста…"), key: "") {
                SettingsWindow.show(model: primary, tab: .capture)
            },
            .separator(),
            ClosureItem(String(localized: "Показать варианты создания"), key: "n", modifiers: [.command, .control]) {
                bringForward()
                model.createFocusRequest += 1
            },
            ClosureItem(String(localized: "Новое письмо"), key: "n") { model.create(.mail) },
            ClosureItem(String(localized: "Новая встреча"), key: "n", modifiers: [.command, .shift]) { model.create(.event) },
            ClosureItem(String(localized: "Новое напоминание"), key: "n", modifiers: [.command, .option]) { model.create(.reminder) },
            ClosureItem(String(localized: "Новый звонок"), key: "") { model.create(.phone) },
            ClosureItem(String(localized: "Новая заметка"), key: "j", modifiers: [.command, .shift],
                        enabled: { model.draft == nil }) {
                bringForward()
                model.assistantOpen = false
                model.dayCalendarOpen = false
                model.create(.note)
            },
            .separator(),
            ClosureItem(String(localized: "Открыть файл…"), key: "o", modifiers: [.command, .shift]) { LetterWindow.chooseFile(model: model) },
        ]))

        main.addItem(submenu(String(localized: "Правка"), [
            UndoMenuTarget.item(redo: false),
            UndoMenuTarget.item(redo: true),
            .separator(),
            item(String(localized: "Вырезать"), #selector(NSText.cut(_:)), key: "x"),
            item(String(localized: "Копировать"), #selector(NSText.copy(_:)), key: "c"),
            item(String(localized: "Вставить"), #selector(NSText.paste(_:)), key: "v"),
            // Текст из чужого письма или страницы — в оформление того места,
            // куда вставляют: шрифт, цвет и размер письма не рассыпаются.
            item(String(localized: "Вставить без оформления"), #selector(NSTextView.pasteAsPlainText(_:)), key: "v", modifiers: [.command, .shift]),
            item(String(localized: "Выделить всё"), #selector(NSText.selectAll(_:)), key: "a"),
            .separator(),
            submenu(String(localized: "Найти"), FindMenuTarget.items() + [
                ClosureItem(String(localized: "Найти в списке…"), key: "f", modifiers: [.command, .option],
                            enabled: { workspace is MainWindow && model.draft == nil }) {
                    if let workspace { _ = FindMenuTarget.shared.focusSearch(workspace) }
                },
            ]),
        ]))

        // Заглавная буква в клавише — это ⇧: «Ответить всем» — ⇧⌘R.
        let actions: [NSMenuItem] = ItemAction.allCases.map { action in
            ClosureItem(action.title, key: String(action.key), enabled: {
                // Открыт ответ — письмо под ним не трогать: архив закрыл бы ответ.
                if let document = LetterWindow.key {
                    return !typing && document.canCompose && (action == .reply || action == .replyAll)
                }
                guard selectionActive else { return false }
                if !model.multiSelection.isEmpty {
                    return action == .archive && model.selectionItems.contains { model.listAvailability(of: .archive, for: $0).isEnabled }
                }
                if action == .archive, model.showsMailConversations, let chain = model.chatContext.chain {
                    return model.chatArchive(for: chain.anchor) != nil
                }
                if action == .archive, model.chatsByPerson, let reply = model.chatContext.reply {
                    return model.canMoveChatMessage(reply) && model.chatFolder(for: reply)?.role != .archive
                }
                return model.selectedItem.map { model.listAvailability(of: action, for: $0).isEnabled } ?? false
            }) {
                if let document = LetterWindow.key, action == .reply || action == .replyAll {
                    document.beginReply(model: model, all: action == .replyAll)
                    return
                }
                // Выделено несколько — пачкой только архив; остальное — про одно письмо.
                if !model.multiSelection.isEmpty {
                    if action == .archive { model.archiveSelection() }
                } else {
                    model.performSelectedAction(action)
                }
            }
        }
        // Приоритет — ⌘1…⌘3, ⌘0 снимает (и просто 1…3, 0 — см. `KeyNavigation`).
        let priorityItems: [NSMenuItem] = [Priority.high, .medium, .low, .none].map { priority in
            ClosureItem(priority.title, key: priority.key,
                        enabled: { selectionActive && model.multiSelection.isEmpty && model.selectedItem != nil },
                        on: { model.selectedItem.map { model.priority(of: $0) == priority } ?? false }) {
                if let id = model.selectedID { model.setPriority(priority, for: id) }
            }
        }
        // В отдельном окне не подменяем его письмо выбором под ним.
        let letterItems: [NSMenuItem] = [
            ClosureItem(String(localized: "Пометить прочитанным или непрочитанным"), key: "u", modifiers: [.command, .shift],
                        enabled: { selectionActive && !model.readSelection.isEmpty }) {
                let letters = model.readSelection
                let read = letters.contains { !model.isRead($0) }
                for letter in letters where model.isRead(letter) != read { model.toggleRead(letter) }
            },
            // Из окна письма — его, из главного — выбранное.
            // Встречу — тоже: адресаты получат приглашение.
            ClosureItem(String(localized: "Переслать"), key: "f", modifiers: [.command, .shift],
                        enabled: {
                            if let document = LetterWindow.key { return !typing && document.canCompose }
                            return selectionActive && (model.selectedLetter != nil || model.selectedItem.map(model.canForwardEvent) == true)
                        }) {
                if let document = LetterWindow.key {
                    document.beginForward(model: model)
                } else if let item = model.selectedLetter {
                    model.startForward(of: item)
                } else if let item = model.selectedItem, model.canForwardEvent(item) {
                    model.forwardEventTarget = item
                }
            },
            ClosureItem(String(localized: "Напечатать письмо…"), key: "p",
                        enabled: { LetterWindow.key != nil || (selectionActive && model.selectedLetter != nil) }) { LetterPrint.run() },
            ClosureItem(String(localized: "Открыть письмо в окне"), key: "o", modifiers: [.command, .option],
                        enabled: { workspace != nil && (model.draft != nil || (selectionActive && model.selectedLetter != nil)) }) {
                if model.draft != nil { NotificationCenter.default.post(name: .openDraftInWindow, object: nil) }
                else if let item = model.selectedItem, item.kind == .mail { LetterWindow.show(item, model: model) }
            },
            // ⌘S занят «Отложить» — сохранение, как «Сохранить как…», с ⇧.
            ClosureItem(String(localized: "Сохранить письмо…"), key: "s", modifiers: [.command, .shift],
                        enabled: { LetterWindow.key?.body != nil || (selectionActive && model.selectedLetter != nil && model.body != nil) }) {
                if let document = LetterWindow.key, let body = document.body {
                    LetterFileButton.save(document.item, body, raw: document.raw)
                } else if let item = model.selectedItem, item.kind == .mail, let body = model.body {
                    LetterFileButton.save(item, body)
                }
            },
            // Клавиша — ⌫ в списке (`KeyNavigation`): в меню ⌘⌫ отнимал бы
            // у полей ввода «стереть до начала строки».
            ClosureItem(String(localized: "В корзину  ⌫"), key: "", enabled: { selectionActive && !model.trashTargets.isEmpty }) {
                model.trash(model.trashTargets)
            },
        ]
        main.addItem(submenu(String(localized: "Действия"), actions + [.separator()] + letterItems + [.separator(), submenu(String(localized: "Приоритет"), priorityItems),
            ClosureItem(String(localized: "Сортировать по приоритету"), key: "", on: { model.sortByPriority }) { model.sortByPriority.toggle() }]))

        // Разделы окна — ⌃⌘1…⌃⌘5: ⌘1…⌘3 у приоритета, ⌥⌘1 и ⌥⌘2 у дня и недели.
        main.addItem(submenu(String(localized: "Разделы"), AppSection.byKey.map { section in
            ClosureItem(section.title, key: section.key, modifiers: [.command, .control],
                        on: { model.section == section }) {
                bringForward()
                model.show(section)
            }
        }))

        var datesActive: Bool { workspace != nil && model.hasDateNavigation }
        func spanItem(_ span: AppModel.CalendarSpan, _ title: String, _ key: String) -> NSMenuItem {
            ClosureItem(title, key: key, modifiers: [.command, .option],
                        enabled: { workspace != nil && model.canChooseSpan(span) },
                        on: { model.visibleSpan == span }) {
                if model.section == .calendar { model.showCalendar(span) }
                else { model.timelineSpan = span == .day ? .day : .week }
            }
        }
        main.addItem(submenu(String(localized: "День"), [
            ClosureItem(String(localized: "Сегодня"), key: "t", enabled: { datesActive }) { model.navigateDate(0) },
            ClosureItem(String(localized: "Предыдущий период"), key: "[", enabled: { datesActive }) { model.navigateDate(-1) },
            ClosureItem(String(localized: "Следующий период"), key: "]", enabled: { datesActive }) { model.navigateDate(1) },
            ClosureItem(String(localized: "Заметка в окне"), key: "j") { NoteWindow.show(model: model) },
            // Работает и из других программ (`MeetingHotKey`); здесь — чтобы его было видно.
            ClosureItem(String(localized: "Подключиться к ближайшей встрече"), key: MeetingHotKey.menuKey,
                        modifiers: MeetingHotKey.menuModifiers) { joinMeeting?() },
            .separator(),
            ClosureItem(String(localized: "Крупнее"), key: "=") { model.zoom(by: 1.25) },
            ClosureItem(String(localized: "Мельче"), key: "-") { model.zoom(by: 0.8) },
            .separator(),
            ClosureItem(String(localized: "Номера недель"), key: "", on: { model.showWeekNumbers }) { model.showWeekNumbers.toggle() },
            ClosureItem(String(localized: "Скрывать разобранные письма"), key: "h", modifiers: [.command, .shift],
                        on: { model.hideResolvedMail }) {
                withAnimation(HoverMotion.animation) { model.hideResolvedMail.toggle() }
            },
            ClosureItem(String(localized: "Чат с ИИ-ассистентом"), key: "a", modifiers: [.command, .option],
                        on: { model.assistantOpen }) {
                bringForward()
                withAnimation(Motion.move) { model.assistantOpen.toggle() }
            },
            ClosureItem(String(localized: "Календарь дня"), key: "l", modifiers: [.command, .option],
                        on: { model.dayCalendarOpen }) {
                bringForward()
                withAnimation(Motion.move) { model.dayCalendarOpen.toggle() }
            },
            ClosureItem(String(localized: "Телефон"), key: "p", modifiers: [.command, .option],
                        on: { model.phoneOpen || model.section == .phone }) {
                bringForward()
                // На домашней — панель справа, в других разделах — свой раздел.
                if model.section == .home {
                    withAnimation(Motion.quick) { model.phoneOpen.toggle() }
                } else {
                    model.show(.phone)
                }
            },
            ClosureItem(String(localized: "Таймлайн внизу окна"), key: "b", modifiers: [.command, .option],
                        on: { model.timelineAtBottom }) {
                withAnimation(HoverMotion.animation) { model.timelineAtBottom.toggle() }
            },
            .separator(),
            spanItem(.day, String(localized: "День"), "1"),
            spanItem(.week, String(localized: "Неделя"), "2"),
            spanItem(.month, String(localized: "Месяц"), "3"),
            spanItem(.year, String(localized: "Год"), "4"),
        ]))

        let windowMenu = submenu(String(localized: "Окно"), [
            item(String(localized: "Свернуть"), #selector(NSWindow.performMiniaturize(_:)), key: "m"),
            item(String(localized: "Масштаб"), #selector(NSWindow.performZoom(_:))),
            item(String(localized: "Во весь экран"), #selector(NSWindow.toggleFullScreen(_:)), key: "f", modifiers: [.command, .control]),
            item(String(localized: "Закрыть"), #selector(NSWindow.performClose(_:)), key: "w"),
            .separator(),
            // Спрятанное ⌘W главное окно — обратно. Список окон AppKit
            // дописывает сам, но спрятанного в нём не видно.
            ClosureItem(String(localized: "Главное окно"), key: "") {
                NSApp.windows.first { $0 is MainWindow }?.makeKeyAndOrderFront(nil)
            },
            .separator(),
            item(String(localized: "Все окна — на передний план"), #selector(NSApplication.arrangeInFront(_:))),
        ])
        NSApp.windowsMenu = windowMenu.submenu
        main.addItem(windowMenu)

        let helpMenu = submenu(String(localized: "Справка"), [
            ClosureItem(String(localized: "Обучение Trudaybook"), key: "") { TourWindow.show(main: primary) },
            ClosureItem(String(localized: "Сочетания клавиш"), key: "/") { ShortcutsWindow.show() },
        ])
        NSApp.helpMenu = helpMenu.submenu
        main.addItem(helpMenu)
        return main
    }

    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        holder.submenu = menu
        return holder
    }

    private static func item(_ title: String, _ action: Selector, key: String = "",
                             modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let (key, modifiers) = keyEquivalent(key, modifiers)
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    /// ⇧ с буквой — заглавной буквой (`KeyCombo`): строчная с маской ⇧
    /// до пункта не доходила, ⇧⌘N, ⇧⌘F, ⇧⌘H молча не работали.
    nonisolated static func keyEquivalent(_ key: String, _ modifiers: NSEvent.ModifierFlags) -> (String, NSEvent.ModifierFlags) {
        let combo = KeyCombo(key, KeyCombo.Modifiers(modifiers))
        var flags = modifiers
        if !combo.modifiers.contains(.shift) { flags.remove(.shift) }
        return (combo.key, flags)
    }

    /// Фокус в поле ввода: буквенные сочетания действий — его, а не списка.
    static var typing: Bool {
        NSApp.keyWindow?.firstResponder is NSText || VisualNoteWebView.focused(in: NSApp.keyWindow) != nil
    }
}

/// «Отменить» и «Повторить». В поле ввода — его правка, иначе — история
/// окна: в главном это архив, корзина, перенос (`AppModel.undo`).
///
/// Через свою цель, а не по цепочке ответчиков: после щелчка по списку
/// фокус у служебного ответчика SwiftUI, он не отдаёт историю окна,
/// и ⌘Z молча ничего не делал.
@MainActor
final class UndoMenuTarget: NSObject, NSMenuItemValidation {
    static let shared = UndoMenuTarget()
    /// История окна, если она не своя у окна: главное — `AppModel.undo`.
    var history: (NSWindow) -> UndoManager? = { _ in nil }

    static func item(redo: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: redo ? String(localized: "Повторить") : String(localized: "menu.undo", defaultValue: "Отменить"),
                              action: redo ? #selector(redo(_:)) : #selector(undo(_:)), keyEquivalent: redo ? "Z" : "z")
        // ⇧ — заглавной буквой, как в стандартном меню AppKit: «z» с маской ⇧
        // меню показывало, но нажатие ⇧⌘Z до пункта не доходило.
        item.keyEquivalentModifierMask = .command
        item.target = shared
        return item
    }

    /// Поле ввода в фокусе (и поле поиска, и ответ) — оно и отменяет.
    private var text: NSResponder? {
        guard let responder = NSApp.keyWindow?.firstResponder, responder is NSText else { return nil }
        return responder
    }

    private var manager: UndoManager? {
        if let text { return text.undoManager }
        guard let window = NSApp.keyWindow else { return nil }
        return history(window) ?? window.undoManager
    }

    @objc func undo(_ sender: Any?) { run(redo: false, sender) }
    @objc func redo(_ sender: Any?) { run(redo: true, sender) }

    private func run(redo: Bool, _ sender: Any?) {
        if let web = VisualNoteWebView.focused(in: NSApp.keyWindow) { web.editor?.command(redo ? "redo" : "undo"); return }
        // Богатые редакторы хранят собственные шаги изменения атрибутов.
        // Закрываем коалесцирование набора и обращаемся к их менеджеру напрямую.
        if let view = text as? NSTextView, view is PastingTextView || view is NoteTextView {
            view.breakUndoCoalescing()
            if let manager = view.undoManager { Self.perform(redo: redo, on: manager) }
            return
        }
        // У системных полей сначала их собственная команда.
        if let text, NSApp.sendAction(redo ? Selector(("redo:")) : Selector(("undo:")), to: text, from: sender) {
            return
        }
        guard let manager else { return }
        Self.perform(redo: redo, on: manager)
    }

    /// undo() сам закрывает верхнюю автоматическую группу. Ожидание её
    /// закрытия в главной очереди могло задержать отмену до отправки на сервер.
    static func perform(redo: Bool, on manager: UndoManager, retry: Bool = true) {
        guard !manager.isUndoing, !manager.isRedoing else { return }
        let level = manager.groupingLevel
        guard level == 0 || (!redo && level == 1 && manager.groupsByEvent) else {
            // Вложенную группу закрывает её владелец. Даём ему один проход
            // цикла событий, без бесконечной очереди повторных вызовов.
            if retry {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(10)) {
                    perform(redo: redo, on: manager, retry: false)
                }
            }
            return
        }
        if redo {
            if manager.canRedo { manager.redo() }
        } else if manager.canUndo {
            manager.undo()
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let redo = item.action == #selector(redo(_:))
        if VisualNoteWebView.focused(in: NSApp.keyWindow) != nil {
            item.title = redo ? String(localized: "Повторить") : String(localized: "menu.undo", defaultValue: "Отменить")
            return true
        }
        guard let manager else {
            item.title = redo ? String(localized: "Повторить") : String(localized: "menu.undo", defaultValue: "Отменить")
            return false
        }
        item.title = redo ? manager.redoMenuItemTitle : manager.undoMenuItemTitle
        return redo ? manager.canRedo : manager.canUndo
    }
}

/// Пункт меню с замыканием вместо селектора.
///
/// `enabled` — можно ли сейчас: пункт сереет, и сочетание не срабатывает
/// (⌘E при наборе ответа не уносит письмо в архив). `on` — галочка
/// у переключателя.
final class ClosureItem: NSMenuItem, NSMenuItemValidation {
    private let handler: () -> Void
    private let availability: (() -> Bool)?
    private let checked: (() -> Bool)?

    init(_ title: String, key: String, modifiers: NSEvent.ModifierFlags = .command,
         enabled: (() -> Bool)? = nil, on: (() -> Bool)? = nil, handler: @escaping () -> Void) {
        self.handler = handler
        self.availability = enabled
        self.checked = on
        let (key, modifiers) = MainMenu.keyEquivalent(key, modifiers)
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        target = self
    }

    required init(coder: NSCoder) { fatalError("не используется") }

    @MainActor @objc private func run() {
        guard !CaptureCoordinator.isKey, QuickPanel.current?.isKeyWindow != true else { return }
        handler()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard !CaptureCoordinator.isKey, QuickPanel.current?.isKeyWindow != true else { return false }
        if let checked { state = checked() ? .on : .off }
        return availability?() ?? true
    }
}

extension WindowSnapshot {
    /// `CGWindowListCreateImage` — через `dlsym`: в SDK 15+ функция помечена
    /// недоступной, но в системе есть и для своего окна работает.
    static func systemImage(of window: NSWindow) -> CGImage? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let handle = dlopen(nil, RTLD_NOW), let symbol = dlsym(handle, "CGWindowListCreateImage") else { return nil }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        // .optionIncludingWindow = 1 << 3, .boundsIgnoreFraming = 1 << 0, .bestResolution = 1 << 3 (imageOption)
        let image = capture(.null, 1 << 3, UInt32(window.windowNumber), (1 << 0) | (1 << 3))?.takeRetainedValue()
        guard let image, image.width > 10 else { return nil }
        return image
    }

    /// Кто получает щелчок в бывшей полосе заголовка: наше содержимое или
    /// сама полоса. Щелчок на кнопках действий должен доходить до них.
    static func logTitlebarHits(_ window: NSWindow?) {
        guard let window, let frame = window.contentView?.superview, let content = window.contentView else { return }
        let height = frame.bounds.height
        // Справа — шапка правой панели (у чата там свои кнопки).
        let right = frame.bounds.width
        for (x, y) in [(20.0, 26.0), (130.0, 26.0), (130.0, 10.0), (700.0, 26.0), (1100.0, 20.0),
                       (right - 40, 30.0), (right - 70, 30.0), (right - 40, height - 40),
                       (right - 200, 250.0), (right - 40, height / 2 - 30), (right - 200, height * 0.75)] {
            let point = NSPoint(x: x, y: frame.isFlipped ? y : height - y)
            let hit = frame.hitTest(point)
            let inside = hit.map { $0.isDescendant(of: content) } ?? false
            let place = hit.map { frame.convert($0.bounds, from: $0) }.map { " \(Int($0.minX)),\(Int(frame.isFlipped ? $0.minY : height - $0.maxY)) \(Int($0.width))×\(Int($0.height))" } ?? ""
            DebugLog.write("щелчок (\(Int(x)), \(Int(y))): \(hit.map { String(describing: type(of: $0)) } ?? "—")\(place) содержимое=\(inside)")
        }
    }
}

/// Журнал для отладки: stderr и `~/Library/Logs/Trudaybook.log`.
///
/// Паролей и текста писем в нём нет, но есть адреса ящиков и ответы
/// серверов — поэтому файл только для владельца (0600), а больше 5 МБ он
/// уезжает в `Trudaybook.1.log` (прежний такой — удаляется).
enum DebugLog {
    static let maxSize = 5 * 1024 * 1024

    static func write(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        FileHandle.standardError.write(line.data(using: .utf8)!)
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Trudaybook.log")
        let manager = FileManager.default
        if let size = (try? manager.attributesOfItem(atPath: url.path))?[.size] as? Int, size > maxSize {
            let old = url.deletingPathExtension().appendingPathExtension("1.log")
            try? manager.removeItem(at: old)
            try? manager.moveItem(at: url, to: old)
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(line.data(using: .utf8)!)
            try? handle.close()
        } else {
            manager.createFile(atPath: url.path, contents: line.data(using: .utf8), attributes: [.posixPermissions: 0o600])
        }
        // Журнал мог остаться от прежних версий открытым на чтение всем.
        if !checkedPermissions {
            checkedPermissions = true
            try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    nonisolated(unsafe) private static var checkedPermissions = false
}

/// Снимок окна в PNG — чтобы вёрстку можно было проверить без человека.
///
/// Разрешения на запись экрана у приложения нет, но собственный слой оно
/// нарисовать может (тот же приём, что в Trunook). Содержимое веб-вида
/// в снимок не попадает: его рисует отдельный процесс.
@MainActor
enum WindowSnapshot {
    static func write(_ window: NSWindow?, to path: String) {
        logTitlebarHits(window)
        // Сначала — снимок окна системой: только он показывает стекло
        // (Liquid Glass рисует WindowServer, в слоях приложения его нет).
        // Своё окно система отдаёт без разрешения на запись экрана.
        if let window, let image = systemImage(of: window) {
            let rep = NSBitmapImageRep(cgImage: image)
            // При погасшем дисплее WindowServer может вернуть целиком прозрачный кадр.
            // Тогда используем отрисовку слоя, а пустой PNG не выдаём за снимок.
            let visible = (1...3).contains { column in
                (1...3).contains { row in
                    (rep.colorAt(x: rep.pixelsWide * column / 4,
                                 y: rep.pixelsHigh * row / 4)?.alphaComponent ?? 0) > 0
                }
            }
            if visible, (try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))) != nil {
                DebugLog.write("снимок: записан системой \(path)")
                return
            }
        }
        guard let window, let view = window.contentView, let layer = view.layer else {
            DebugLog.write("снимок: окно не открыто или без слоя")
            return
        }
        let scale = window.backingScaleFactor
        let width = Int(view.bounds.width * scale)
        let height = Int(view.bounds.height * scale)
        guard width > 0, height > 0,
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return }

        // Фон окна: слой содержимого сам по себе прозрачный.
        context.setFillColor(window.backgroundColor.usingColorSpace(.sRGB)?.cgColor ?? .white)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if view.isFlipped {
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: scale, y: -scale)
        } else {
            context.scaleBy(x: scale, y: scale)
        }
        layer.render(in: context)

        guard let image = context.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        do {
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            DebugLog.write("снимок: записан \(path)")
        } catch {
            DebugLog.write("снимок: не записан — \(error.localizedDescription)")
        }
    }
}

extension KeyCombo.Modifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.command) { insert(.command) }
    }
}

extension KeyCombo {
    /// Сочетание пункта меню; `nil` — у пункта его нет.
    init?(_ item: NSMenuItem) {
        guard !item.keyEquivalent.isEmpty else { return nil }
        self.init(item.keyEquivalent, Modifiers(item.keyEquivalentModifierMask))
    }
}
