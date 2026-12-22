import SwiftUI
import TrudaybookCore

/// Раздел «Телефон»: недавние и номера слева, набор и разговор справа.
/// Тот же телефон, что в панели справа на домашней, — разговор не
/// прерывается при переходе между ними.
struct PhoneSectionView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var choice = PhoneListChoice.shared
    @ViewState private var wide = false

    var body: some View {
        SectionPage(.phone, capsule: wide ? nil : capsule) {
            GeometryReader { geometry in
                PhonePanel(phone: model.phone, wide: geometry.size.width >= 980, standalone: true)
                    .onGeometryChange(for: Bool.self) { $0.size.width >= 980 } action: { wide = $0 }
            }
        }
    }

    /// Последний номер журнала — «Перезвонить».
    private var lastCall: CallRecord? { model.phone.book.calls.first }

    private var capsule: SectionCapsule {
        let phone = model.phone
        return SectionCapsule(
            leading: [
                CapsuleItem(id: "all", title: String(localized: "Все звонки"), symbol: "clock",
                            selected: choice.tab == .recents) { choice.select(.recents) },
                CapsuleItem(id: "missed", title: String(localized: "Пропущенные"), symbol: "phone.arrow.down.left",
                            selected: choice.tab == .missed) { choice.select(.missed) },
            ],
            trailing: [
                CapsuleItem(id: "contacts", title: String(localized: "Номера"), symbol: "person.crop.rectangle",
                            selected: choice.tab == .contacts) { choice.select(.contacts) },
                CapsuleItem(id: "favorites", title: String(localized: "Избранные"), symbol: choice.favoritesOnly ? "star.fill" : "star",
                            selected: choice.tab == .favorites, help: String(localized: "Избранные")) {
                    choice.select(.favorites)
                },
                CapsuleItem(id: "redial", title: String(localized: "Перезвонить"), symbol: "arrow.uturn.left",
                            segment: false,
                            help: lastCall.map { String(localized: "Позвонить: \(phone.book.displayName(for: $0.number, fallback: $0.name))") }
                                ?? String(localized: "Звонков ещё не было")) {
                    guard let lastCall, phone.isRegistered, !phone.inCall else { return }
                    phone.dialed = lastCall.number
                    phone.dial(lastCall.number)
                },
            ]
        )
    }
}
