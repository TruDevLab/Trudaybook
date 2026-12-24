import ApplicationServices
import Carbon.HIToolbox
import Foundation

/// В чате фокус клавиатуры нередко остаётся в поле ответа, пока мышью
/// выделяют чужую реплику. У веб-документов выделение бывает задано
/// парой маркеров и может пересекать границы нескольких элементов.
struct CaptureSelection {
    let app: AXUIElement
    let query: (AXUIElement, String, CFTypeRef?) -> (AXError, CFTypeRef?)
    let underPointer: () -> AXUIElement?

    static func read(pid: pid_t, pointer: CGPoint?) -> String? {
        let app = AXUIElementCreateApplication(pid)
        // Ограничиваем и отдельное обращение к AX, и весь обход. У процесса
        // в целом тайм-аут не меняем. За пределы исходной программы не выходим.
        let deadline = ContinuousClock.now + .milliseconds(350)
        func available(_ node: AXUIElement) -> Bool {
            var owner: pid_t = 0
            return ContinuousClock.now < deadline && !IsSecureEventInputEnabled()
                && AXUIElementGetPid(node, &owner) == .success && owner == pid
                && AXUIElementSetMessagingTimeout(node, 0.1) == .success
        }
        return CaptureSelection(app: app, query: { node, key, parameter in
            guard available(node) else { return (.cannotComplete, nil) }
            var value: CFTypeRef?
            let status: AXError
            if let parameter {
                status = AXUIElementCopyParameterizedAttributeValue(node, key as CFString, parameter, &value)
            } else {
                status = AXUIElementCopyAttributeValue(node, key as CFString, &value)
            }
            return (status, value)
        }, underPointer: {
            guard let pointer, available(app) else { return nil }
            var hit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(app, Float(pointer.x), Float(pointer.y), &hit) == .success else { return nil }
            return hit
        }).read()
    }

    func read() -> String? {
        guard let focus = focusedElement(), safe(focus) else { return nil }
        if let text = selected(in: focus) {
            return focusedElement() == focus && safe(focus) ? text : nil
        }

        // Смотрим только две короткие цепочки до контейнера сообщения.
        // Не просматриваем список окон, соседние элементы, историю или AXValue.
        guard let window = element(app, kAXFocusedWindowAttribute) else { return nil }
        var visited = [app, window, focus]
        func inWindow(_ start: AXUIElement?) -> String? {
            var current = start
            var path: [AXUIElement] = []
            var confirmed = false
            // Сначала проверяем контейнеры. У текстового фрагмента внутри
            // веб-страницы окно может быть известно только через родителя.
            // У длинной разметки чата AXWebArea может быть за несколькими
            // вложенными блоками. Общий предел времени по-прежнему действует.
            for _ in 0..<24 {
                guard let node = current, !visited.contains(node), !path.contains(node) else { break }
                guard safe(node) else { return nil }
                if let owner = element(node, kAXWindowAttribute) {
                    guard owner == window else { return nil }
                    confirmed = true
                }
                path.append(node)
                current = element(node, kAXParentAttribute)
            }
            guard confirmed || current == window || current == focus else { return nil }
            visited.append(contentsOf: path)
            for node in path {
                if let text = selected(in: node) { return text }
            }
            return nil
        }
        guard let text = inWindow(underPointer()) ?? inWindow(element(focus, kAXParentAttribute)),
              element(app, kAXFocusedWindowAttribute) == window,
              focusedElement() == focus, safe(focus) else { return nil }
        return text
    }

    private func focusedElement() -> AXUIElement? {
        let (status, item) = query(app, kAXFocusedUIElementAttribute, nil)
        // У статичного текста может не быть клавиатурного фокуса. Отличаем
        // явное отсутствие фокуса от ошибки доступа к источнику.
        if status == .noValue { return element(app, kAXFocusedWindowAttribute) }
        guard status == .success, let item, CFGetTypeID(item) == AXUIElementGetTypeID() else { return nil }
        return (item as! AXUIElement)
    }

    private func safe(_ node: AXUIElement) -> Bool {
        let (status, subrole) = query(node, kAXSubroleAttribute, nil)
        switch status {
        case .success: return subrole as? String != kAXSecureTextFieldSubrole
        case .noValue, .attributeUnsupported: return true
        default: return false
        }
    }

    private func value(_ node: AXUIElement, _ key: String, _ parameter: CFTypeRef? = nil) -> CFTypeRef? {
        let (status, value) = query(node, key, parameter)
        return status == .success ? value : nil
    }

    private func element(_ node: AXUIElement, _ key: String) -> AXUIElement? {
        guard let item = value(node, key), CFGetTypeID(item) == AXUIElementGetTypeID() else { return nil }
        return (item as! AXUIElement)
    }

    private func selected(in node: AXUIElement) -> String? {
        func text(_ key: String, _ parameter: CFTypeRef? = nil) -> String? {
            let raw = value(node, key, parameter)
            let string = raw as? String ?? (raw as? NSAttributedString)?.string
            guard let string, !string.isEmpty else { return nil }
            return string
        }
        if let direct = text(kAXSelectedTextAttribute) { return direct }

        // Публичные имена из AXWebConstants.h. Для сборки со старыми SDK
        // передаём их строками. Маркеры непрозрачны, возвращаем их тому же узлу.
        if let markers = value(node, "AXSelectedTextMarkerRange"),
           let selection = text("AXStringForTextMarkerRange", markers)
            ?? text("AXAttributedStringForTextMarkerRange", markers) { return selection }

        guard let range = value(node, kAXSelectedTextRangeAttribute),
              CFGetTypeID(range) == AXValueGetTypeID() else { return nil }
        var span = CFRange()
        guard AXValueGetValue(range as! AXValue, .cfRange, &span),
              span.location >= 0, (1...65_536).contains(span.length), span.location <= Int.max - span.length,
              let result = text(kAXStringForRangeParameterizedAttribute, range)
                ?? text(kAXAttributedStringForRangeParameterizedAttribute, range),
              result.utf16.count == span.length else { return nil }
        return result
    }
}
