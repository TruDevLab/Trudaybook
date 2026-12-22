import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Раскладка рабочего пространства")
struct WorkspaceLayoutTests {
    @Test("Начальная раскладка сохраняет привычный набор виджетов")
    func initial() {
        #expect(WorkspaceLayout.decode(Data()).order == [.counters, .meeting, .timeline, .reminders])
    }

    @Test("Перетаскивание меняет порядок и добавляет виджет из библиотеки")
    func place() {
        var layout = WorkspaceLayout()
        layout.place(.reminders, at: .meeting)
        layout.place(.mail, at: .timeline)
        layout.place(.counters, at: .timeline)
        #expect(layout.order == [.reminders, .meeting, .mail, .timeline, .counters])
        layout.place(.mail, at: .mail)
        #expect(layout.order.count == 5)
    }

    @Test("Половинные виджеты складываются в один столбец при сужении")
    func adaptiveRows() {
        var layout = WorkspaceLayout()
        layout.halfWidth = [.meeting, .timeline, .reminders]
        #expect(layout.rows(wide: true) == [[.counters], [.meeting, .timeline], [.reminders]])
        #expect(layout.rows(wide: false) == [[.counters], [.meeting], [.timeline], [.reminders]])
    }

    @Test("При сохранении остаются размеры, фильтр и период звонков")
    func persistence() throws {
        var layout = WorkspaceLayout()
        layout.order = [.mail, .calls, .timeline, .note]
        layout.halfWidth = [.mail, .calls]
        layout.heights = [WorkspaceWidget.timeline.rawValue: 350]
        layout.mailFilter = UUID()
        layout.callDays = 30
        let data = try JSONEncoder().encode(layout)
        #expect(WorkspaceLayout.decode(data) == layout)
    }
}
