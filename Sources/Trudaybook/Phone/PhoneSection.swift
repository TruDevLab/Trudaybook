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
        SectionPage(.phone, capsule: capsule) {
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
                            selected: wide ? !choice.missedOnly : choice.tab == .recents) { choice.missedOnly = false; choice.tab = .recents },
                CapsuleItem(id: "missed", title: String(localized: "Пропущенные"), symbol: "phone.arrow.down.left",
                            selected: wide ? choice.missedOnly : choice.tab == .missed) { choice.missedOnly = true; choice.tab = .missed },
            ],
            trailing: (wide ? [] : [
                CapsuleItem(id: "contacts", title: String(localized: "Номера"), symbol: "person.crop.rectangle",
                            selected: choice.tab == .contacts) { choice.favoritesOnly = false; choice.tab = .contacts }
            ]) + [
                CapsuleItem(id: "favorites", title: String(localized: "Избранные"), symbol: choice.favoritesOnly ? "star.fill" : "star",
                            selected: wide ? choice.favoritesOnly : choice.tab == .favorites, segment: !wide,
                            help: wide ? String(localized: "Справа — только избранные номера") : String(localized: "Избранные")) {
                    choice.favoritesOnly = wide ? !choice.favoritesOnly : true
                    choice.tab = choice.favoritesOnly ? .favorites : .contacts
                },
                CapsuleItem(id: "redial", title: String(localized: "Перезвонить"), symbol: "arrow.uturn.left",
                            segment: false,
                            help: lastCall.map { String(localized: "Позвонить: \(phone.book.displayName(for: $0.number, fallback: $0.name))") }
                                ?? String(localized: "Звонков ещё не было")) {
                    guard let lastCall, phone.isRegistered, !phone.inCall else { return }
                    phone.dial(lastCall.number)
                },
            ]
        )
    }
}
