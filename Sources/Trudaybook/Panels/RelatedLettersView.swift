import SwiftUI

/// Отбор переписки остаётся в текущем списке, с явным сбросом.
struct RelatedFilterBar: View {
    @EnvironmentObject private var model: AppModel
    var showTitle = true

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                if showTitle {
                    Label("Связанные письма", systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
                } else if let target = model.relatedTarget {
                    Text(target.title).font(.headline).lineLimit(2)
                }
                Spacer()
                if model.relatedLoading { ProgressView().controlSize(.small) }
                if showTitle { Button("Назад") { model.exitRelated() } }
            }
            if showTitle, let target = model.relatedTarget {
                Text(target.title).lineLimit(2).foregroundStyle(Palette.secondaryText)
            }
            if model.relatedIncomplete {
                Text("Не все папки удалось проверить.").foregroundStyle(Palette.warningText)
            }
            Text("Писем: \(model.relatedResults.count)").font(.caption).foregroundStyle(Palette.secondaryText)
        }
        .padding(Space.md)
        .background(Fill.faint, in: RoundedRectangle(cornerRadius: Radius.sm))
    }
}
