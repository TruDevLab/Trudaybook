import AppKit
import SwiftUI
import UniformTypeIdentifiers
import TrudaybookCore

/// Правка оформленного текста ответа поверх `NSTextView`.
///
/// Правки применяются прямо к полю, а не к копии текста: у `NSTextView`
/// своя отмена (⌘Z) и свои выделения, и вторая копия рядом с ними
/// однажды разошлась бы (так уже было в Trunook).
@MainActor
final class RichTextController: NSObject, ObservableObject, NSTextViewDelegate {
    static let bodyFont = NSFont.systemFont(ofSize: 13)
    /// Выделение в поле — видно на любом фоне окна, в светлой и тёмной теме.
    static let selectionColor = NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSColor.controlAccentColor.withAlphaComponent(dark ? 0.6 : 0.4)
    }

    weak var textView: NSTextView? {
        didSet {
            if textView !== oldValue {
                (oldValue as? PastingTextView)?.enableCompletion(false)
                (textView as? PastingTextView)?.enableCompletion(completionProvider != nil)
                undo = UndoManager()
                refreshFormat()
            }
        }
    }
    /// Своя история отмены у поля, а не общая у окна. `NSUndoManager` не
    /// держит то, что отменяет: шаги закрытого ответа оставались в истории
    /// окна, и ⌘Z после отправки звал уже удалённый текст — приложение падало.
    /// Новое поле — новая история: старая уходит вместе со старым полем.
    private var undo = UndoManager()

    func undoManager(for view: NSTextView) -> UndoManager? { undo }

    /// Текст поправил человек (или вставка с отменой) — для сохранения
    /// заметки. Загрузка через `load` сюда не приходит.
    var onChange: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    /// Провайдер меняется и при переходе к другому письму в том же поле.
    var completionProvider: (@MainActor (String) async -> String?)? {
        didSet { (textView as? PastingTextView)?.enableCompletion(completionProvider != nil) }
    }

    private var completion: MailCompletionDisplay? { (textView as? PastingTextView)?.mailCompletion }
    var visibleCompletion: String? { completion?.visibleText }
    func dismissCompletion() { completion?.dismiss() }

    /// Правка выделенного моделью — пункт «ИИ» в меню правой кнопки.
    /// `nil` — пункта нет (заметки, выключенный ИИ).
    var onRewrite: ((ModelPrompts.Rewrite) -> Void)?
    /// Выделено ли что-то — для кнопки ИИ над полем.
    @Published private(set) var hasSelection = false

    struct FormatState: Equatable {
        var family: String? = ""
        var size: CGFloat? = RichTextHTML.bodySize
        var bold = false
        var italic = false
        var underline = false
        var strike = false
        var linked = false
        var lineSpacing: CGFloat? = 1
        var alignment: NSTextAlignment? = .natural
        var list: ListKind?
        var foreground: NSColor?
        var background: NSColor?
        var mixedForeground = false
        var mixedBackground = false
    }

    @Published private(set) var format = FormatState()

    /// Курсор использует атрибуты набора, выделение — общие свойства всех его частей.
    /// Публикация только при изменении стиля, чтобы набор текста не обновлял панель.
    private func refreshFormat() {
        guard let view = textView, let storage = view.textStorage else { return }
        let range = view.selectedRange()
        let manager = NSFontManager.shared

        func state(_ attributes: [NSAttributedString.Key: Any]) -> FormatState {
            let font = attributes[.font] as? NSFont ?? Self.bodyFont
            let family = font.familyName ?? ""
            let system = family.hasPrefix(".") || family == NSFont.systemFont(ofSize: font.pointSize).familyName
            let traits = manager.traits(of: font)
            let foreground = attributes[.foregroundColor] as? NSColor
            let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle
            return FormatState(family: system ? "" : family, size: font.pointSize,
                               bold: traits.contains(.boldFontMask), italic: traits.contains(.italicFontMask),
                               underline: (attributes[.underlineStyle] as? Int ?? 0) != 0,
                               strike: (attributes[.strikethroughStyle] as? Int ?? 0) != 0,
                               linked: attributes[.link] != nil,
                               lineSpacing: max(paragraph?.lineHeightMultiple ?? 1, 1),
                               alignment: paragraph?.alignment ?? .natural,
                               foreground: foreground == NSColor.textColor ? nil : foreground,
                               background: attributes[.backgroundColor] as? NSColor)
        }

        var next = state(view.typingAttributes)
        if range.length > 0, NSMaxRange(range) <= storage.length {
            next = state(storage.attributes(at: range.location, effectiveRange: nil))
            storage.enumerateAttributes(in: range) { attributes, _, _ in
                let other = state(attributes)
                if next.family != other.family { next.family = nil }
                if next.size != other.size { next.size = nil }
                next.bold = next.bold && other.bold
                next.italic = next.italic && other.italic
                next.underline = next.underline && other.underline
                next.strike = next.strike && other.strike
                next.linked = next.linked && other.linked
                if next.lineSpacing != other.lineSpacing { next.lineSpacing = nil }
                if next.alignment != other.alignment { next.alignment = nil }
                if next.foreground != other.foreground { next.foreground = nil; next.mixedForeground = true }
                if next.background != other.background { next.background = nil; next.mixedBackground = true }
            }
        }
        let string = storage.string as NSString
        if NSMaxRange(range) <= string.length {
            let paragraphs = string.paragraphRange(for: range)
            var kinds: [ListKind?] = []
            string.enumerateSubstrings(in: paragraphs, options: [.byParagraphs]) { line, _, _, _ in
                kinds.append(ListKind.allCases.first { Self.marker(in: line ?? "", kind: $0) != nil })
            }
            if let first = kinds.first, kinds.allSatisfy({ $0 == first }) { next.list = first }
        }
        if next != format { format = next }
    }

    var attributed: NSAttributedString {
        textView.map { NSAttributedString(attributedString: $0.attributedString()) } ?? NSAttributedString()
    }

    func focus() {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
    }

    /// Подпись в конце письма: вставить или заменить прежнюю (сменили ящик
    /// «от»). Если прежнюю подпись в тексте уже правили руками — не трогать
    /// её, а новую не добавлять: человек пишет свою.
    /// Подпись с оформлением и картинками; `old` — прежняя подпись простым
    /// текстом (`string` вставленной), по нему её и находят в конце письма.
    func setSignature(_ new: NSAttributedString, replacing old: String?) {
        guard let textView, let storage = textView.textStorage else { return }
        let attributes: [NSAttributedString.Key: Any] = [.font: Self.bodyFont, .foregroundColor: NSColor.textColor]
        func block(_ text: NSAttributedString) -> NSAttributedString {
            guard text.length > 0 else { return NSAttributedString() }
            let result = NSMutableAttributedString(string: "\n\n", attributes: attributes)
            result.append(text)
            return result
        }
        let current = storage.string as NSString
        if let old, !old.isEmpty {
            let previous = ("\n\n" + old) as NSString
            guard current.hasSuffix(previous as String) else { return }
            let range = NSRange(location: current.length - previous.length, length: previous.length)
            edit(range) { storage.replaceCharacters(in: range, with: block(new)) }
        } else if new.length > 0 {
            let range = NSRange(location: current.length, length: 0)
            edit(range) { storage.replaceCharacters(in: range, with: block(new)) }
        }
        // Писать — с начала, над подписью.
        textView.setSelectedRange(NSRange(location: 0, length: 0))
    }

    /// Начальный текст черновика — например, подготовленный помощником
    /// Trunook. Только в пустое поле: при повторном появлении окна ответа
    /// текст не должен задвоиться.
    func prefill(_ text: String) {
        guard let textView, let storage = textView.textStorage, storage.length == 0, !text.isEmpty else { return }
        let attributes: [NSAttributedString.Key: Any] = [.font: Self.bodyFont, .foregroundColor: NSColor.textColor]
        storage.setAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    /// Шаблон ответа — в начало письма, над уже написанным и подписью,
    /// с отменой по ⌘Z: человек может вернуть всё как было.
    func insertTemplate(_ text: String) {
        guard let textView, let storage = textView.textStorage, !text.isEmpty else { return }
        let attributes: [NSAttributedString.Key: Any] = [.font: Self.bodyFont, .foregroundColor: NSColor.textColor]
        // Пустое письмо с подписью начинается с «\n\n» подписи — отступ уже есть.
        let separator = storage.length == 0 || storage.string.hasPrefix("\n") ? "" : "\n\n"
        let range = NSRange(location: 0, length: 0)
        edit(range) { storage.replaceCharacters(in: range, with: NSAttributedString(string: text + separator, attributes: attributes)) }
        let blank = (text as NSString).range(of: #"\[[^\]\n]{1,60}\]"#, options: .regularExpression)
        let start = blank.location == NSNotFound ? NSRange(location: 0, length: 0) : blank
        textView.setSelectedRange(start)
        textView.scrollRangeToVisible(start)
    }

    /// Заменить весь текст — заметка другого дня. Без отмены: ⌘Z не должен
    /// возвращать заметку соседнего дня.
    func load(_ text: NSAttributedString) {
        guard let textView, let storage = textView.textStorage else { return }
        dismissCompletion()
        storage.setAttributedString(text)
        undo.removeAllActions()
        textView.typingAttributes = [.font: Self.bodyFont, .foregroundColor: NSColor.textColor]
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        refreshFormat()
    }

    /// Вставить собранный текст (повестку, итоги) с отменой по ⌘Z.
    func insert(_ text: NSAttributedString, at location: Int) {
        guard let textView, let storage = textView.textStorage else { return }
        let range = NSRange(location: min(location, storage.length), length: 0)
        edit(range) { storage.replaceCharacters(in: range, with: text) }
        textView.setSelectedRange(NSRange(location: range.location + text.length, length: 0))
        textView.scrollRangeToVisible(NSRange(location: range.location, length: 0))
    }

    // MARK: - Правка моделью

    /// Пока модель работает, человек может поменять только оформление или
    /// открыть другой редактор с тем же текстом. Сравнения строк недостаточно.
    struct RewriteTarget {
        let range: NSRange
        fileprivate let original: NSAttributedString
        fileprivate weak var view: NSTextView?
        var text: String { original.string }
    }

    /// Модель видит только текст. Она не вернёт адрес за названием ссылки,
    /// картинку или границы ячеек, поэтому не отдаём ей такие фрагменты.
    func rewriteTarget(in range: NSRange? = nil) -> RewriteTarget? {
        guard let view = textView, view.isEditable, !view.hasMarkedText(), let storage = view.textStorage,
              range != nil || view.selectedRanges.count == 1 else { return nil }
        let range = range ?? view.selectedRange()
        guard range.length > 0, range.location >= 0, range.location <= storage.length - range.length,
              Range(range, in: storage.string) != nil else { return nil }
        var safe = true
        storage.enumerateAttributes(in: range) { attributes, _, stop in
            let style = attributes[.paragraphStyle] as? NSParagraphStyle
            if attributes[.link] != nil || attributes[.attachment] != nil || style?.textBlocks.isEmpty == false {
                safe = false
                stop.pointee = true
            }
        }
        guard safe else { return nil }
        let original = storage.attributedSubstring(from: range)
        guard !original.string.contains("\u{fffc}"),
              !original.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return RewriteTarget(range: range, original: original, view: view)
    }

    func replace(_ target: RewriteTarget, with text: String) -> Bool {
        guard let view = textView, view === target.view, view.isEditable, !view.hasMarkedText(),
              let storage = view.textStorage, NSMaxRange(target.range) <= storage.length,
              storage.attributedSubstring(from: target.range).isEqual(to: target.original),
              !text.contains("\u{fffc}"), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if target.text == text { return true }
        return replace(target.range, with: Self.formattedRewrite(text, from: target.original))
    }

    /// У неизменённых слов остаются их шрифты, подсветка и параметры абзаца.
    /// Замена обычной строкой наследует оформление на месте исправления.
    private static func formattedRewrite(_ text: String, from original: NSAttributedString) -> NSAttributedString {
        let all = NSRange(location: 0, length: original.length)
        var run = NSRange()
        let attributes = original.attributes(at: 0, longestEffectiveRange: &run, in: all)
        if run == all { return NSAttributedString(string: text, attributes: attributes) }

        let source = original.string
        let tokens = #/\s+|\w+|./#
        let before = source.ranges(of: tokens)
        let after = text.ranges(of: tokens)
        let changes = after.map { text[$0] }.difference(from: before.map { source[$0] })
        var removed = IndexSet(), inserted = IndexSet()
        for change in changes {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        // Идём с конца, чтобы индексы ещё не заменённых слов не смещались.
        let result = NSMutableAttributedString(attributedString: original)
        var oldEnd = source.endIndex, newEnd = text.endIndex
        func update(from oldStart: String.Index, to newStart: String.Index) {
            guard oldStart != oldEnd || newStart != newEnd else { return }
            result.replaceCharacters(in: NSRange(oldStart..<oldEnd, in: source), with: String(text[newStart..<newEnd]))
        }
        let oldWords = before.indices.reversed().filter { !removed.contains($0) }
        let newWords = after.indices.reversed().filter { !inserted.contains($0) }
        for (old, new) in zip(oldWords, newWords) {
            update(from: before[old].upperBound, to: after[new].upperBound)
            oldEnd = before[old].lowerBound
            newEnd = after[new].lowerBound
        }
        update(from: source.startIndex, to: text.startIndex)
        return result
    }

    /// В исходнике Markdown команды вставляют разметку и в пустое выделение.
    func replace(_ range: NSRange, expected: String, with text: String) -> Bool {
        guard let view = textView, let storage = view.textStorage, NSMaxRange(range) <= storage.length,
              (storage.string as NSString).substring(with: range) == expected else { return false }
        // Шрифт и цвет — как у начала выделенного: правка не должна
        // перекрашивать письмо в чужой цвет или размер.
        var attributes: [NSAttributedString.Key: Any] = [.font: Self.bodyFont, .foregroundColor: NSColor.textColor]
        if range.length > 0 {
            let first = storage.attributes(at: range.location, effectiveRange: nil)
            if let font = first[.font] as? NSFont {
                attributes[.font] = NSFontManager.shared.convert(font, toNotHaveTrait: [.boldFontMask, .italicFontMask])
            }
            if let color = first[.foregroundColor] { attributes[.foregroundColor] = color }
        }
        return replace(range, with: NSAttributedString(string: text, attributes: attributes))
    }

    private func replace(_ range: NSRange, with replacement: NSAttributedString) -> Bool {
        guard let view = textView, let storage = view.textStorage,
              edit(range, { storage.replaceCharacters(in: range, with: replacement) }) else { return false }
        let replaced = NSRange(location: range.location, length: replacement.length)
        view.setSelectedRange(replaced)
        view.scrollRangeToVisible(replaced)
        return true
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        completion?.selectionChanged()
        onSelectionChange?()
        let selected = (textView?.selectedRange().length ?? 0) > 0
        if selected != hasSelection { hasSelection = selected }
        refreshFormat()
    }

    func textViewDidChangeTypingAttributes(_ notification: Notification) { refreshFormat() }

    /// Общий делегат для писем и Markdown-заметок. Создание из выделения
    /// доступно даже при выключенной модели.
    func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
        if view.selectedRange().length > 0 { CaptureSources.addCommand(to: menu, for: view) }
        guard onRewrite != nil, rewriteTarget() != nil else { return menu }
        let submenu = NSMenu()
        for action in ModelPrompts.Rewrite.allCases {
            let item = NSMenuItem(title: action.title, action: #selector(rewriteFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action.rawValue
            item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
            submenu.addItem(item)
        }
        let root = NSMenuItem(title: String(localized: "ИИ"), action: nil, keyEquivalent: "")
        root.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        root.submenu = submenu
        menu.insertItem(root, at: 0)
        menu.insertItem(.separator(), at: 1)
        return menu
    }

    @objc private func rewriteFromMenu(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let action = ModelPrompts.Rewrite(rawValue: raw) else { return }
        onRewrite?(action)
    }

    // MARK: - Цвет и выделение

    /// Цвет текста выделенного (или того, что будет набрано). `nil` — обычный:
    /// системный цвет текста, он сам светлеет в тёмной теме.
    func setTextColor(_ color: NSColor?) {
        apply(.foregroundColor, color ?? NSColor.textColor)
    }

    /// Выделение маркером. `nil` — снять.
    func setHighlight(_ color: NSColor?) {
        apply(.backgroundColor, color)
    }

    private func apply(_ key: NSAttributedString.Key, _ value: Any?) {
        guard let view = textView, let storage = view.textStorage else { return }
        let range = view.selectedRange()
        if range.length == 0 {
            if let value { view.typingAttributes[key] = value } else { view.typingAttributes.removeValue(forKey: key) }
            refreshFormat()
            focus()
            return
        }
        edit(range) {
            if let value { storage.addAttribute(key, value: value, range: range) } else { storage.removeAttribute(key, range: range) }
        }
    }

    // MARK: - Таблица

    /// Таблица в месте курсора: ячейки — абзацы с `NSTextTableBlock`, как в
    /// TextEdit; по ним ходят стрелками, текст в ячейках правится как обычно.
    func insertTable(rows: Int, columns: Int) {
        guard let view = textView, let storage = view.textStorage else { return }
        let table = NSTextTable()
        table.numberOfColumns = columns
        table.layoutAlgorithm = .automaticLayoutAlgorithm
        table.collapsesBorders = true
        let result = NSMutableAttributedString()
        let location = view.selectedRange().location
        // Таблица начинается с новой строки.
        if location > 0, (storage.string as NSString).character(at: location - 1) != 0x0A {
            result.append(NSAttributedString(string: "\n", attributes: [.font: Self.bodyFont]))
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let block = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
                block.setWidth(1, type: .absoluteValueType, for: .border)
                block.setBorderColor(NSColor.separatorColor)
                block.setWidth(5, type: .absoluteValueType, for: .padding)
                if row == 0 { block.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.12) }
                let style = NSMutableParagraphStyle()
                style.textBlocks = [block]
                let font = row == 0 ? NSFontManager.shared.convert(Self.bodyFont, toHaveTrait: .boldFontMask) : Self.bodyFont
                result.append(NSAttributedString(string: "\n", attributes: [
                    .font: font, .foregroundColor: NSColor.textColor, .paragraphStyle: style,
                ]))
            }
        }
        // После таблицы — обычный абзац, чтобы было куда писать дальше.
        result.append(NSAttributedString(string: "\n", attributes: [.font: Self.bodyFont, .foregroundColor: NSColor.textColor]))
        let range = NSRange(location: location, length: 0)
        edit(range) { storage.replaceCharacters(in: range, with: result) }
        view.setSelectedRange(NSRange(location: location + (result.string.hasPrefix("\n\n") ? 1 : 0), length: 0))
    }

    // MARK: - Картинка

    /// Файлы из буфера, которые не картинки, — вложениями письма. `nil` —
    /// поле без вложений (подпись): такие файлы вставляются как обычно.
    var onPasteFiles: (([URL]) -> Void)?

    /// ⌘V. Снимок экрана в буфере (⌃⇧⌘4) и картинка из Просмотра —
    /// картинкой в текст; файлы из Finder: картинки — в текст, остальное —
    /// вложениями. Раньше поле без графики вставляло вместо них имя или
    /// путь файла. `false` — вставить как обычно.
    func pasteSpecial(from board: NSPasteboard) -> Bool {
        let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !urls.isEmpty {
            var files: [URL] = []
            for url in urls {
                let isImage = UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
                if !(isImage && insertImage(from: url)) { files.append(url) }
            }
            guard !files.isEmpty else { return true }
            guard let onPasteFiles else { return files.count < urls.count }
            onPasteFiles(files)
            return true
        }
        // Текст с оформлением (страница, письмо) — обычной вставкой: картинка
        // в нём бывает лишь копией того же, что уже есть текстом.
        guard board.availableType(from: [.rtfd, .rtf, .html]) == nil,
              board.availableType(from: [.png, .tiff]) != nil,
              let image = NSImage(pasteboard: board) else { return false }
        return insertImage(image)
    }

    /// Картинка из файла — в место курсора (подпись с логотипом). Пережимается:
    /// не шире 600 точек, на экране и в письме — до 300; метаданные снимка
    /// (а в фото бывают координаты съёмки) при этом не переносятся.
    @discardableResult
    func insertImage(from url: URL) -> Bool {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 20_000_000,
              let image = NSImage(contentsOf: url) else { return false }
        return insertImage(image)
    }

    @discardableResult
    func insertImage(_ image: NSImage) -> Bool {
        guard let view = textView, let storage = view.textStorage,
              let encoded = Self.encodeImage(image) else { return false }
        let wrapper = FileWrapper(regularFileWithContents: encoded.data)
        wrapper.preferredFilename = "image." + encoded.ext
        let attachment = NSTextAttachment(fileWrapper: wrapper)
        let scale = min(1, 300 / max(encoded.size.width, 1))
        attachment.bounds = CGRect(x: 0, y: 0, width: (encoded.size.width * scale).rounded(),
                                   height: (encoded.size.height * scale).rounded())
        let piece = NSMutableAttributedString(attachment: attachment)
        piece.addAttributes([.font: Self.bodyFont, .foregroundColor: NSColor.textColor], range: NSRange(location: 0, length: piece.length))
        let range = view.selectedRange()
        edit(range) { storage.replaceCharacters(in: range, with: piece) }
        view.setSelectedRange(NSRange(location: range.location + piece.length, length: 0))
        return true
    }

    /// Картинка заново: PNG (с прозрачностью) или JPEG, до 600 точек в ширину.
    /// `size` — размер в точках экрана.
    static func encodeImage(_ image: NSImage) -> (data: Data, ext: String, size: CGSize)? {
        let pixels = image.representations.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) }
            .max { $0.width < $1.width } ?? image.size
        let source = pixels.width > 0 ? pixels : image.size
        guard source.width > 0, source.height > 0 else { return nil }
        let scale = min(1, 600 / source.width)
        let width = Int((source.width * scale).rounded()), height = max(Int((source.height * scale).rounded()), 1)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        let transparent = image.representations.contains { $0.hasAlpha }
        let data = transparent
            ? bitmap.representation(using: .png, properties: [:])
            : bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.88])
        guard let data else { return nil }
        // На экране — вдвое меньше точек: снимок экрана Retina иначе вдвое крупнее.
        let points = image.size.width > 0 ? image.size : CGSize(width: width, height: height)
        let fit = min(1, CGFloat(width) / max(points.width, 1))
        return (data, transparent ? "png" : "jpg", CGSize(width: points.width * fit, height: points.height * fit))
    }

    // MARK: - Шрифт и размер

    /// Шрифт выделенного (или того, что будет набрано); `nil` — обычный,
    /// системный. Жирный и курсив остаются.
    func setFontFamily(_ family: String?) {
        let manager = NSFontManager.shared
        convertFonts { font in
            guard let family else {
                let traits = manager.traits(of: font).intersection([.boldFontMask, .italicFontMask])
                return manager.convert(NSFont.systemFont(ofSize: font.pointSize), toHaveTrait: traits)
            }
            return manager.convert(font, toFamily: family)
        }
    }

    /// Размер выделенного — у каждого куска свой шрифт, меняется только размер.
    func setFontSize(_ size: CGFloat) {
        convertFonts { NSFontManager.shared.convert($0, toSize: size) }
    }

    private func convertFonts(_ transform: (NSFont) -> NSFont) {
        guard let view = textView, let storage = view.textStorage else { return }
        let range = view.selectedRange()
        guard range.length > 0 else {
            view.typingAttributes[.font] = transform(view.typingAttributes[.font] as? NSFont ?? Self.bodyFont)
            refreshFormat()
            focus()
            return
        }
        edit(range) {
            storage.enumerateAttribute(.font, in: range) { value, sub, _ in
                storage.addAttribute(.font, value: transform(value as? NSFont ?? Self.bodyFont), range: sub)
            }
        }
    }

    // MARK: - Начертания

    func toggleBold() { toggle(.boldFontMask) }
    func toggleItalic() { toggle(.italicFontMask) }

    private func toggle(_ trait: NSFontTraitMask) {
        guard let view = textView, let storage = view.textStorage else { return }
        let manager = NSFontManager.shared
        let range = view.selectedRange()
        func converted(_ font: NSFont, remove: Bool) -> NSFont {
            remove ? manager.convert(font, toNotHaveTrait: trait) : manager.convert(font, toHaveTrait: trait)
        }
        // Без выделения — меняем то, чем будет набираться дальше.
        guard range.length > 0 else {
            let font = view.typingAttributes[.font] as? NSFont ?? Self.bodyFont
            view.typingAttributes[.font] = converted(font, remove: manager.traits(of: font).contains(trait))
            refreshFormat()
            focus()
            return
        }
        refreshFormat()
        let remove = trait == .boldFontMask ? format.bold : format.italic
        edit(range) {
            storage.enumerateAttribute(.font, in: range) { value, sub, _ in
                storage.addAttribute(.font, value: converted(value as? NSFont ?? Self.bodyFont, remove: remove), range: sub)
            }
        }
    }

    func toggleUnderline() {
        refreshFormat()
        apply(.underlineStyle, format.underline ? nil : NSUnderlineStyle.single.rawValue)
    }

    func toggleStrike() {
        refreshFormat()
        apply(.strikethroughStyle, format.strike ? nil : NSUnderlineStyle.single.rawValue)
    }

    // MARK: - Абзац

    func setAlignment(_ alignment: NSTextAlignment) {
        changeParagraph { $0.alignment = alignment }
    }

    func changeIndent(by delta: CGFloat) {
        changeParagraph {
            $0.headIndent = min(max($0.headIndent + delta, 0), 240)
            $0.firstLineHeadIndent = min(max($0.firstLineHeadIndent + delta, 0), 240)
        }
    }

    func setLineSpacing(_ multiple: CGFloat) {
        changeParagraph { $0.lineHeightMultiple = multiple }
    }

    func resetParagraph() {
        changeParagraph {
            $0.alignment = .natural
            $0.headIndent = 0
            $0.firstLineHeadIndent = 0
            $0.lineHeightMultiple = 0
        }
    }

    private func changeParagraph(_ transform: (NSMutableParagraphStyle) -> Void) {
        guard let view = textView, let storage = view.textStorage else { return }
        let paragraphs = (storage.string as NSString).paragraphRange(for: view.selectedRange())
        func updated(_ value: Any?) -> NSMutableParagraphStyle {
            let style = (value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
            transform(style)
            return style
        }
        let typingStyle = updated(view.typingAttributes[.paragraphStyle])
        if paragraphs.length > 0 {
            edit(paragraphs) {
                storage.enumerateAttribute(.paragraphStyle, in: paragraphs) { value, range, _ in
                    storage.addAttribute(.paragraphStyle, value: updated(value), range: range)
                }
            }
        }
        view.typingAttributes[.paragraphStyle] = typingStyle
        refreshFormat()
        focus()
    }

    /// Сброс оформления сохраняет текст, ссылки, вложения и структуру таблиц.
    func clearFormatting() {
        guard let view = textView, let storage = view.textStorage else { return }
        let range = view.selectedRange()
        func plain(_ attributes: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
            var result: [NSAttributedString.Key: Any] = [.font: Self.bodyFont, .foregroundColor: NSColor.textColor]
            for key in [NSAttributedString.Key.link, .attachment, .paragraphStyle] {
                result[key] = attributes[key]
            }
            return result
        }
        if range.length > 0 {
            edit(range) {
                storage.enumerateAttributes(in: range) { attributes, run, _ in
                    storage.setAttributes(plain(attributes), range: run)
                }
            }
        }
        view.typingAttributes = plain(view.typingAttributes)
        refreshFormat()
        focus()
    }

    struct LinkTarget {
        let range: NSRange
        let address: String
        let text: String
    }

    func linkTarget() -> LinkTarget {
        guard let view = textView, let storage = view.textStorage else {
            return LinkTarget(range: NSRange(location: 0, length: 0), address: "", text: "")
        }
        var range = view.selectedRange()
        var address = ""
        if range.location < storage.length {
            var effective = NSRange()
            let link = storage.attribute(.link, at: range.location, effectiveRange: &effective)
            if let link, range.length == 0 || NSMaxRange(range) <= NSMaxRange(effective) {
                address = (link as? URL)?.absoluteString ?? link as? String ?? ""
                if range.length == 0 { range = effective }
            }
        }
        return LinkTarget(range: range, address: address, text: (storage.string as NSString).substring(with: range))
    }

    /// Адрес и отображаемый текст редактируются отдельно. При вставке без
    /// выделения можно оставить текст пустым — будет показан сам адрес.
    @discardableResult
    func applyLink(_ address: String, displayedText: String, target: LinkTarget) -> Bool {
        guard let view = textView, let storage = view.textStorage, NSMaxRange(target.range) <= storage.length,
              (storage.string as NSString).substring(with: target.range) == target.text else { return false }
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            guard target.range.length > 0 else { return false }
            edit(target.range) { storage.removeAttribute(.link, range: target.range) }
            focus()
            return true
        }
        let raw = URL(string: trimmed).flatMap { $0.scheme == nil ? nil : $0 } ?? URL(string: "https://" + trimmed)
        guard let url = raw, let scheme = url.scheme?.lowercased(),
              ["http", "https", "mailto"].contains(scheme),
              scheme == "mailto" ? !url.path.isEmpty : !(url.host ?? "").isEmpty else { return false }
        let title = displayedText.isEmpty ? (target.text.isEmpty ? trimmed : target.text) : displayedText
        if title == target.text, target.range.length > 0 {
            edit(target.range) { storage.addAttribute(.link, value: url, range: target.range) }
        } else {
            var attributes = target.range.length > 0 ? storage.attributes(at: target.range.location, effectiveRange: nil) : view.typingAttributes
            attributes.removeValue(forKey: .attachment)
            attributes[.link] = url
            let text = NSAttributedString(string: title, attributes: attributes)
            edit(target.range) { storage.replaceCharacters(in: target.range, with: text) }
            view.setSelectedRange(NSRange(location: target.range.location + text.length, length: 0))
            view.typingAttributes.removeValue(forKey: .link)
        }
        refreshFormat()
        focus()
        return true
    }

    // MARK: - Заголовок

    static let headingFont = NSFont.systemFont(ofSize: 16, weight: .bold)

    /// Строки выделения — заголовком или обратно обычным текстом. Жирный,
    /// а не полужирный: RTF заметки хранит только «жирный», и полужирный
    /// после перезапуска стал бы обычным.
    func setHeading(size: CGFloat?) {
        guard let view = textView, let storage = view.textStorage else { return }
        let font = size.map { NSFont.boldSystemFont(ofSize: $0) } ?? Self.bodyFont
        let paragraphs = (storage.string as NSString).paragraphRange(for: view.selectedRange())
        if paragraphs.length > 0 {
            edit(paragraphs) { storage.addAttribute(.font, value: font, range: paragraphs) }
        }
        view.typingAttributes[.font] = font
        refreshFormat()
        focus()
    }

    func toggleHeading() {
        refreshFormat()
        setHeading(size: (format.size ?? Self.bodyFont.pointSize) > Self.bodyFont.pointSize ? nil : 16)
    }

    // MARK: - Списки

    enum ListKind: CaseIterable, Equatable {
        case bullet, numbered, check
    }

    /// Списки — метками в начале строк («• », «1. »): их видно и в тексте,
    /// и в текстовой копии письма, а в HTML они становятся `<ul>`/`<ol>`.
    func toggleList(numbered: Bool) {
        toggleList(numbered ? .numbered : .bullet)
    }

    /// Пункты с галочкой «☐ »/«☑ » — в заметке: дела и напоминания дня.
    /// Галочка ставится щелчком (`NoteTextView`).
    func toggleList(_ kind: ListKind) { changeList(kind) }

    func removeList() { changeList(nil) }

    private func changeList(_ kind: ListKind?) {
        guard let view = textView, let storage = view.textStorage else { return }
        let string = view.string as NSString
        let paragraphs = string.paragraphRange(for: view.selectedRange())
        var lines: [NSRange] = []
        string.enumerateSubstrings(in: paragraphs, options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
            lines.append(range)
        }
        if lines.isEmpty { lines = [NSRange(location: paragraphs.location, length: 0)] }

        let remove = kind.map { requested in
            lines.allSatisfy { Self.marker(in: string.substring(with: $0), kind: requested) != nil }
        } ?? true
        edit(paragraphs) {
            // С конца, чтобы вставки не сдвигали ещё не тронутые строки.
            for (index, line) in lines.enumerated().reversed() {
                let text = string.substring(with: line)
                let existing = Self.anyMarker(in: text)
                let attributes = storage.length > 0
                    ? storage.attributes(at: min(line.location, storage.length - 1), effectiveRange: nil)
                    : [.font: Self.bodyFont]
                if let existing {
                    storage.replaceCharacters(in: NSRange(location: line.location, length: (existing as NSString).length), with: "")
                }
                if !remove, let kind {
                    let marker = switch kind {
                    case .numbered: "\(index + 1). "
                    case .bullet: RichTextHTML.bullet
                    case .check: NoteMarkers.unchecked
                    }
                    storage.insert(NSAttributedString(string: marker, attributes: attributes), at: line.location)
                }
            }
        }
    }

    static func marker(in line: String, numbered: Bool) -> String? {
        marker(in: line, kind: numbered ? .numbered : .bullet)
    }

    static func marker(in line: String, kind: ListKind) -> String? {
        switch kind {
        case .numbered:
            guard let range = line.range(of: #"^\d+\. "#, options: .regularExpression) else { return nil }
            return String(line[range])
        case .bullet:
            return line.hasPrefix(RichTextHTML.bullet) ? RichTextHTML.bullet : nil
        case .check:
            if line.hasPrefix(NoteMarkers.unchecked) { return NoteMarkers.unchecked }
            return line.hasPrefix(NoteMarkers.checked) ? NoteMarkers.checked : nil
        }
    }

    static func anyMarker(in line: String) -> String? {
        marker(in: line, kind: .numbered) ?? marker(in: line, kind: .bullet) ?? marker(in: line, kind: .check)
    }

    /// Щелчок по галочке в начале строки: ☐ ↔ ☑. `false` — там не галочка.
    func toggleCheckbox(at index: Int) -> Bool {
        guard let view = textView, let storage = view.textStorage, index < storage.length else { return false }
        let string = storage.string as NSString
        let paragraph = string.paragraphRange(for: NSRange(location: index, length: 0))
        guard index == paragraph.location else { return false }
        let box = string.substring(with: NSRange(location: index, length: 1))
        let replacement: String
        switch box {
        case "☐": replacement = "☑"
        case "☑": replacement = "☐"
        default: return false
        }
        let range = NSRange(location: index, length: 1)
        let attributes = storage.attributes(at: index, effectiveRange: nil)
        edit(range) { storage.replaceCharacters(in: range, with: NSAttributedString(string: replacement, attributes: attributes)) }
        return true
    }

    /// Return в пункте списка продолжает список; Return в пустом пункте —
    /// заканчивает его, как в Mail и Pages.
    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        // В исходнике заметки отступы, задачи и блоки кода разбирает NoteTextView.
        guard selector == #selector(NSResponder.insertNewline(_:)), !(textView is NoteTextView),
              let storage = textView.textStorage else { return false }
        let string = textView.string as NSString
        let selection = textView.selectedRange()
        let paragraph = string.paragraphRange(for: NSRange(location: selection.location, length: 0))
        let line = string.substring(with: paragraph).trimmingCharacters(in: .newlines)

        guard let marker = Self.anyMarker(in: line) else { return false }
        if line == marker {
            edit(NSRange(location: paragraph.location, length: (marker as NSString).length)) {
                storage.replaceCharacters(in: NSRange(location: paragraph.location, length: (marker as NSString).length), with: "")
            }
            return true
        }
        var next = RichTextHTML.bullet
        if let number = Int(marker.trimmingCharacters(in: CharacterSet(charactersIn: ". "))) {
            next = "\(number + 1). "
        } else if marker == NoteMarkers.unchecked || marker == NoteMarkers.checked {
            // Следующее дело — ещё не сделано.
            next = NoteMarkers.unchecked
        }
        textView.insertText("\n" + next, replacementRange: selection)
        return true
    }

    func textDidChange(_ notification: Notification) {
        dismissCompletion()
        refreshFormat()
        onChange?()
    }

    private struct EditSnapshot {
        let text: NSAttributedString
        let selection: NSRange
        let typing: [NSAttributedString.Key: Any]
    }

    private func snapshot(_ range: NSRange, view: NSTextView, storage: NSTextStorage) -> EditSnapshot {
        EditSnapshot(text: storage.attributedSubstring(from: range),
                     selection: view.selectedRange(), typing: view.typingAttributes)
    }

    @discardableResult
    private func edit(_ range: NSRange, _ change: () -> Void) -> Bool {
        guard let view = textView, let storage = view.textStorage, NSMaxRange(range) <= storage.length else { return false }
        let before = snapshot(range, view: view, storage: storage)
        let oldLength = storage.length
        view.breakUndoCoalescing()
        // shouldChangeText с nil сам не сохраняет прежние атрибуты. Записываем
        // один шаг с текстом и оформлением независимо от вида команды.
        undo.disableUndoRegistration()
        guard view.shouldChangeText(in: range, replacementString: nil) else {
            undo.enableUndoRegistration()
            return false
        }
        storage.beginEditing()
        change()
        storage.endEditing()
        let after = NSRange(location: range.location, length: range.length + storage.length - oldLength)
        view.didChangeText()
        undo.enableUndoRegistration()
        if NSMaxRange(after) <= storage.length, !before.text.isEqual(to: storage.attributedSubstring(from: after)) {
            registerRestore(before, replacing: after, view: view)
        }
        refreshFormat()
        return true
    }

    private func registerRestore(_ value: EditSnapshot, replacing range: NSRange, view: NSTextView) {
        // Менеджер удерживает цель до очистки истории. Контроллер ссылается
        // на поле слабо, а замыкание — слабо на контроллер.
        undo.registerUndo(withTarget: view) { [weak self] target in
            self?.restore(value, replacing: range, view: target)
        }
        undo.setActionName(String(localized: "Правка текста"))
    }

    private func restore(_ value: EditSnapshot, replacing range: NSRange, view: NSTextView) {
        guard view === textView, let storage = view.textStorage, NSMaxRange(range) <= storage.length else { return }
        let inverse = snapshot(range, view: view, storage: storage)
        let restored = NSRange(location: range.location, length: value.text.length)
        undo.disableUndoRegistration()
        storage.replaceCharacters(in: range, with: value.text)
        if NSMaxRange(value.selection) <= storage.length { view.setSelectedRange(value.selection) }
        view.typingAttributes = value.typing
        view.didChangeText()
        undo.enableUndoRegistration()
        registerRestore(inverse, replacing: restored, view: view)
        refreshFormat()
    }

}

