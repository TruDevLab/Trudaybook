import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Продолжение списка в Markdown")
struct MarkdownListTests {
    private func enter(_ before: String, _ after: String = "", selection: Int = 0) -> String? {
        let text = (before + after) as NSString
        let range = NSRange(location: before.utf16.count, length: selection)
        guard let edit = MarkdownList.newline(in: text, selection: range) else { return nil }
        return text.replacingCharacters(in: edit.range, with: edit.replacement)
    }

    @Test("Вложенность, нумерация и ещё не выполненные дела")
    func markers() {
        #expect(enter("- Первый") == "- Первый\n- ")
        #expect(enter("- Главный\n    * Подпункт") == "- Главный\n    * Подпункт\n    * ")
        #expect(enter("- Главный\n\t+ Второй") == "- Главный\n\t+ Второй\n\t+ ")
        #expect(enter("  9. Глава") == "  9. Глава\n  10. ")
        #expect(enter("7) [X] Готово") == "7) [X] Готово\n8) [ ] ")
        #expect(enter("- [x] Сдать") == "- [x] Сдать\n- [ ] ")
        #expect(enter("-\u{a0}Пункт") == "-\u{a0}Пункт\n- ")
    }

    @Test("Пустой пункт закрывает список, в середине сохраняется остаток")
    func split() {
        #expect(enter("⭐️\n- ", "\nТекст") == "⭐️\n\nТекст")
        #expect(enter("  * [ ]  ") == "")
        #expect(enter("9.  ") == "")
        #expect(enter("- Задача 📝", "важное\n+ Пункт") == "- Задача 📝\n- важное\n+ Пункт")
    }

    @Test("Без подстановки в коде, обычном тексте и выделении")
    func ordinaryText() {
        #expect(enter("Срок - завтра") == nil)
        #expect(enter("-42") == nil)
        #expect(enter("1.2.3") == nil)
        #expect(enter("- [", " ] Текст") == nil)
        #expect(enter("- Текст", "\n- Ещё", selection: 2) == nil)
        #expect(enter("```swift\n- пример") == nil)
        #expect(enter("~~~~\n~~~\n1. Пример") == nil)
        #expect(enter("    - Пример") == nil)
        #expect(enter("```swift\n- пример\n```\n- Делать")?.hasSuffix("\n- ") == true)
        #expect(enter("999999999999999999999999. Число") == nil)
    }
}
