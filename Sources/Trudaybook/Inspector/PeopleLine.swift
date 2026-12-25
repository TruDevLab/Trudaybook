import SwiftUI
import AppKit
import TrudaybookCore

/// Длинная рассылка не должна отнимать высоту у письма. Число
/// вариантов раскладки постоянно даже для сотен получателей.
struct PeopleLine: View {
    let people: [Person]
    @ViewState private var showAll = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if people.count >= 3 { names(3).fixedSize() }
            if people.count >= 2 { names(2).fixedSize() }
            names(1)
        }
    }

    private func names(_ count: Int) -> some View {
        HStack(spacing: Space.xs) {
            ForEach(Array(people.prefix(count).enumerated()), id: \.offset) { index, person in
                PersonName(person: person, isLast: index == count - 1)
            }
            if people.count > count {
                Button("ещё \(people.count - count)") { showAll = true }
                    .buttonStyle(.link)
                    .fixedSize()
                    .popover(isPresented: $showAll) {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: Space.sm) {
                                ForEach(Array(people.enumerated()), id: \.offset) { _, person in
                                    Text(verbatim: person.formatted)
                                        .textSelection(.enabled)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(Space.xl)
                        }
                        .frame(width: 360, height: min(300, CGFloat(people.count + 1) * ControlMetrics.groupItem))
                    }
            }
        }
    }
}

/// Имя; без имени — адрес. Наведение показывает адрес, правая кнопка —
/// скопировать его.
private struct PersonName: View {
    let person: Person
    let isLast: Bool

    private var name: String {
        if let name = person.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty { return name }
        return person.address ?? String(localized: "(неизвестно)")
    }

    var body: some View {
        Text(isLast ? name : name + ",")
            .lineLimit(1)
            .help(person.address ?? "")
            .contextMenu {
                if let address = person.address {
                    Button("Скопировать адрес \(address)") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(address, forType: .string)
                    }
                }
            }
    }
}

/// Общая раскладка плашек и кнопок с переносом по ширине панели.
struct WrappingFlow: Layout {
    var spacing: CGFloat = Space.sm
    var lineSpacing: CGFloat = Space.xs

    private struct Placement {
        var index: Int
        var origin: CGPoint
        var size: CGSize
    }

    // Ширина панели меняет перенос, но кнопки и плашки всегда запрашивают
    // идеальный размер. SwiftUI обновляет кэш при изменении самих элементов.
    func makeCache(subviews: Subviews) -> [CGSize] {
        subviews.map { $0.sizeThatFits(.unspecified) }
    }

    private func arrange(_ sizes: [CGSize], width: CGFloat) -> (placements: [Placement], size: CGSize) {
        var placements: [Placement] = []
        placements.reserveCapacity(sizes.count)
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for (index, itemSize) in sizes.enumerated() {
            if x > 0, x + itemSize.width > width {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            let fitted = CGSize(width: min(itemSize.width, width), height: itemSize.height)
            placements.append(Placement(index: index, origin: CGPoint(x: x, y: y), size: fitted))
            x += fitted.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, itemSize.height)
        }
        return (placements, CGSize(width: maxX, height: y + rowHeight))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) -> CGSize {
        let width = proposal.width ?? .greatestFiniteMagnitude
        let result = arrange(cache, width: width)
        return CGSize(width: proposal.width.map { min($0, result.size.width) } ?? result.size.width,
                      height: result.size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) {
        let result = arrange(cache, width: bounds.width)
        for placement in result.placements {
            subviews[placement.index].place(
                at: CGPoint(x: bounds.minX + placement.origin.x, y: bounds.minY + placement.origin.y),
                proposal: ProposedViewSize(placement.size))
        }
    }
}