/// Поле, которое вставляет картинки и файлы по ⌘V
/// (`RichTextController.pasteSpecial`).
class PastingTextView: NSTextView {
    weak var controller: RichTextController?
    fileprivate private(set) var mailCompletion: MailCompletionDisplay?
    private var completionKey: UInt16?
    private var suppressIMECommit = false

    fileprivate func enableCompletion(_ enabled: Bool) {
        if let previous = mailCompletion {
            previous.dismiss()
            inlinePredictionType = previous.systemPrediction
        }
        completionKey = nil
        mailCompletion = enabled ? MailCompletionDisplay(in: self) : nil
        // Два серых продолжения нельзя рисовать одновременно у одного курсора.
        if enabled { inlinePredictionType = .no }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        mailCompletion?.draw()
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { mailCompletion?.dismiss() }
        return accepted
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        mailCompletion?.dismiss()
        super.viewWillMove(toWindow: newWindow)
    }

    /// В окне ответа у кнопки «Отмена» тоже Esc. Пока видна подсказка,
    /// обрабатываем его до сочетаний кнопок SwiftUI.
    func handleCompletionKey(_ event: NSEvent) -> Bool {
        guard let mailCompletion, event.type == .keyDown,
              event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
              !hasMarkedText() else { return false }
        // Удерживая Tab, не принимаем всю фразу и не вставляем табуляцию
        // после последнего слова. Удерживая Esc, не закрываем сам ответ.
        if event.isARepeat { return completionKey == event.keyCode }
        completionKey = nil
        switch event.keyCode {
        case 48:
            guard mailCompletion.acceptWord() else { return false }
        case KeyNavigation.escape:
            let visible = mailCompletion.visibleText != nil
            mailCompletion.dismiss()
            guard visible else { return false }
        default: return false
        }
        completionKey = event.keyCode
        return true
    }

