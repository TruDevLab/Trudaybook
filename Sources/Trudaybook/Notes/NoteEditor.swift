import AppKit
import SwiftUI
import UniformTypeIdentifiers
import TrudaybookCore

/// Оформленная заметка: блоки повестки — в текст, текст — в RTF и обратно.
@MainActor
enum NoteRichText {
    static let bodyFont = RichTextController.bodyFont

    private static func paragraph(before: CGFloat = 0, after: CGFloat = 0) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacingBefore = before
        style.paragraphSpacing = after
        return style
    }

    /// Блоки — в текст редактора. Метки списков — теми же знаками, что
    /// ставит редактор: Return после вставки продолжает список, как обычно.
    static func attributed(_ blocks: [NoteBlock]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let text: [NSAttributedString.Key: Any] = [.font: bodyFont, .foregroundColor: NSColor.textColor]
        func line(_ string: String, _ attributes: [NSAttributedString.Key: Any]) {
            result.append(NSAttributedString(string: string + "\n", attributes: attributes))
        }
        for block in blocks {
            switch block {
            case .title(let value):
                line(value, [.font: NSFont.boldSystemFont(ofSize: 20), .foregroundColor: NSColor.textColor])
            case .heading(let value):
                line(value, [.font: RichTextController.headingFont, .foregroundColor: NSColor.textColor])
            case .subheading(let value):
                line(value, [.font: NSFont.boldSystemFont(ofSize: 13), .foregroundColor: NSColor.textColor])
            case .label(let value):
                line(value, [.font: NSFont.boldSystemFont(ofSize: 12), .foregroundColor: NSColor.controlAccentColor,
                             .paragraphStyle: paragraph(before: 2)])
            case .text(let value):
                line(value, text)
            case .detail(let value):
                line(value, [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor])
            case .bullet(let value):
                line(NoteMarkers.bullet + value, text)
            case .numbered(let number, let value):
                line("\(number). " + value, text)
            case .check(let value, let done):
                line((done ? NoteMarkers.checked : NoteMarkers.unchecked) + value, text)
            case .spacer:
                line("", text)
            }
        }
        return result
    }

    // MARK: - Хранение

    /// RTF для базы. Системный цвет текста не пишется: RTF запомнил бы его
    /// белым (тёмная тема), и в светлой теме текст пропал бы. Прочие
    /// системные цвета RTF хранит по имени и возвращает живыми.
    static func rtf(_ text: NSAttributedString, type: NSAttributedString.DocumentType = .rtf) -> Data? {
        let copy = NSMutableAttributedString(attributedString: text)
        let whole = NSRange(location: 0, length: copy.length)
        copy.enumerateAttribute(.foregroundColor, in: whole) { value, range, _ in
            if let color = value as? NSColor, isTextColor(color) { copy.removeAttribute(.foregroundColor, range: range) }
        }
        return try? copy.data(from: whole, documentAttributes: [.documentType: type])
    }

    /// Текст из RTF (RTFD — с картинками). Системный шрифт RTF хранит как
    /// Helvetica Neue — его возвращаем системным того же размера и начертания;
    /// выбранные шрифты (Georgia, Arial…) остаются.
    static func decode(_ data: Data, type: NSAttributedString.DocumentType = .rtf) -> NSAttributedString? {
        guard let text = try? NSMutableAttributedString(
            data: data, options: [.documentType: type], documentAttributes: nil)
        else { return nil }
        let whole = NSRange(location: 0, length: text.length)
        let manager = NSFontManager.shared
        text.enumerateAttribute(.font, in: whole) { value, range, _ in
            let font = value as? NSFont ?? bodyFont
            if let family = font.familyName, family != "Helvetica Neue", !family.hasPrefix(".") { return }
            let traits = manager.traits(of: font)
            var system = traits.contains(.boldFontMask)
                ? NSFont.boldSystemFont(ofSize: font.pointSize) : NSFont.systemFont(ofSize: font.pointSize)
            if traits.contains(.italicFontMask) { system = manager.convert(system, toHaveTrait: .italicFontMask) }
            text.addAttribute(.font, value: system, range: range)
        }
        text.enumerateAttribute(.foregroundColor, in: whole) { value, range, _ in
            if value == nil { text.addAttribute(.foregroundColor, value: NSColor.textColor, range: range) }
        }
        return text
    }

    /// Простой текст (заметка без оформления, из Trunook) — в текст редактора.
    static func plain(_ string: String) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: bodyFont, .foregroundColor: NSColor.textColor])
    }

    /// Заметка из базы: оформленная, а без оформления — простым текстом.
    /// Оформление сбрасывается при каждой записи простого текста
    /// (`ItemStateStore.setNote`), поэтому устаревшим оно не бывает.
    static func load(text: String, rich: Data?) -> NSAttributedString {
        if let rich, let decoded = decode(rich) { return decoded }
        return plain(text)
    }

    /// Перенос старых заметок: заголовки, списки, начертания и ссылки
    /// представляются стандартными конструкциями Markdown. RTF остаётся в базе.
    static func markdown(text: String, rich: Data?) -> String {
        guard let rich, let value = decode(rich) else { return markdownMarkers(text) }
        let source = value.string as NSString
        var result = ""
        source.enumerateSubstrings(in: NSRange(location: 0, length: source.length), options: [.byLines, .substringNotRequired]) { _, range, enclosing, _ in
            var line = ""
            value.enumerateAttributes(in: range) { attributes, span, _ in
                var part = source.substring(with: span)
                if let link = attributes[.link] { part = "[\(part)](\(link))" }
                if let font = attributes[.font] as? NSFont {
                    let traits = NSFontManager.shared.traits(of: font)
                    if traits.contains(.italicFontMask) { part = "*" + part + "*" }
                    if traits.contains(.boldFontMask), font.pointSize < 16 { part = "**" + part + "**" }
                }
                if (attributes[.strikethroughStyle] as? Int ?? 0) != 0 { part = "~~" + part + "~~" }
                line += part
            }
            if range.length > 0, let font = value.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont,
               font.pointSize >= 16 { line = (font.pointSize >= 20 ? "# " : "## ") + line }
            result += markdownMarkers(line)
            if enclosing.length > range.length { result += source.substring(with: NSRange(location: NSMaxRange(range), length: NSMaxRange(enclosing) - NSMaxRange(range))) }
        }
        return result
    }

    private static func markdownMarkers(_ text: String) -> String {
        text.components(separatedBy: "\n").map { line in
            for (marker, replacement) in [(NoteMarkers.unchecked, "- [ ] "), (NoteMarkers.checked, "- [x] "), (NoteMarkers.bullet, "- ")] where line.hasPrefix(marker) {
                return replacement + line.dropFirst(marker.count)
            }
            return line
        }.joined(separator: "\n")
    }

    static func markdown(_ blocks: [NoteBlock]) -> String {
        blocks.map { block in
            switch block {
            case .title(let text): "# " + text
            case .heading(let text): "## " + text
            case .subheading(let text): "### " + text
            case .label(let text): "**" + text + "**"
            case .text(let text), .detail(let text): text
            case .bullet(let text): "- " + text
            case .numbered(let number, let text): "\(number). " + text
            case .check(let text, let done): (done ? "- [x] " : "- [ ] ") + text
            case .spacer: ""
            }
        }.joined(separator: "\n") + "\n"
    }

    private static func isTextColor(_ color: NSColor) -> Bool {
        color.type == .catalog && color.catalogNameComponent == NSColor.textColor.catalogNameComponent
    }
}

