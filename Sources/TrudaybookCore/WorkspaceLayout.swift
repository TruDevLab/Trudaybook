import Foundation

/// Настройки хранятся отдельно от почтовых фильтров: скрытие виджета не удаляет данные.
public enum WorkspaceWidget: String, CaseIterable, Identifiable, Codable {
    case counters, meeting, timeline, reminders, mail, calls, note
    public var id: String { rawValue }
    public static let initial: [Self] = [.counters, .meeting, .timeline, .reminders]
}

public struct WorkspaceLayout: Codable, Equatable {
    public var order = WorkspaceWidget.initial
    public var heights: [String: Double] = [:]
    public var mailFilter: UUID?
    public var halfWidth: Set<WorkspaceWidget>?
    public var callDays: Int?

    public init() {}

    public func rows(wide: Bool) -> [[WorkspaceWidget]] {
        var rows: [[WorkspaceWidget]] = []
        for widget in order {
            if wide, halfWidth?.contains(widget) == true, let last = rows.last,
               last.count == 1, halfWidth?.contains(last[0]) == true {
                rows[rows.count - 1].append(widget)
            } else { rows.append([widget]) }
        }
        return rows
    }

    public static func decode(_ data: Data) -> Self {
        guard var layout = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        var seen = Set<WorkspaceWidget>()
        layout.order = layout.order.filter { seen.insert($0).inserted }
        return layout
    }

    public mutating func place(_ source: WorkspaceWidget, at target: WorkspaceWidget) {
        guard source != target, let to = order.firstIndex(of: target) else { return }
        if let from = order.firstIndex(of: source) { order.remove(at: from) }
        order.insert(source, at: to)
    }
}
