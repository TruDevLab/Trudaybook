import SwiftUI

/// Панель форматирования можно скрыть, но поле остаётся тем же — вместе с
/// выделением, атрибутами набора и историей отмены.
struct ConversationEditor: NSViewRepresentable {
    let controller: RichTextController
    @ObservedObject var draft: ConversationDraft
    @Binding var height: CGFloat
    @Binding var focused: Bool
    @Binding var formatting: Bool

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = RichTextEditorView.makeScrollView(controller: controller, using: ConversationTextView.self)
        guard let view = scroll.documentView as? ConversationTextView else { return scroll }
        scroll.scrollerStyle = .overlay
        view.textContainerInset = NSSize(width: 0, height: Space.md)
        view.textContainer?.lineFragmentPadding = 0
        view.setAccessibilityLabel(String(localized: "Сообщение…"))
        view.onFocus = { [binding = $focused] in binding.wrappedValue = $0 }
        view.onHeight = { [binding = $height] value in
            if binding.wrappedValue != value { binding.wrappedValue = value }
        }
        view.onSend = { [weak draft] in draft?.send(all: false) }
        view.onEscape = { [weak view, binding = $formatting] in
            if binding.wrappedValue {
                withAnimation(Motion.quick) { binding.wrappedValue = false }
            } else {
                view?.window?.makeFirstResponder(nil)
            }
        }
        controller.onPasteFiles = { [weak draft] in draft?.add($0) }
        controller.onChange = { [weak controller, weak draft, weak view] in
            guard let draft, let controller, let view, !draft.sending else { return }
            let current = controller.attributed
            view.displayed = current
            draft.richText = current
            view.measure()
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? ConversationTextView else { return }
        if view.isEditable != context.environment.isEnabled { view.isEditable = context.environment.isEnabled }
        // load сбрасывает отмену. Нужен только при открытии переписки и
        // очистке после успешной отправки, а не в ответ на каждый ввод.
        if view.displayed !== draft.richText {
            view.displayed = draft.richText
            controller.load(draft.richText)
            view.setSelectedRange(NSRange(location: draft.richText.length, length: 0))
            view.scrollRangeToVisible(view.selectedRange())
            view.measure()
        }
    }
}

private final class ConversationTextView: PastingTextView {
    weak var displayed: NSAttributedString?
    private var measurementPending = false
    var onFocus: ((Bool) -> Void)?
    var onHeight: ((CGFloat) -> Void)?
    var onSend: (() -> Void)?
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        if hasMarkedText() { super.cancelOperation(sender) }
        else { onEscape?() }
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        onFocus?(true)
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        onFocus?(false)
        return true
    }

    // Сочетания действуют только у курсора в этом поле. Поиск и чат
    // ассистента могут быть открыты в том же окне.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, isEditable, !hasMarkedText(),
              event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        if event.keyCode == KeyNavigation.returnKey || event.keyCode == KeyNavigation.enter {
            if !event.isARepeat { onSend?() }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.width != newSize.width
        super.setFrameSize(newSize)
        if changed, (textStorage?.length ?? 0) > 0 { measure() }
    }

    func measure() {
        // AppKit может за один проход несколько раз уточнить ширину поля.
        // Измеряем текст при окончательной ширине, в том числе после загрузки.
        guard !measurementPending else { return }
        measurementPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.measurementPending = false
            guard let layout = self.layoutManager, let container = self.textContainer else { return }
            layout.ensureLayout(for: container)
            // Последняя пустая строка после Return не входит в usedRect.
            let used = max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY)
            let limit = layout.defaultLineHeight(for: RichTextController.bodyFont) * 5
            self.onHeight?(max(ControlMetrics.groupItem, ceil(min(used, limit) + 2 * self.textContainerInset.height)))
        }
    }
}