/// Поле заметки. Своё `NSTextView`, а не общее с ответом: щелчок по
/// галочке в начале строки ставит и снимает её, а не ставит курсор.
struct NoteEditorView: NSViewRepresentable {
    let controller: RichTextController
    var autofocus = false
    var inset = NSSize(width: 6, height: 8)
    /// Поле создано — можно загружать в него текст.
    var onAttach: (() -> Void)?
    /// Белый лист: поле светлое и в тёмной теме — системный цвет текста
    /// становится тёмным сам.
    var paper = false
    var onImage: ((Data) -> String?)?
    var placeholder = ""

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        // TextKit 1 сразу: таблицы (`NSTextTable`) его всё равно требуют,
        // а галочка ищется через `layoutManager`.
        let text = NoteTextView(usingTextLayoutManager: false)
        text.minSize = NSSize(width: 0, height: 0)
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        text.isRichText = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.importsGraphics = false
        text.allowsUndo = true
        // ⌘F — строка поиска над заметкой (`FindMenuTarget`).
        text.usesFindBar = true
        text.isIncrementalSearchingEnabled = true
        text.drawsBackground = false
        text.font = RichTextController.bodyFont
        text.textContainerInset = inset
        text.typingAttributes = [.font: RichTextController.bodyFont, .foregroundColor: NSColor.textColor]
        text.linkTextAttributes = [.foregroundColor: NSColor.linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue]
        text.delegate = controller
        text.onImage = onImage
        text.placeholder = placeholder
        text.setAccessibilityLabel(placeholder)
        text.registerForDraggedTypes(text.registeredDraggedTypes + [.fileURL, .png, .tiff])
        text.onCheckbox = { [weak controller] index in
            guard let controller, let string = controller.textView?.string as NSString?, index < string.length else { return false }
            let character = string.substring(with: NSRange(location: index, length: 1))
            return controller.replace(NSRange(location: index, length: 1), expected: character, with: character == " " ? "x" : " ")
        }
        scroll.documentView = text
        controller.textView = text
        DispatchQueue.main.async {
            onAttach?()
            if autofocus { controller.focus() }
        }
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        if let text = view.documentView as? NoteTextView {
            text.onImage = onImage
            text.placeholder = placeholder
            text.setAccessibilityLabel(placeholder)
        }
        let appearance = paper ? NSAppearance(named: .aqua) : nil
        if view.appearance != appearance { view.appearance = appearance }
    }
}