    override func keyDown(with event: NSEvent) {
        if handleCompletionKey(event) { return }
        if let mailCompletion, hasMarkedText() {
            // Некоторые способы ввода подтверждают уже показанные иероглифы
            // простым снятием пометки. Уход с поля или Esc таким вводом не считаем.
            let range = markedRange()
            let confirm = event.modifierFlags.intersection([.command, .control, .option]).isEmpty
                && (event.keyCode == 49 || event.keyCode == KeyNavigation.returnKey
                    || event.keyCode == KeyNavigation.enter || event.characters?.first?.isNumber == true)
            let previous = suppressIMECommit
            suppressIMECommit = true
            defer { suppressIMECommit = previous }
            let length = textStorage?.length ?? 0
            super.keyDown(with: event)
            guard confirm, range.location != NSNotFound, range.length > 0, !hasMarkedText(),
                  mailCompletion === self.mailCompletion else { return }
            let end = selectedRange().location
            // При замене пиньиня на иероглифы письмо может стать короче.
            // Курсор должен остаться между принятым словом и прежним хвостом.
            if end > range.location, (textStorage?.length ?? 0) - end == length - NSMaxRange(range) {
                mailCompletion.didType()
            }
            return
        }
        // Изменения текста приходят и от шаблона, отмены, вставки из буфера.
        // Продолжение нужно только после печати в одной точке ввода.
        guard let mailCompletion, !hasMarkedText(), selectedRanges.count == 1, selectedRange().length == 0,
              event.modifierFlags.intersection([.command, .control]).isEmpty,
              let characters = event.characters, !characters.isEmpty,
              characters.rangeOfCharacter(from: .controlCharacters) == nil else {
            super.keyDown(with: event)
            return
        }
        let length = textStorage?.length ?? 0
        let rest = mailCompletion.remainder(after: characters)
        super.keyDown(with: event)
        if mailCompletion === self.mailCompletion, !hasMarkedText(), (textStorage?.length ?? 0) > length {
            mailCompletion.didType(rest)
        }
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        mailCompletion?.dismiss()
        let previous = suppressIMECommit
        suppressIMECommit = true
        defer { suppressIMECommit = previous }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        // Панель вариантов IME может прислать готовый текст вне keyDown.
        // У обычной вставки, включая Tab, нет отмеченного слова для замены.
        guard let mailCompletion, !suppressIMECommit, hasMarkedText(),
              replacementRange.location == NSNotFound || replacementRange == markedRange(),
              let value = (string as? NSAttributedString)?.string ?? (string as? String), !value.isEmpty else {
            super.insertText(string, replacementRange: replacementRange)
            return
        }
        let start = markedRange().location
        super.insertText(string, replacementRange: replacementRange)
        guard mailCompletion === self.mailCompletion, !hasMarkedText(), start != NSNotFound,
              selectedRange().location == start + value.utf16.count else { return }
        mailCompletion.didType()
    }

