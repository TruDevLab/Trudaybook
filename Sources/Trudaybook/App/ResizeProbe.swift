import AppKit
import TrudaybookCore

/// Одинаковая последовательность размеров для измерений до и после правок.
@MainActor
enum ResizeProbe {
    static func run(_ window: NSWindow) async {
        try? await Task.sleep(for: .seconds(1))
        let original = window.frame
        var durations: [Double] = []
        let clock = ContinuousClock()
        for index in 0..<90 {
            let fraction = Double(index % 30) / 29
            let progress = (index / 30).isMultiple(of: 2) ? fraction : 1 - fraction
            let width = max(window.minSize.width, 920 + progress * 520)
            let height = max(window.minSize.height, 680 + progress * 220)
            let start = clock.now
            window.setFrame(NSRect(x: original.minX, y: original.maxY - height, width: width, height: height), display: true)
            window.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(16))
            let elapsed = start.duration(to: clock.now).components
            durations.append(Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15)
        }
        let sorted = durations.sorted()
        DebugLog.write("проба размера: кадров \(sorted.count), медиана \(Int(sorted[sorted.count / 2])) мс, p95 \(Int(sorted[Int(Double(sorted.count - 1) * 0.95)])) мс, максимум \(Int(sorted.last ?? 0)) мс")
        window.setFrame(original, display: true)
    }

    static func switchMail(_ window: NSWindow, model: AppModel) async {
        try? await Task.sleep(for: .seconds(1))
        let items = Array(model.visibleListItems.filter { $0.kind == .mail }.prefix(20))
        guard items.count > 1 else { return }
        let clock = ContinuousClock()
        var durations: [Double] = []
        for item in items + items {
            let start = clock.now
            model.click(item, extend: false, toggle: false)
            window.contentView?.layoutSubtreeIfNeeded()
            while clock.now < start.advanced(by: .seconds(2)) {
                try? await Task.sleep(for: .milliseconds(16))
                if model.body != nil, let view = mailView(in: window.contentView), !view.isHidden, !view.isLoading { break }
            }
            let elapsed = start.duration(to: clock.now).components
            durations.append(Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15)
        }
        let sorted = durations.sorted()
        DebugLog.write("проба писем: \(sorted.count), медиана \(Int(sorted[sorted.count / 2])) мс, p95 \(Int(sorted[Int(Double(sorted.count - 1) * 0.95)])) мс, максимум \(Int(sorted.last ?? 0)) мс")
    }

    private static func mailView(in view: NSView?) -> MailWebView? {
        guard let view else { return nil }
        if let mail = view as? MailWebView { return mail }
        for subview in view.subviews {
            if let mail = mailView(in: subview) { return mail }
        }
        return nil
    }

}
