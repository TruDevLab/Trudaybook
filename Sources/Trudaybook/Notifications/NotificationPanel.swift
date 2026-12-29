import AppKit
import SwiftUI

/// Окно уведомления остаётся поверх рабочего стола и не активирует Trudaybook.
@MainActor
final class NotificationPanel: NSPanel {
    enum Placement {
        case above, below, fullScreen
    }

    static var pointerScreen: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    override var canBecomeKey: Bool { true }

    convenience init<Content: View>(title: String, level: NSWindow.Level, screen: NSScreen,
                                    placement: Placement, width: CGFloat, view: Content) {
        self.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let fullScreen = placement == .fullScreen
        self.title = title
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = fullScreen
        backgroundColor = fullScreen ? .windowBackgroundColor : .clear
        hasShadow = !fullScreen

        let hosting = NSHostingController(rootView: view.glassControls().allowsWindowActivationEvents(true))
        hosting.sizingOptions = []
        contentViewController = hosting
        if fullScreen {
            setFrame(screen.frame, display: false)
        } else {
            let area = screen.visibleFrame
            let size = hosting.sizeThatFits(in: CGSize(width: width, height: area.height))
            let y = placement == .above ? area.maxY - size.height - Space.xl : area.minY + Space.xl
            setFrame(NSRect(x: area.maxX - size.width - Space.xxl, y: y,
                            width: size.width, height: size.height), display: false)
        }
    }
}