    // У сочетания на кнопке нет контекста поля. При фокусе в теме,
    // поиске или чате нельзя менять оформление и уводить курсор в письмо.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, isEditable, !hasMarkedText(), let controller,
              event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.commandKey {
        case "b": if !event.isARepeat { controller.toggleBold() }
        case "i": if !event.isARepeat { controller.toggleItalic() }
        case "u": if !event.isARepeat { controller.toggleUnderline() }
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func paste(_ sender: Any?) {
        guard isEditable else { return }
        let previous = suppressIMECommit
        suppressIMECommit = true
        defer { suppressIMECommit = previous }
        if controller?.pasteSpecial(from: .general) == true { return }
        super.paste(sender)
    }
}

/// Поле ввода с оформлением.
struct RichTextEditorView: NSViewRepresentable {
    let controller: RichTextController
    /// Белый лист: поле в светлом виде в любой теме — тёмный текст на белом.
    var onWhite = false
    var autofocus = true

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = Self.makeScrollView(controller: controller, using: PastingTextView.self)
        if autofocus { DispatchQueue.main.async { controller.focus() } }
        return scroll
    }

    static func makeScrollView(controller: RichTextController, using type: PastingTextView.Type) -> NSScrollView {
        let scroll = type.scrollableTextView()
        scroll.drawsBackground = false
        guard let text = scroll.documentView as? NSTextView else { return scroll }
        (text as? PastingTextView)?.controller = controller
        text.isRichText = true
        text.importsGraphics = false
        text.allowsUndo = true
        // ⌘F — строка поиска над полем (`FindMenuTarget`).
        text.usesFindBar = true
        text.isIncrementalSearchingEnabled = true
        text.drawsBackground = false
        text.font = RichTextController.bodyFont
        text.textContainerInset = NSSize(width: 6, height: 8)
        text.typingAttributes = [.font: RichTextController.bodyFont, .foregroundColor: NSColor.textColor]
        text.linkTextAttributes = [.foregroundColor: NSColor.linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue]
        // Системное выделение — бледно-голубое: на фоне «Небо» и поле, и
        // выделение голубые, и выделенного не видно. Цвет акцента плотнее.
        text.selectedTextAttributes = [.backgroundColor: RichTextController.selectionColor]
        text.delegate = controller
        controller.textView = text
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        // Цвет текста в поле — системный, он сам темнеет на светлом виде.
        let appearance = onWhite ? NSAppearance(named: .aqua) : nil
        if view.appearance != appearance { view.appearance = appearance }
    }
}

