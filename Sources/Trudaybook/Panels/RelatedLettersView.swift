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
                Button("Сбросить") { model.clearRelated() }.buttonStyle(.link)
            }
            if showTitle, let target = model.relatedTarget {
                Text(target.title).lineLimit(2).foregroundStyle(.secondary)
            }
            if model.relatedIncomplete {
                Text("Не все папки удалось проверить.").foregroundStyle(Palette.warning)
            }
            Text("Писем: \(model.relatedResults.count)").font(.caption).foregroundStyle(.secondary)
        }
        .padding(Space.md)
        .background(Fill.faint, in: RoundedRectangle(cornerRadius: Radius.sm))
    }
}
