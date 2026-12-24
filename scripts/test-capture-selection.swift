import ApplicationServices
import Foundation

/// Вымышленные узлы, все ответы AX заданы в памяти. К приложениям, буферу
/// обмена и разрешениям macOS тест не обращается.
@main private enum CaptureSelectionProbe {
    static func main() {
        let app = AXUIElementCreateApplication(900_000_001)
        let window = AXUIElementCreateApplication(900_000_002)
        let editor = AXUIElementCreateApplication(900_000_003)
        let message = AXUIElementCreateApplication(900_000_004)
        let web = AXUIElementCreateApplication(900_000_005)
        let other = AXUIElementCreateApplication(900_000_006)
        let selection = "Встреча в пятницу 👋" as NSString
        let markers = NSObject()
        var span = CFRange(location: 9, length: selection.length)
        let range = AXValueCreate(.cfRange, &span)!
        var caret = CFRange(location: 9, length: 0)
        let empty = AXValueCreate(.cfRange, &caret)!

        var values: [AXUIElement: [String: CFTypeRef]] = [
            app: [kAXFocusedUIElementAttribute: editor, kAXFocusedWindowAttribute: window],
            editor: [kAXSelectedTextAttribute: selection],
            message: [kAXWindowAttribute: window, kAXParentAttribute: web],
            web: [kAXWindowAttribute: window, "AXSelectedTextMarkerRange": markers,
                  "AXStringForTextMarkerRange": selection]
        ]
        var pointer: AXUIElement? = message
        var hitTests = 0
        var selections: [AXUIElement] = []
        var changed: String?
        var failed: AXUIElement?
        var focusStatus = AXError.success
        let reader = CaptureSelection(app: app, query: { node, key, parameter in
            switch key {
            case kAXFocusedUIElementAttribute:
                if focusStatus != .success { return (focusStatus, nil) }
            case kAXFocusedWindowAttribute, kAXWindowAttribute,
                 kAXParentAttribute, kAXSelectedTextRangeAttribute, "AXSelectedTextMarkerRange":
                break
            case kAXSubroleAttribute:
                if failed == node { return (.cannotComplete, nil) }
            case kAXSelectedTextAttribute:
                selections.append(node)
            case "AXStringForTextMarkerRange", "AXAttributedStringForTextMarkerRange":
                precondition(parameter === markers && node == web)
                if let changed { values[app]?[changed] = other }
            case kAXStringForRangeParameterizedAttribute, kAXAttributedStringForRangeParameterizedAttribute:
                precondition(parameter === range && node == message)
            default:
                preconditionFailure("Лишний атрибут AX")
            }
            guard let value = values[node]?[key] else { return (.attributeUnsupported, nil) }
            return (.success, value)
        }, underPointer: {
            hitTests += 1
            return pointer
        })

        precondition(reader.read() == selection as String && hitTests == 0)
        values[editor]?[kAXSelectedTextAttribute] = "" as NSString
        precondition(reader.read() == selection as String && hitTests == 1)
        values[message]?[kAXWindowAttribute] = nil
        var parent = web
        for pid: pid_t in 900_000_010...900_000_021 {
            let group = AXUIElementCreateApplication(pid)
            values[group] = [kAXParentAttribute: parent]
            parent = group
        }
        values[message]?[kAXParentAttribute] = parent
        precondition(reader.read() == selection as String)
        focusStatus = .noValue
        precondition(reader.read() == selection as String)
        focusStatus = .cannotComplete
        precondition(reader.read() == nil)
        focusStatus = .success
        values[message]?[kAXWindowAttribute] = window
        values[web]?[kAXSubroleAttribute] = kAXSecureTextFieldSubrole as NSString
        selections = []
        precondition(reader.read() == nil && selections == [editor])
        values[web]?[kAXSubroleAttribute] = nil
        values[web]?["AXStringForTextMarkerRange"] = nil
        values[web]?["AXAttributedStringForTextMarkerRange"] = NSAttributedString(string: selection as String)
        pointer = nil
        values[editor]?[kAXParentAttribute] = web
        precondition(reader.read() == selection as String)
        for key in [kAXFocusedWindowAttribute, kAXFocusedUIElementAttribute] {
            changed = key
            precondition(reader.read() == nil)
            values[app]?[key] = key == kAXFocusedWindowAttribute ? window : editor
        }
        changed = nil
        pointer = message
        values[editor]?[kAXParentAttribute] = nil
        values[message]?[kAXParentAttribute] = message
        values[message]?[kAXSelectedTextRangeAttribute] = range
        values[message]?[kAXStringForRangeParameterizedAttribute] = selection
        precondition(reader.read() == selection as String)
        values[message]?[kAXStringForRangeParameterizedAttribute] = "Лишний текст" as NSString
        precondition(reader.read() == nil)
        values[message]?[kAXSelectedTextRangeAttribute] = empty
        precondition(reader.read() == nil)

        selections = []
        values[message]?[kAXSelectedTextAttribute] = selection
        values[message]?[kAXWindowAttribute] = other
        precondition(reader.read() == nil && selections == [editor])
        values[message]?[kAXWindowAttribute] = window
        values[message]?[kAXSubroleAttribute] = kAXSecureTextFieldSubrole as NSString
        precondition(reader.read() == nil && selections == [editor, editor])
        selections = []
        hitTests = 0
        values[editor]?[kAXSubroleAttribute] = kAXSecureTextFieldSubrole as NSString
        precondition(reader.read() == nil && selections.isEmpty && hitTests == 0)
        failed = editor
        precondition(reader.read() == nil && selections.isEmpty && hitTests == 0)
        print("Проверены поле ввода, сообщение, веб-страница, диапазоны, смена фокуса и защита полей.")
    }
}