/// Оформление одинаково в письме, заметке и подписи. Частые начертания
/// видны сразу, остальные команды сгруппированы по назначению.
struct RichFormatControls<Extras: View>: View {
    @ObservedObject var editor: RichTextController
    let noteTools: Bool
    let images: Bool
    @ViewBuilder let extras: Extras
    @ViewState private var compact = false
    @ViewState private var advancedExpanded = false

    init(editor: RichTextController, noteTools: Bool = false, images: Bool = false,
         @ViewBuilder extras: () -> Extras) {
        self.editor = editor
        self.noteTools = noteTools
        self.images = images
        self.extras = extras()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            WrappingFlow(spacing: Space.xs, lineSpacing: Space.xs) {
                if !compact { fontMenu; sizeMenu }
                basicControls
                if !compact { strikeButton }
                styleMenu
                if compact {
                    listMenu
                    RichLinkButton(editor: editor)
                    Button { withAnimation(Motion.quick) { advancedExpanded.toggle() } } label: {
                        Label("Ещё", systemImage: advancedExpanded ? "chevron.up" : "ellipsis")
                            .foregroundStyle(.primary)
                            .padding(.horizontal, Space.xs)
                            .frame(minHeight: ControlMetrics.fieldHeight)
                            .background(Capsule().fill(Fill.faint))
                    }
                    .buttonStyle(ToolbarPressStyle())
                    .help("Дополнительное форматирование")
                    extras
                }
            }
            if !compact || advancedExpanded {
                WrappingFlow(spacing: Space.xs, lineSpacing: Space.xs) {
                    if compact { fontMenu; sizeMenu; strikeButton }
                    paragraphMenu
                    if !compact { listMenu }
                    colorMenu
                    markerMenu
                    if !compact { RichLinkButton(editor: editor) }
                    tableMenu
                    extraFormatting
                    if !compact { extras }
                }
                .transition(Motion.disclosure(anchor: .topTrailing))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Bool.self) { $0.size.width < 630 } action: { compact = $0 }
    }

