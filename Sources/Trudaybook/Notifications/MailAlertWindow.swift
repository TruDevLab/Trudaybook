import AppKit
import SwiftUI

@MainActor
final class MailAlertWindow {
    struct Notice {
        let title: String
        let subtitle: String?
        let body: String
        let itemID: String?
    }

    private struct Pending {
        let notice: Notice
        let shouldPlaySound: () -> Bool
        let open: (String) -> Void
    }

    private var pending: [Pending] = []
    private var panel: NotificationPanel?
    private var timer: Timer?

    var window: NSWindow? { panel }

    func show(_ notice: Notice, shouldPlaySound: @escaping () -> Bool, open: @escaping (String) -> Void) -> Bool {
        guard let screen = NotificationPanel.pointerScreen else { return false }
        pending.append(Pending(notice: notice, shouldPlaySound: shouldPlaySound, open: open))
        if panel == nil { presentNext(on: screen) }
        return true
    }

    private func presentNext(on screen: NSScreen) {
        guard !pending.isEmpty else { return }
        let next = pending.removeFirst()
        let view = MailAlertView(notice: next.notice, close: { [weak self] in self?.advance() }, open: { [weak self] itemID in
            self?.advance()
            next.open(itemID)
        })
        // Встреча остаётся выше письма, в том числе в полноэкранном режиме.
        let panel = NotificationPanel(title: String(localized: "Новые письма"), level: .floating, screen: screen,
                                      placement: .below, width: MailAlertView.width, view: view)
        self.panel = panel
        panel.orderFrontRegardless()
        if next.shouldPlaySound() { AlertSound.mail.play() }
        let timer = Timer(timeInterval: 12, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.advance() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func close() {
        pending.removeAll()
        closePanel()
    }

    private func advance() {
        closePanel()
        if let screen = NotificationPanel.pointerScreen { presentNext(on: screen) }
    }

    private func closePanel() {
        timer?.invalidate()
        timer = nil
        panel?.close()
        panel = nil
    }
}

private struct MailAlertView: View {
    static let width: CGFloat = 390
    let notice: MailAlertWindow.Notice
    let close: () -> Void
    let open: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Label("Почта", systemImage: "envelope.badge")
                .font(.app(.label, weight: .semibold))
                .foregroundStyle(Palette.secondaryText)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(notice.title)
                    .font(.app(.heading, weight: .semibold))
                    .lineLimit(2)
                if !notice.body.isEmpty {
                    Text(notice.body)
                        .font(.app(.body))
                        .lineLimit(3)
                }
                if let subtitle = notice.subtitle {
                    Text(subtitle)
                        .font(.app(.label))
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                }
            }
            HStack(spacing: Space.md) {
                if let itemID = notice.itemID {
                    Button("Открыть письмо") { open(itemID) }
                }
                Button("Закрыть", action: close).keyboardShortcut(.cancelAction)
            }
            .controlGlassGroup()
        }
        .padding(Space.page)
        .frame(width: Self.width, alignment: .leading)
        .controlGlass(in: RoundedRectangle(cornerRadius: Radius.xl))
        .background(GlassPanelBackground(cornerRadius: Radius.xl))
        .ignoresSafeArea()
    }
}
