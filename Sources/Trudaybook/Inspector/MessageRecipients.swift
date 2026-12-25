import SwiftUI
import TrudaybookCore

struct MessageRecipientsButton: View {
    let info: MailInfo
    @Binding var expanded: Bool

    var body: some View {
        let count = info.to.count + info.cc.count
        Button {
            withAnimation(Motion.quick) { expanded.toggle() }
        } label: {
            HStack(spacing: Space.xxs) {
                Image(systemName: "person.2")
                Text(verbatim: String(count)).monospacedDigit()
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.app(.tiny, weight: .semibold))
            }
            .foregroundStyle(expanded ? Color.accentColor : Palette.secondaryText)
            .padding(Space.xxs)
            .contentShape(Rectangle())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .labelHelp(expanded ? String(localized: "Скрыть получателей") : String(localized: "Показать получателей"))
        .accessibilityValue(Text(verbatim: String(count)))
    }
}

struct MessageRecipients: View {
    let info: MailInfo

    var body: some View {
        ViewThatFits(in: .vertical) {
            addresses.fixedSize(horizontal: false, vertical: true)
            ScrollView { addresses.frame(maxWidth: .infinity, alignment: .leading) }
        }
        .frame(maxHeight: ControlMetrics.fieldHeight * 5, alignment: .leading)
        .padding(.bottom, Space.sm)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var addresses: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.md, verticalSpacing: Space.sm) {
            if !info.to.isEmpty { row(Text("Кому"), info.to) }
            if !info.cc.isEmpty { row(Text("Копия"), info.cc) }
        }
        .font(.callout)
    }

    private func row(_ title: Text, _ people: [Person]) -> some View {
        GridRow {
            title.foregroundStyle(Palette.secondaryText).fixedSize()
            // Единый текст позволяет скопировать список целиком.
            Text(verbatim: people.map(\.formatted).joined(separator: "\n"))
                .lineSpacing(Space.xxs)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}