    @ViewBuilder private var basicControls: some View {
        RichFormatButton(symbol: "bold", help: String(localized: "Жирный (⌘B)"), selected: editor.format.bold) {
            editor.toggleBold(); editor.focus()
        }
        RichFormatButton(symbol: "italic", help: String(localized: "Курсив (⌘I)"), selected: editor.format.italic) {
            editor.toggleItalic(); editor.focus()
        }
        RichFormatButton(symbol: "underline", help: String(localized: "Подчёркнутый (⌘U)"), selected: editor.format.underline) {
            editor.toggleUnderline(); editor.focus()
        }
    }

    private var strikeButton: some View {
        RichFormatButton(symbol: "strikethrough", help: String(localized: "Зачёркнутый"), selected: editor.format.strike) {
            editor.toggleStrike(); editor.focus()
        }
    }

    @ViewBuilder private var extraFormatting: some View {
        if images {
            RichFormatButton(symbol: "photo", help: String(localized: "Вставить картинку (логотип) — до 300 точек в ширину"),
                             title: String(localized: "Картинка")) {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.image]
                panel.allowsMultipleSelection = false
                if panel.runModal() == .OK, let url = panel.url, !editor.insertImage(from: url) { NSSound.beep() }
                editor.focus()
            }
        }
        RichFormatButton(symbol: "eraser", help: String(localized: "Сбросить форматирование текста"),
                         title: String(localized: "Сброс")) { editor.clearFormatting() }
    }

    private var fontMenu: some View {
        let family = editor.format.family
        let label = family.map { $0.isEmpty ? String(localized: "Системный") : $0 } ?? String(localized: "Шрифт")
        return RichFormatMenu(title: label, help: String(localized: "Шрифт")) {
            choice(String(localized: "Системный"), selected: family == "") { editor.setFontFamily(nil) }
            Divider()
            ForEach(RichTextHTML.fontStacks, id: \.family) { font in
                choice(font.family, selected: family == font.family) { editor.setFontFamily(font.family) }
            }
        }
    }

    private var sizeMenu: some View {
        let size = editor.format.size
        return RichFormatMenu(title: size.map { String(Int($0.rounded())) } ?? String(localized: "Размер"),
                              help: String(localized: "Размер шрифта")) {
            ForEach(TextPalette.fontSizes, id: \.self) { value in
                choice(String(Int(value)), selected: size == value) { editor.setFontSize(value) }
            }
        }
    }

    private var styleMenu: some View {
        RichFormatMenu(title: String(localized: "Стиль"), symbol: "textformat.size") {
            choice(String(localized: "Обычный"), selected: editor.format.size == RichTextHTML.bodySize && !editor.format.bold) {
                editor.setHeading(size: nil)
            }
            choice(String(localized: "Заголовок"), selected: editor.format.size == 20 && editor.format.bold) {
                editor.setHeading(size: 20)
            }
            choice(String(localized: "Подзаголовок"), selected: editor.format.size == 16 && editor.format.bold) {
                editor.setHeading(size: 16)
            }
        }
    }

    private var paragraphMenu: some View {
        RichFormatMenu(title: String(localized: "Абзац"), symbol: alignmentSymbol) {
            choice(String(localized: "По левому краю"), selected: editor.format.alignment == .left || editor.format.alignment == .natural,
                   symbol: "text.alignleft") { editor.setAlignment(.left) }
            choice(String(localized: "По центру"), selected: editor.format.alignment == .center,
                   symbol: "text.aligncenter") { editor.setAlignment(.center) }
            choice(String(localized: "По правому краю"), selected: editor.format.alignment == .right,
                   symbol: "text.alignright") { editor.setAlignment(.right) }
            choice(String(localized: "По ширине"), selected: editor.format.alignment == .justified,
                   symbol: "text.alignjustify") { editor.setAlignment(.justified) }
            Divider()
            choice(String(localized: "Увеличить отступ"), symbol: "increase.indent") { editor.changeIndent(by: 20) }
            choice(String(localized: "Уменьшить отступ"), symbol: "decrease.indent") { editor.changeIndent(by: -20) }
            Divider()
            Section("Межстрочный интервал") {
                choice(String(localized: "Одинарный"), selected: editor.format.lineSpacing == 1) { editor.setLineSpacing(1) }
                choice(String(localized: "Полуторный"), selected: editor.format.lineSpacing == 1.5) { editor.setLineSpacing(1.5) }
                choice(String(localized: "Двойной"), selected: editor.format.lineSpacing == 2) { editor.setLineSpacing(2) }
            }
            Divider()
            choice(String(localized: "Сбросить абзац")) { editor.resetParagraph() }
        }
    }

    private var alignmentSymbol: String {
        switch editor.format.alignment {
        case .center: "text.aligncenter"
        case .right: "text.alignright"
        case .justified: "text.alignjustify"
        default: "text.alignleft"
        }
    }

    private var listMenu: some View {
        let active = editor.format.list
        return RichFormatMenu(title: String(localized: "Список"),
                              symbol: active == .numbered ? "list.number" : active == .check ? "checklist" : "list.bullet") {
            choice(String(localized: "Маркированный список"), selected: active == .bullet, symbol: "list.bullet") {
                editor.toggleList(.bullet)
            }
            choice(String(localized: "Нумерованный список"), selected: active == .numbered, symbol: "list.number") {
                editor.toggleList(.numbered)
            }
            if noteTools {
                choice(String(localized: "Список дел с галочками"), selected: active == .check, symbol: "checklist") {
                    editor.toggleList(.check)
                }
            }
            Divider()
            choice(String(localized: "Без списка")) { editor.removeList() }
        }
    }

    private var colorMenu: some View {
        RichFormatMenu(title: String(localized: "Цвет текста"), symbol: "character.textbox",
                       swatch: editor.format.foreground.map { Color(nsColor: $0) }) {
            ForEach(TextPalette.text, id: \.name) { value in
                Button { editor.setTextColor(value.color); editor.focus() } label: {
                    Label { Text(value.name) } icon: {
                        if editor.format.foreground == value.color { Image(systemName: "checkmark") }
                        else { ColorDot.image(value.rgb) }
                    }
                }
            }
            Divider()
            choice(String(localized: "Обычный цвет"), selected: editor.format.foreground == nil && !editor.format.mixedForeground) { editor.setTextColor(nil) }
        }
    }

    private var markerMenu: some View {
        RichFormatMenu(title: String(localized: "Маркер"), symbol: "highlighter",
                       swatch: editor.format.background.map { Color(nsColor: $0) }) {
            ForEach(TextPalette.highlight, id: \.name) { value in
                Button { editor.setHighlight(value.color); editor.focus() } label: {
                    Label { Text(value.name) } icon: {
                        if editor.format.background == value.color { Image(systemName: "checkmark") }
                        else { ColorDot.image(value.rgb) }
                    }
                }
            }
            Divider()
            choice(String(localized: "Без цвета фона"), selected: editor.format.background == nil && !editor.format.mixedBackground) { editor.setHighlight(nil) }
        }
    }

    private var tableMenu: some View {
        RichFormatMenu(title: String(localized: "Таблица"), symbol: "tablecells",
                       help: String(localized: "Вставить таблицу (столбцы × строки)")) {
            ForEach(TextPalette.tableSizes, id: \.self) { size in
                Button("\(size.columns) × \(size.rows)") {
                    editor.insertTable(rows: size.rows, columns: size.columns)
                    editor.focus()
                }
            }
        }
    }

    private func choice(_ title: String, selected: Bool = false, symbol: String? = nil,
                        action: @escaping () -> Void) -> some View {
        Button {
            action()
            editor.focus()
        } label: {
            if let icon = selected ? "checkmark" : symbol { Label(title, systemImage: icon) }
            else { Text(title) }
        }
    }
}

