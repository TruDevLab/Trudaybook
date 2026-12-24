import Testing
import TrudaybookCore

@Suite("Клавиши захвата текста")
struct CaptureShortcutTests {
    @Test("Варианты для меню и системной регистрации")
    func presets() {
        let choices = CaptureShortcut.presets
        #expect(CaptureShortcut.standard.combo.display == "⌃⇧N")
        #expect(Set(choices.map(\.combo)).count == choices.count)
        #expect(choices.contains { $0.combo == KeyCombo(" ", .option) })
        #expect(choices.contains { $0.combo.display == "⌃⌥⌘N" })
        for shortcut in choices {
            #expect(CaptureShortcut(storage: shortcut.storage) == shortcut)
        }
    }

    @Test("Маска ⇧ хранится даже при заглавной букве в меню")
    func shift() throws {
        let shortcut = try #require(CaptureShortcut(code: 8, modifiers: [.option, .shift]))
        #expect(shortcut.combo.key == "C")
        #expect(CaptureShortcut(storage: shortcut.storage)?.modifiers == [.option, .shift])
        #expect(CaptureShortcut(code: 18, modifiers: [.control, .shift])?.combo.display == "⌃⇧1")
    }

    @Test("Набор текста, основные команды и подключение к встрече защищены")
    func reject() {
        for mask: KeyCombo.Modifiers in [[], .shift, .control, .option, .command] {
            #expect(CaptureShortcut(code: 8, modifiers: mask) == nil)
        }
        #expect(CaptureShortcut(code: 49, modifiers: .command) == nil)
        #expect(CaptureShortcut(code: 49, modifiers: .control) == nil)
        #expect(CaptureShortcut(code: 49, modifiers: [.control, .command]) == nil)
        #expect(CaptureShortcut(code: 38, modifiers: [.command, .option, .control]) == nil)
        for value in ["", "45", "45:5:", "45:-1", "45:255", "53:5", "999:5", "x:5"] {
            #expect(CaptureShortcut(storage: value) == nil)
        }
    }
}
