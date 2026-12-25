import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Отмена переноса")
struct UndoTests {
    @Test func retimedEventKitAndDemoIDs() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        #expect(TimelineItem.retimedID("event:ABC-123@1789990000", to: start) == "event:ABC-123@1790000000")
        #expect(TimelineItem.retimedID("event:demo-standup@1789990000", to: start) == "event:demo-standup@1790000000")
    }

    @Test func otherIDsStay() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        // У Exchange ключ от времени не зависит.
        #expect(TimelineItem.retimedID("event:ews:work:AAMkAD=", to: start) == "event:ews:work:AAMkAD=")
        #expect(TimelineItem.retimedID("reminder:demo-call", to: start) == "reminder:demo-call")
        #expect(TimelineItem.retimedID("mail:box:42", to: start) == "mail:box:42")
        // «@» без числа после него — не время.
        #expect(TimelineItem.retimedID("event:me@example.com", to: start) == "event:me@example.com")
    }
}

@Suite("Сочетания клавиш")
struct KeyComboTests {
    @Test("В справке можно набрать сочетание без специальных знаков")
    func typedShortcut() {
        #expect(KeyCombo(query: "Cmd+Shift+U")?.display == "⇧⌘U")
        #expect(KeyCombo(query: "Option + Command + 3")?.display == "⌥⌘3")
        #expect(KeyCombo(query: "ctrl+shift+n")?.display == "⌃⇧N")
        #expect(KeyCombo(query: "cmd+return")?.display == "⌘↩")
        #expect(KeyCombo(query: "cmd+") == nil)
        #expect(KeyCombo(query: "Архив") == nil)
        #expect(KeyCombo(query: "err+u") == nil)
    }

    @Test("Собственные команды в русской и латинской раскладках")
    func commandKeys() {
        #expect(KeyCombo.commandKey(code: 11, characters: "и") == "b")
        #expect(KeyCombo.commandKey(code: 34, characters: "Ш") == "i")
        #expect(KeyCombo.commandKey(code: 32, characters: "г") == "u")
        #expect(KeyCombo.commandKey(code: 31, characters: "щ") == "o")
        #expect(KeyCombo.commandKey(code: 13, characters: "ц") == "w")
        #expect(KeyCombo.commandKey(code: 9, characters: "м") == "v")
        #expect(KeyCombo.commandKey(code: 11, characters: "J") == "j")
        #expect(KeyCombo.commandKey(code: 53, characters: "\u{1b}") == "\u{1b}")
    }

    @Test("Числа с ⇧ распознаются по клавише, захват видит те же комбинации")
    func listKeys() {
        for (code, shifted, key) in [(UInt16(26), "&", "7"), (28, "*", "8"), (25, "(", "9")] {
            #expect(KeyCombo.commandKey(code: code, characters: shifted) == key)
            #expect(CaptureShortcut(code: code, modifiers: [.command, .shift])?.combo.display == "⇧⌘" + key)
        }
    }

    @Test func shiftBecomesCapitalLetter() {
        let combo = KeyCombo("n", [.command, .shift])
        #expect(combo.key == "N")
        #expect(combo.modifiers == .command)
        #expect(combo == KeyCombo("N"))
        // Не буква — ⇧ остаётся в маске.
        #expect(KeyCombo("=", [.command, .shift]).modifiers == [.command, .shift])
    }

    @Test func displayLikeMacMenu() {
        #expect(ItemAction.reply.shortcut == "⌘R")
        #expect(ItemAction.replyAll.shortcut == "⇧⌘R")
        #expect(KeyCombo("n", [.command, .shift]).display == "⇧⌘N")
        #expect(KeyCombo("j", [.command, .option, .control]).display == "⌃⌥⌘J")
        #expect(KeyCombo("-").display == "⌘−")
        #expect(KeyCombo("\r").display == "⌘↩")
        #expect(KeyCombo("\u{1b}", []).display == "Esc")
    }

    @Test func findsDuplicates() {
        let entries: [(combo: KeyCombo, title: String)] = [
            (KeyCombo("t"), "Сегодня"),
            (KeyCombo("t"), "Новый разговор"),
            (KeyCombo("z", [.command, .shift]), "Повторить"),
            (KeyCombo("Z"), "Повторить ещё раз"),
            (KeyCombo("n"), "Новое письмо"),
        ]
        let duplicates = KeyCombo.duplicates(entries)
        #expect(duplicates.count == 2)
        #expect(duplicates[KeyCombo("t")] == ["Сегодня", "Новый разговор"])
        #expect(duplicates[KeyCombo("Z")]?.count == 2)
    }
}