extension RichFormatControls where Extras == EmptyView {
    init(editor: RichTextController, noteTools: Bool = false, images: Bool = false) {
        self.init(editor: editor, noteTools: noteTools, images: images) { EmptyView() }
    }
}

/// Название меню остаётся на панели: о содержимом можно судить до нажатия.
private struct RichFormatMenu<Content: View>: View {
    let title: String
    var symbol: String?
    var swatch: Color?
    var help: String?
    @ViewBuilder let content: Content

    var body: some View {
        Menu {
            content
        } label: {
            HStack(spacing: Space.xs) {
                if let symbol { Image(systemName: symbol) }
                if let swatch { Circle().fill(swatch).frame(width: Space.lg, height: Space.lg) }
                Text(title).lineLimit(1)
            }
            .font(.callout)
            .padding(.horizontal, Space.xs)
            .frame(minHeight: ControlMetrics.fieldHeight)
            .fixedSize(horizontal: true, vertical: false)
        }
        .menuStyle(.borderlessButton)
        .buttonStyle(.borderless)
        .frame(height: ControlMetrics.fieldHeight)
        .background(Capsule().fill(Fill.faint))
        .fixedSize()
        .labelHelp(help ?? title)
        .accessibilityValue(Text(help == nil ? "" : title))
    }
}

