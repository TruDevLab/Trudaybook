import AppKit
import TrudaybookCore

/// Продолжение до Tab живёт вне NSTextStorage. Оно не попадёт ни в черновик,
/// ни в буфер обмена, ни в отправленное письмо, даже если его не скрыли.
@MainActor
final class MailCompletionDisplay: NSObject {
    private weak var view: PastingTextView?
    let systemPrediction: NSTextInputTraitType
    private var request: Task<Void, Never>?
    private var caret: NSRange?
    private var proposal: (original: String, words: ArraySlice<String>)?

    init(in view: PastingTextView) {
        self.view = view
        systemPrediction = view.inlinePredictionType
        super.init()
        // При переключении окон поле может остаться первым ответчиком.
        NotificationCenter.default.addObserver(self, selector: #selector(windowResigned(_:)),
                                               name: NSWindow.didResignKeyNotification, object: nil)
    }

    deinit { request?.cancel() }

    @objc private func windowResigned(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === view?.window { dismiss() }
    }

    func dismiss() {
        request?.cancel()
        request = nil
        caret = nil
        if proposal != nil {
            proposal = nil
            view?.needsDisplay = true
        }
    }

    func selectionChanged() {
        if let caret, view?.selectedRange() != caret || view?.selectedRanges.count != 1 { dismiss() }
    }

    private var activeView: PastingTextView? {
        guard let view, let window = view.window, window.isKeyWindow, window.firstResponder === view,
              view.controller?.textView === view, !view.isHiddenOrHasHiddenAncestor, view.isEditable,
              !view.hasMarkedText(), view.selectedRanges.count == 1, view.selectedRange() == caret,
              view.typingAttributes[.link] == nil, view.typingAttributes[.attachment] == nil,
              (view.typingAttributes[.paragraphStyle] as? NSParagraphStyle)?.textBlocks.isEmpty != false
        else { return nil }
        return view
    }

    /// Совпавшие буквы уже набраны самим автором. Сохраняем продолжение
    /// только если AppKit вставил ровно их, без автозамены или правки рядом.
    struct Remainder {
        let text: String
        let caret: NSRange
        let words: ArraySlice<String>
    }

    func remainder(after input: String) -> Remainder? {
        guard let proposal, let caret, let first = proposal.words.first, first.hasPrefix(input),
              drawing != nil else { return nil }
        var words = proposal.words
        if first == input { words = words.dropFirst() }
        else { words[words.startIndex] = String(first.dropFirst(input.count)) }
        guard !words.isEmpty else { return nil }
        return Remainder(text: (proposal.original as NSString).replacingCharacters(in: caret, with: input),
                         caret: NSRange(location: caret.location + input.utf16.count, length: 0), words: words)
    }

    func didType(_ rest: Remainder? = nil, accepted: Bool = false) {
        dismiss()
        guard let view, !view.hasMarkedText(), view.selectedRanges.count == 1 else { return }
        let range = view.selectedRange()
        guard range.length == 0, range.location != NSNotFound, range.location > 0 else { return }
        if let rest, range == rest.caret, view.string == rest.text {
            caret = range
            proposal = (rest.text, rest.words)
            view.needsDisplay = true
            return
        }
        guard !accepted else { return }
        caret = range
        request = Task { [weak self] in
            defer { if !Task.isCancelled { self?.request = nil } }
            do { try await Task.sleep(for: .milliseconds(380)) } catch { return }
            // Снимок делаем только после паузы. Внизу могут быть подпись и
            // другие абзацы, а продолжение рисуем только до конца строки.
            guard !Task.isCancelled, let text = self?.activeView?.string,
                  let position = Range(range, in: text)?.lowerBound,
                  position == text.endIndex || text[position].isNewline,
                  let provider = self?.view?.controller?.completionProvider,
                  let result = await provider(String(text[..<position])),
                  !Task.isCancelled, !result.isEmpty, let self,
                  let view = self.activeView, view.string == text else { return }
            // У китайского текста границы определяет словарь. Разбираем
            // предложение один раз, не при каждом мигании курсора.
            var words: [String] = []
            var rest = result
            while let chunk = MailCompletion.nextChunk(in: rest), !chunk.isEmpty {
                words.append(chunk)
                rest.removeFirst(chunk.count)
            }
            guard !words.isEmpty else { return }
            self.proposal = (text, words[...])
            view.needsDisplay = true
        }
    }

    /// Используем те же границы при рисовании и при Tab. Даже после изменения
    /// ширины окна нельзя принять слово, которое не поместилось на экране.
    private var drawing: (text: NSAttributedString, origin: NSPoint)? {
        guard let proposal, let caret, let view = activeView, let window = view.window,
              proposal.original == view.string else { return nil }
        let screen = view.firstRect(forCharacterRange: caret, actualRange: nil)
        let rect = view.convert(window.convertFromScreen(screen), from: nil)
        let x = rect.maxX + Space.hairline
        let right = view.bounds.maxX - view.textContainerInset.width - (view.textContainer?.lineFragmentPadding ?? 0)
        let width = min(view.visibleRect.maxX, right) - x
        guard rect.height > 0, width > 0, view.visibleRect.contains(NSPoint(x: x, y: rect.midY)) else { return nil }
        let font = view.typingAttributes[.font] as? NSFont ?? RichTextController.bodyFont
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        var shown: NSAttributedString?
        for chunk in proposal.words {
            let line = NSAttributedString(string: (shown?.string ?? "") + chunk, attributes: attributes)
            guard line.size().width <= width else { break }
            shown = line
        }
        guard let shown else { return nil }
        let frame = NSRect(origin: NSPoint(x: x, y: rect.midY - shown.size().height / 2), size: shown.size())
        guard view.visibleRect.contains(frame) else { return nil }
        return (shown, frame.origin)
    }

    var visibleText: String? { drawing?.text.string }

    func draw() {
        guard let drawing else { return }
        drawing.text.draw(at: drawing.origin)
    }

    func acceptWord() -> Bool {
        guard let caret, let view = activeView, drawing != nil, let chunk = proposal?.words.first else { return false }
        let rest = remainder(after: chunk)
        dismiss()
        // Каждое принятие отдельно отменяется через ⌘Z. insertText наследует
        // оформление в точке ввода и вызывает обычное автосохранение.
        view.breakUndoCoalescing()
        view.insertText(chunk, replacementRange: caret)
        view.breakUndoCoalescing()
        if let rest { didType(rest, accepted: true) }
        return true
    }
}
