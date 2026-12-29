import AppKit
import TrudaybookCore

/// `--key-probe "привет,esc,cmd+z"` (только с `--demo`) — нажатия клавиш
/// по очереди, через полсекунды; после каждого в журнале «проба клавиш: …» —
/// кто в фокусе и что выбрано. Так без человека проверяются сочетания:
/// ⌘Z после закрытого ответа, Esc, стрелки, пункты меню.
///
/// Шаг — сочетание (`cmd+shift+z`), имя клавиши (`esc`, `return`, `delete`,
/// `tab`, `space`, `up`, `down`, `left`, `right`) или текст: каждая буква —
/// отдельное нажатие; `wait` — пропустить шаг (подождать, пока откроется
/// окно или поле). Нажатия идут в очередь событий, как настоящие, —
/// через меню и мониторы клавиш.
@MainActor
enum KeyProbe {
    private static let named: [String: (code: UInt16, text: String)] = [
        "esc": (53, "\u{1b}"), "return": (36, "\r"), "delete": (51, "\u{7f}"),
        "tab": (48, "\t"), "space": (49, " "),
        "left": (123, "\u{F702}"), "right": (124, "\u{F703}"),
        "down": (125, "\u{F701}"), "up": (126, "\u{F700}"),
    ]
    /// Коды клавиш ANSI: AppKit сверяет сочетания с ⇧ и по коду клавиши.
    private static let codes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
        "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28,
        "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
        "k": 40, ";": 41, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47,
        // Сырые символы русской раскладки (щ, ц, и, ш, г) и цифры с ⇧.
        "\u{449}": 31, "\u{446}": 13, "\u{438}": 11, "\u{448}": 34, "\u{433}": 32,
        "&": 26, "*": 28, "(": 25,
    ]
    private static let modifierNames: [String: NSEvent.ModifierFlags] = [
        "cmd": .command, "shift": .shift, "opt": .option, "ctrl": .control,
    ]

    static func run(_ script: String, model: AppModel) {
        let steps = script.split(separator: ",").map(String.init)
        // Запущенная из оболочки копия не на переднем плане, и клавишам
        // некуда идти: окно должно стать ключевым.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            // Без `ignoringOtherApps` система не отдаёт фокус копии,
            // запущенной из оболочки, пока впереди терминал.
            NSApp.activate(ignoringOtherApps: true)
            let window = CaptureCoordinator.shared?.window ?? EventEditorWindow.current ?? SettingsWindow.current ?? TourWindow.current ?? NSApp.keyWindow
                ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
            window?.makeKeyAndOrderFront(nil)
            DebugLog.write("проба клавиш: активно \(NSApp.isActive), ключевое окно \(NSApp.keyWindow != nil)")
            // Какие сочетания на самом деле в меню — после того, как AppKit
            // добавил свои пункты («Во весь экран» и другие).
            for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
                let items = menu.items.filter { !$0.isSeparatorItem }.map { item in
                    let key = item.keyEquivalent.isEmpty ? "" : " [\(item.keyEquivalentModifierMask.rawValue >> 17):\(item.keyEquivalent)]"
                    return item.title + key
                }
                DebugLog.write("проба клавиш: меню «\(menu.title)»: \(items.joined(separator: " · "))")
            }
        }
        for (index, step) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2 + Double(index) * 0.6) {
                if step == "remove-draft-attachment", model.options.demo,
                   model.draft?.attachments.isEmpty == false {
                    // Действие редактора без зависимости от активности окна в системе.
                    model.draft?.attachments.removeLast()
                } else if step == "recover-draft", model.options.demo, let record = model.recoverableDrafts.first {
                    DebugLog.write("проба восстановления: получателей \(record.mail.to.count), вложений \(record.mail.attachments.count)")
                    model.recoverDraft(record)
                } else if step == "paste-note-image", model.options.demo,
                          let tiff = NSApp.applicationIconImage.tiffRepresentation {
                    let clipboard = NSPasteboard.withUniqueName()
                    clipboard.setData(tiff, forType: .tiff)
                    let result = VisualNoteWebView.focused(in: NSApp.keyWindow)?.editor?.pasteImage(from: clipboard)
                        ?? (NSApp.keyWindow?.firstResponder as? NoteTextView)?.pasteImage(from: clipboard) ?? false
                    DebugLog.write("проба картинки в заметку: \(result)")
                    clipboard.releaseGlobally()
                } else if model.options.demo, step == "shortcut-check" {
                    let start = model.calendar.startOfDay(for: model.now)
                    let main = model.calendar.dateComponents([.day], from: start, to: model.day).day ?? 0
                    let panel = model.calendar.dateComponents([.day], from: start, to: model.dayCalendarDay).day ?? 0
                    let letters = model.readSelection
                    let read = letters.filter { model.isRead($0) }.count
                    let notes = model.notesSectionState
                    let find = ((NSApp.keyWindow?.firstResponder as? NSTextView)?.delegate is NSSearchField)
                    let format = (NSApp.keyWindow?.firstResponder as? PastingTextView)?.controller?.format
                    let style = format.map { [$0.bold, $0.italic, $0.underline].map { $0 ? "1" : "0" }.joined() } ?? "—"
                    DebugLog.write("проба сочетаний: раздел \(model.section.rawValue), вид \(model.calendarSpan.rawValue), сдвиг \(main), панель \(model.dayCalendarOpen) \(panel), читано \(read)/\(letters.count), заметки \(notes.mode.rawValue), запрос \(notes.search.count), поиск \(find), справка \(ShortcutsWindow.current != nil), формат \(style)")
                } else if model.options.demo, step.hasPrefix("mail-list-") {
                    let letters = model.quickActionLetters
                    let folders = model.moveDestinations(for: letters)
                    switch step {
                    case "mail-list-sent":
                        if let sent = model.visibleListItems.first(where: { model.chatFolder(for: $0)?.role == .sent }) {
                            model.click(sent, extend: false, toggle: false)
                        }
                    case "mail-list-undo": model.undoFromNotice()
                    case "mail-list-move":
                        if let folder = folders.first(where: { $0.role == .other }) {
                            model.moveSelectedLetters(letters, to: folder)
                        }
                    case "mail-list-flush": Task { await model.flushServer() }
                    case "mail-list-check":
                        let moved = model.chatMoves.context.filter { model.chatFolder(for: $0)?.role == .other }.count
                        let sent = model.visibleListItems.filter { model.chatFolder(for: $0)?.role == .sent }.count
                        DebugLog.write("проба списка: выбрано \(letters.count), отправленных \(sent), есть папки \(!folders.isEmpty), ожидают \(model.chatMoves.pendingIDs.count), в проектах \(moved)")
                    default: break
                    }
                } else if model.options.demo, step.hasPrefix("typing-") {
                    switch step {
                    case "typing-focus":
                        if let root = NSApp.keyWindow?.contentView { focusComposer(in: root) }
                    case "typing-mark", "typing-commit":
                        if let field = NSApp.keyWindow?.firstResponder as? PastingTextView {
                            let here = NSRange(location: NSNotFound, length: 0)
                            if step == "typing-mark" {
                                field.setMarkedText("ganxie", selectedRange: NSRange(location: 6, length: 0), replacementRange: here)
                            } else if field.hasMarkedText() {
                                field.insertText("感谢", replacementRange: here)
                            }
                        }
                    case "typing-off": model.ai.typingSuggestions = false
                    case "typing-on": model.ai.typingSuggestions = true
                    default: break
                    }
                } else if model.options.demo, step.hasPrefix("chat-") {
                    chatStep(step, model: model)
                } else if model.options.demo, step == "capture-again", let sources = CaptureSources.current {
                    CaptureCoordinator.shared?.showSample("mail", sources: sources)
                } else if model.options.demo, step == "capture-settings" {
                    SettingsWindow.show(model: model, tab: .capture)
                } else if model.options.demo, step == "capture-example" {
                    CaptureExampleField.select()
                } else if model.options.demo, step == "capture-record" {
                    CaptureSources.current?.startRecording()
                } else if model.options.demo, step == "capture-external" {
                    CaptureCoordinator.shared?.show(text: "", external: true)
                } else if model.options.demo, step == "note-test-source" {
                    model.notesSectionState.sourceMode.toggle()
                } else if model.options.demo, step == "note-test-reopen", let key = model.notesSectionState.selectedKey {
                    model.notesSectionState.session.close()
                    model.notesSectionState.open(key, model: model)
                } else if model.options.demo, step.hasPrefix("note-test-"),
                          let editor = VisualNoteWebView.focused(in: NSApp.keyWindow)?.editor {
                    switch step {
                    case "note-test-table": editor.table(columns: 2, rows: 2, header: String(localized: "Столбец"))
                    case "note-test-bold": editor.command("bold")
                    case "note-test-list": editor.command("insertUnorderedList")
                    case "note-test-row": editor.command("tableRow")
                    case "note-test-column": editor.command("tableColumn")
                    default: break
                    }
                } else { press(step) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    let window = NSApp.keyWindow
                    let responder = window?.firstResponder.map { String(describing: type(of: $0)) } ?? "—"
                    if let text = window?.firstResponder as? NSTextView, let history = text.undoManager {
                        DebugLog.write("проба истории поля: \(history.canUndo), повтор \(history.canRedo), группа \(history.groupingLevel)")
                    }
                    if model.options.demo, let field = window?.firstResponder as? PastingTextView,
                       let editor = field.controller, model.ai.typingSuggestions || step.hasPrefix("typing-") {
                        let hint = editor.visibleCompletion ?? ""
                        let word = MailCompletion.nextChunk(in: hint) ?? ""
                        DebugLog.write("проба подсказки: включена \(editor.completionProvider != nil), в поле \(field.string.count), видно \(hint.count), шаг \(word.count)")
                    }
                    DebugLog.write("проба клавиш: «\(step)» — окно «\(window?.title ?? "—")», фокус \(responder), выбрано \(model.selectedItem.map { "\($0.kind) «\($0.title.prefix(24))»" } ?? "ничего"), не разобрано \(model.unresolved.count), плашка «\(model.undoNotice?.text ?? "—")», ответ \(model.draft == nil ? "закрыт" : "открыт"), поиск «\(model.searchText)», главное окно \(NSApp.windows.first { $0 is MainWindow }?.isVisible == true ? "видно" : "спрятано"), лист \(window?.attachedSheet.map { String(describing: type(of: $0)) } ?? "—"), встреча \(model.eventEditor == nil ? "—" : "открыта"), чат \(model.assistantOpen ? "открыт" : "свёрнут"), вопросов \(model.assistant.dialogs.reduce(0) { $0 + $1.entries.filter { $0.role == .user }.count }), разговоров \(model.assistant.dialogs.filter { !$0.entries.isEmpty }.count), текст \((window?.firstResponder as? NSTextView).map { "\($0.string.count)" } ?? "—"), отменить: \(model.undo.canUndo ? model.undo.undoMenuItemTitle : "—"), повторить: \(model.undo.canRedo ? model.undo.redoMenuItemTitle : "—")")
                }
            }
        }
    }

    @discardableResult
    private static func focusComposer(in root: NSView) -> Bool {
        guard !root.isHiddenOrHasHiddenAncestor else { return false }
        if let field = root as? PastingTextView, field.controller?.completionProvider != nil {
            return field.window?.makeFirstResponder(field) == true
        }
        return root.subviews.contains { focusComposer(in: $0) }
    }

    /// В тестовом ящике исходное письмо и ответ с телефона относятся к
    /// одной цепочке. Проверяем выбор адресата и состав переноса без текста.
    private static func chatStep(_ step: String, model: AppModel) {
        guard model.options.demo, model.showsMailConversations, let row = model.selectedItem else { return }
        let chain = model.chatContext.chain
        let letters = chain?.letters ?? model.conversation(for: row).items
        let target = model.chatReplyTarget ?? row
        switch step {
        case "chat-chain": model.showChatChain(for: target)
        case "chat-back": model.closeChatChain()
        case "chat-first":
            if let first = letters.last { model.replyInChat(to: first) }
        case "chat-last":
            if let last = letters.first { model.replyInChat(to: last) }
        case "chat-archive": model.requestChatArchive(for: target)
        case "chat-swipe": model.performSwipe(.archive, on: row)
        case "chat-confirm", "chat-confirm-undo":
            if let preview = model.chatArchivePreview, let request = model.chatArchiveRequest {
                model.confirmChatArchive(preview, includingSent: request.includeSent)
                // Проверяем отмену в том же проходе, до закрытия группы AppKit.
                if step == "chat-confirm-undo" { model.undoFromNotice() }
            }
        case "chat-undo": model.undoFromNotice()
        case "chat-flush": Task { await model.flushServer() }
        case "chat-check":
            let active = model.conversationDraft(for: target)
            let linked = active?.reply.inReplyTo == target.mail?.messageID && active?.reply.references.last == target.mail?.messageID
            let count = model.chatArchivePreview?.selected(includingSent: model.chatArchiveRequest?.includeSent == true).count ?? 0
            let pending = model.chatMoves.context.filter { model.chatMoves.isPending($0.id) }.count
            let archived = model.chatMoves.context.filter { model.chatFolder(for: $0)?.role == .archive }.count
            let order = letters.firstIndex(where: { $0.id == target.id }).map { letters.count - $0 - 1 } ?? -1
            DebugLog.write("проба чата: писем \(letters.count), ответ \(order), связь \(linked), символов \(active?.text.count ?? 0), к переносу \(count), ожидают \(pending), архив \(archived)")
        default: break
        }
    }

    private static func press(_ step: String) {
        guard step != "wait" else { return }
        var parts = step.lowercased().split(separator: "+").map(String.init)
        var flags: NSEvent.ModifierFlags = []
        while parts.count > 1, let flag = modifierNames[parts[0]] {
            flags.insert(flag)
            parts.removeFirst()
        }
        let key = parts.joined(separator: "+")
        if let named = named[key] {
            post(named.text, code: named.code, flags: flags)
        } else if !flags.isEmpty {
            // Как у настоящей клавиатуры: с ⇧ буква заглавная и без учёта модификаторов.
            post(flags.contains(.shift) ? key.uppercased() : key, code: key.first.flatMap { codes[$0] } ?? 0, flags: flags)
        } else {
            // Текст — с исходным регистром.
            step.forEach { post(String($0), code: codes[Character($0.lowercased())] ?? 0, flags: []) }
        }
    }

    private static func post(_ text: String, code: UInt16, flags: NSEvent.ModifierFlags) {
        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
                                               timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil,
                                               characters: text, charactersIgnoringModifiers: text,
                                               isARepeat: false, keyCode: code) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }
}