/// Ссылку можно добавить в курсор, изменить у выделенного текста или снять.
private struct RichLinkButton: View {
    @ObservedObject var editor: RichTextController
    @ViewState private var target: RichTextController.LinkTarget?
    @ViewState private var address = ""
    @ViewState private var text = ""
    @ViewState private var shown = false
    @ViewState private var invalid = false
    @FocusState private var addressFocused: Bool

    var body: some View {
        RichFormatButton(symbol: "link", help: String(localized: "Добавить или изменить ссылку"),
                         title: String(localized: "Ссылка"), selected: editor.format.linked) {
            let current = editor.linkTarget()
            target = current
            address = current.address
            text = current.text
            invalid = false
            shown = true
        }
        .sheet(isPresented: $shown, onDismiss: { editor.focus() }) {
            VStack(alignment: .leading, spacing: Space.md) {
                Text("Ссылка").font(.headline)
                TextField("Адрес ссылки", text: $address)
                    .textFieldStyle(GlassTextFieldStyle())
                    .focused($addressFocused)
                    .onSubmit(save)
                TextField("Отображаемый текст", text: $text)
                    .textFieldStyle(GlassTextFieldStyle())
                    .onSubmit(save)
                if invalid { InlineNotice(String(localized: "Укажите корректный адрес ссылки")) }
                HStack {
                    if !(target?.address.isEmpty ?? true) {
                        Button("Удалить ссылку") {
                            if let target { editor.applyLink("", displayedText: "", target: target) }
                            shown = false
                        }
                    }
                    Spacer()
                    Button("Отмена") { shown = false }.keyboardShortcut(.cancelAction)
                    Button("Готово", action: save).buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(Space.xxl)
            .frame(width: 350)
            .glassControls()
            .onAppear { addressFocused = true }
        }
    }

    private func save() {
        guard let target, !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              editor.applyLink(address, displayedText: text, target: target) else { invalid = true; return }
        shown = false
        editor.focus()
    }
}

extension ModelPrompts.Rewrite {
    var title: String {
        switch self {
        case .compose: String(localized: "Написать по тезисам")
        case .fix: String(localized: "Исправить ошибки")
        case .improve: String(localized: "Сказать проще")
        case .structure: String(localized: "Улучшить формат и структуру")
        case .shorter: String(localized: "Сократить")
        case .formal: String(localized: "Деловой тон")
        case .friendly: String(localized: "Дружелюбный тон")
        }
    }

    var symbol: String {
        switch self {
        case .compose: "pencil.and.outline"
        case .fix: "textformat.abc"
        case .improve: "wand.and.stars"
        case .structure: "list.bullet.indent"
        case .shorter: "text.badge.minus"
        case .formal: "briefcase"
        case .friendly: "face.smiling"
        }
    }
}

struct RichFormatButton: View {
    let symbol: String
    let help: String
    var title: String?
    var selected = false
    let action: () -> Void
    @ViewState private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                Image(systemName: symbol)
                    .frame(width: Space.section)
                if let title { Text(title).lineLimit(1).fixedSize() }
            }
            .font(.callout.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.accentColor : Color.primary)
            .padding(.horizontal, Space.xs)
            .frame(minWidth: ControlMetrics.fieldHeight, minHeight: ControlMetrics.fieldHeight)
            .background(Capsule().fill(selected ? Fill.accentSoft : hovered ? Fill.hover : title == nil ? .clear : Fill.faint))
            .contentShape(Capsule())
        }
        .buttonStyle(ToolbarPressStyle())
        .keyboardFocusRing()
        .onHover { hovered = $0 }
        .labelHelp(help)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