final class NoteTextView: NSTextView {
    /// Щелчок по знаку в этом месте текста: `true` — это была галочка.
    var onCheckbox: ((Int) -> Bool)?
    var onImage: ((Data) -> String?)?
    var placeholder = "" { didSet { if oldValue != placeholder { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, window?.firstResponder !== self, !placeholder.isEmpty else { return }
        let origin = textContainerOrigin
        (placeholder as NSString).draw(at: NSPoint(x: origin.x + (textContainer?.lineFragmentPadding ?? 0), y: origin.y),
                                       withAttributes: [.font: font ?? RichTextController.bodyFont, .foregroundColor: NSColor.placeholderTextColor])
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func paste(_ sender: Any?) {
        if !pasteImage(from: .general) { super.paste(sender) }
    }

    @discardableResult
    func pasteImage(from pasteboard: NSPasteboard) -> Bool {
        guard let onImage, isEditable, let image = NoteImage.png(from: pasteboard) else { return false }
        if let path = onImage(image) { insertText("\n![](\(path))\n", replacementRange: selectedRange()) }
        return true
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isEditable, onImage != nil, NoteImage.canRead(sender.draggingPasteboard) { return .copy }
        return super.draggingEntered(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if isEditable, onImage != nil, NoteImage.canRead(sender.draggingPasteboard) {
            let point = convert(sender.draggingLocation, from: nil)
            setSelectedRange(NSRange(location: characterIndexForInsertion(at: point), length: 0))
            return pasteImage(from: sender.draggingPasteboard)
        }
        return super.performDragOperation(sender)
    }

    override func insertNewline(_ sender: Any?) {
        guard selectedRanges.count == 1, !hasMarkedText(),
              let edit = MarkdownList.newline(in: string as NSString, selection: selectedRange())
        else { super.insertNewline(sender); return }
        insertText(edit.replacement, replacementRange: edit.range)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 1, event.modifierFlags.intersection([.shift, .command, .option]).isEmpty,
           let index = checkboxIndex(at: convert(event.locationInWindow, from: nil)),
           onCheckbox?(index) == true {
            return
        }
        super.mouseDown(with: event)
    }

    /// Знак под курсором — только если щёлкнули по нему самому, а не рядом.
    private func checkboxIndex(at point: NSPoint) -> Int? {
        guard let layoutManager, let textContainer, let storage = textStorage, storage.length > 0 else { return nil }
        let local = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: local, in: textContainer)
        let rect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
        guard rect.insetBy(dx: -2, dy: -1).contains(local) else { return nil }
        let index = layoutManager.characterIndexForGlyph(at: glyph)
        guard index < storage.length else { return nil }
        let source = storage.string as NSString
        let line = source.lineRange(for: NSRange(location: index, length: 0))
        let text = source.substring(with: line)
        guard text.hasPrefix("- [ ] ") || text.hasPrefix("- [x] ") || text.hasPrefix("- [X] "),
              (line.location + 2...line.location + 4).contains(index) else { return nil }
        return line.location + 3
    }
}

/// Команды вставляют непосредственно разметку, поэтому форматирование
/// читается и в других Markdown-редакторах.
struct MarkdownNoteControls: View {
    @ObservedObject var editor: RichTextController
    var visual: VisualNoteController?
    var onImage: ((Data) -> String?)?
    @ViewState private var tableOpen = false
    @ViewState private var tableColumns = 3
    @ViewState private var tableRows = 2
    @ViewState private var linkOpen = false
    @ViewState private var linkAddress = ""

    var body: some View {
        HStack(spacing: Space.xs) {
            BarIconButton(symbol: "bold", help: String(localized: "Жирный (⌘B)")) { wrap("**") }
            BarIconButton(symbol: "italic", help: String(localized: "Курсив (⌘I)")) { wrap("*") }
            BarIconButton(symbol: "strikethrough", help: String(localized: "Зачёркнутый")) { wrap("~~") }
            Menu {
                Button("Заголовок 1") { prefix("# ") }
                Button("Заголовок 2") { prefix("## ") }
                Button("Заголовок 3") { prefix("### ") }
                if let visual { Button("Обычный текст") { visual.command("heading", "p") } }
            } label: { Image(systemName: "textformat.size") }.menuStyle(.borderlessButton).fixedSize()
                .labelHelp(String(localized: "Заголовок"))
            BarIconButton(symbol: "list.bullet", help: String(localized: "Маркированный список") + " (⇧⌘8)") { prefix("- ") }
            BarIconButton(symbol: "list.number", help: String(localized: "Нумерованный список") + " (⇧⌘7)") { prefix("1. ") }
            BarIconButton(symbol: "checklist", help: String(localized: "Список дел") + " (⇧⌘9)") { prefix("- [ ] ") }
            Menu {
                Button("Цитата") { prefix("> ") }
                Button("Код") { wrap("`") }
                Button("Блок кода") { if let visual { visual.command("heading", "pre") } else { insert("\n```\n\n```\n", caretOffset: 5) } }
                Button("Ссылка") {
                    if visual != nil { linkAddress = "https://"; linkOpen = true }
                    else { insert("[" + String(localized: "Текст") + "](https://)") }
                }
                Button("Разделитель") { if let visual { visual.command("hr") } else { insert("\n---\n") } }
                Button("Тег") { insert(" #") }
                if let visual {
                    Divider()
                    Button("Добавить строку таблицы") { visual.command("tableRow") }
                    Button("Добавить столбец таблицы") { visual.command("tableColumn") }
                    Button("Удалить строку таблицы") { visual.command("deleteTableRow") }
                    Button("Удалить столбец таблицы") { visual.command("deleteTableColumn") }
                }
            } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
                .labelHelp(String(localized: "Больше форматирования"))
            BarIconButton(symbol: "tablecells", help: String(localized: "Вставить таблицу")) { tableOpen = true }
                .popover(isPresented: $tableOpen) {
                    VStack(alignment: .leading, spacing: Space.md) {
                        Stepper("Столбцы: \(tableColumns)", value: $tableColumns, in: 2...12)
                        Stepper("Строки: \(tableRows)", value: $tableRows, in: 1...20)
                        HStack { Spacer(); Button("Вставить") { table(); tableOpen = false }.buttonStyle(.borderedProminent) }
                    }.padding(Space.lg).frame(width: 230)
                }
            if let onImage {
                BarIconButton(symbol: "photo", help: String(localized: "Вставить изображение")) {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.image]
                    guard panel.runModal() == .OK, let url = panel.url, let image = NoteImage.png(from: url) else { return }
                    if let visual { _ = visual.insertImage(image) }
                    else if let path = onImage(image) { insert("\n![](\(path))\n") }
                }
            }
        }
        .buttonStyle(.borderless)
        .alert("Ссылка", isPresented: $linkOpen) {
            TextField("URL", text: $linkAddress)
            Button("Отмена", role: .cancel) {}
            Button("Вставить") { visual?.command("link", linkAddress) }
        }
    }

    private func insert(_ text: String, caretOffset: Int? = nil) {
        if let visual { visual.command("pasteText", text); return }
        guard let view = editor.textView else { return }
        let range = view.selectedRange()
        let selected = (view.string as NSString).substring(with: range)
        if editor.replace(range, expected: selected, with: text) {
            view.setSelectedRange(NSRange(location: range.location + (caretOffset ?? (text as NSString).length), length: 0))
            editor.focus()
        }
    }

    private func table() {
        let column = String(localized: "Столбец")
        if let visual { visual.table(columns: tableColumns, rows: tableRows, header: column); return }
        let header = "| " + (1...tableColumns).map { "\(column) \($0)" }.joined(separator: " | ") + " |"
        let separator = "| " + Array(repeating: "---", count: tableColumns).joined(separator: " | ") + " |"
        let row = "| " + Array(repeating: " ", count: tableColumns).joined(separator: " | ") + " |"
        insert("\n" + ([header, separator] + Array(repeating: row, count: tableRows)).joined(separator: "\n") + "\n")
    }

    private func wrap(_ marker: String) {
        NoteFormatting(editor: editor, visual: visual).wrap(marker)
    }

    private func prefix(_ marker: String) {
        NoteFormatting(editor: editor, visual: visual).prefix(marker)
    }
}

/// Панель и клавиатура должны вставлять одну и ту же разметку.
/// В одном окне могут одновременно быть заметка, ответ и чат, поэтому
/// сочетания обрабатывает только редактор с курсором.
@MainActor
struct NoteFormatting {
    let editor: RichTextController?
    let visual: VisualNoteController?

    static let lists: [(combo: KeyCombo, title: String, marker: String)] = [
        (KeyCombo("7", [.command, .shift]), String(localized: "Нумерованный список"), "1. "),
        (KeyCombo("8", [.command, .shift]), String(localized: "Маркированный список"), "- "),
        (KeyCombo("9", [.command, .shift]), String(localized: "Список дел"), "- [ ] "),
    ]

    static func handle(_ event: NSEvent) -> Bool {
        let flags = KeyCombo.Modifiers(event.modifierFlags)
        guard flags == .command || flags == [.command, .shift], let window = event.window,
              window.isKeyWindow, window.attachedSheet == nil, let key = event.commandKey else { return false }
        let format: Self
        if let source = window.firstResponder as? NoteTextView, source.isEditable, !source.hasMarkedText(),
           let editor = source.delegate as? RichTextController {
            format = Self(editor: editor, visual: nil)
        } else if let visual = VisualNoteWebView.focused(in: window)?.editor {
            format = Self(editor: nil, visual: visual)
        } else { return false }
        if flags == .command, key == "b" || key == "i" {
            if !event.isARepeat { format.wrap(key == "b" ? "**" : "*") }
        } else if let list = lists.first(where: { $0.combo == KeyCombo(key, flags) }) {
            if !event.isARepeat { format.prefix(list.marker) }
        } else { return false }
        return true
    }

    func wrap(_ marker: String) {
        if let visual {
            let command = ["**": "bold", "*": "italic", "~~": "strikeThrough", "`": "code"][marker] ?? "bold"
            visual.command(command, String(localized: "Текст")); return
        }
        guard let editor, let view = editor.textView else { return }
        let range = view.selectedRange()
        let selected = (view.string as NSString).substring(with: range)
        if editor.replace(range, expected: selected, with: marker + selected + marker) {
            view.setSelectedRange(NSRange(location: range.location + marker.count, length: range.length))
            editor.focus()
        }
    }

    func prefix(_ marker: String) {
        if let visual {
            switch marker {
            case "- ": visual.command("insertUnorderedList")
            case "1. ": visual.command("insertOrderedList")
            case "- [ ] ": visual.command("check")
            case "> ": visual.command("heading", "blockquote")
            default: visual.command("heading", "h\(marker.filter { $0 == "#" }.count)")
            }; return
        }
        guard let editor, let view = editor.textView else { return }
        let source = view.string as NSString
        let range = source.paragraphRange(for: view.selectedRange())
        let selected = source.substring(with: range)
        let lines = selected.components(separatedBy: "\n")
        let changed = lines.enumerated().map { index, line in
            index == lines.count - 1 && line.isEmpty && lines.count > 1 ? line : (marker == "1. " ? "\(index + 1). " : marker) + line
        }.joined(separator: "\n")
        if editor.replace(range, expected: selected, with: changed) {
            // Следующий ввод продолжает пункт, не заменяя выделенную строку.
            let length = (changed as NSString).length
            view.setSelectedRange(NSRange(location: range.location + length - (changed.hasSuffix("\n") ? 1 : 0), length: 0))
            editor.focus()
        }
    }
}
