import AppKit
import SwiftUI
import WebKit
import TrudaybookCore

/// Редактируемый документ WebKit. Скрипт приложения живёт в отдельном мире;
/// содержимое заметки экранировано, внешняя сеть и веб-скрипты запрещены.
@MainActor
final class VisualNoteController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let world = WKContentWorld.world(name: "TrudaybookNotes")
    weak var view: VisualNoteWebView?
    var onChange: ((String) -> Void)?
    var onImage: ((Data) -> String?)?
    private var document: VisualMarkdown.Document?
    private var cachedText = ""
    private var renderedText = ""
    private var documentKey = ""
    private var store: MarkdownNoteStore?
    private var token = UUID().uuidString
    private var ready = false
    private var dark = false
    private var compact = false
    private var placeholder = ""
    private var focusRequested = false
    private var placeholderSelection: String?
    private var endSelection = false
    private var editable = true
    private var pendingInsert: String?

    func attach(_ view: VisualNoteWebView) {
        self.view = view
        ready = false
        if cachedText != renderedText { buildDocument() }
        view.loadHTMLString(Self.page, baseURL: nil)
    }

    func load(_ text: String, key: String, store: MarkdownNoteStore?, editable: Bool, select: String? = nil, atEnd: Bool = false) {
        token = UUID().uuidString
        pendingInsert = nil
        if documentKey != key { view?.resetFind() }
        cachedText = text; documentKey = key; self.store = store
        buildDocument()
        self.editable = editable
        placeholderSelection = select
        endSelection = atEnd
        showDocument()
    }

    func focus() {
        focusRequested = true
        if ready { view?.window?.makeFirstResponder(view); call("focusEditor()") }
    }

    func theme(dark: Bool, compact: Bool, placeholder: String) {
        self.dark = dark; self.compact = compact; self.placeholder = placeholder
        if ready { call("theme(\(dark), \(compact), \(Self.json(placeholder)))") }
    }

    func cache(_ text: String, key: String, store: MarkdownNoteStore?) {
        cachedText = text; documentKey = key; self.store = store
        placeholderSelection = nil; endSelection = false
    }

    private func buildDocument() {
        renderedText = cachedText
        document = VisualMarkdown.document(cachedText) { reference in
            guard let url = store?.imageURL(reference, noteKey: documentKey), let data = NoteImage.png(from: url) else { return nil }
            return "data:image/png;base64," + data.base64EncodedString()
        }
    }

    func command(_ command: String, _ value: String = "") {
        guard ready, editable else { return }
        focus()
        call("command(\(Self.json(command)), \(Self.json(value)))")
    }

    func table(columns: Int, rows: Int, header: String) {
        let titles = (1...columns).map { "<th>\(MarkdownNotes.escape(header)) \($0)</th>" }.joined()
        let row = "<tr>" + String(repeating: "<td><br></td>", count: columns) + "</tr>"
        command("table", "<div class=\"table\"><table><thead><tr>\(titles)</tr></thead><tbody>\(String(repeating: row, count: rows))</tbody></table></div>")
    }

    @discardableResult
    func pasteImage(from pasteboard: NSPasteboard) -> Bool {
        guard let data = NoteImage.png(from: pasteboard) else { return false }
        return insertImage(data)
    }

    @discardableResult
    func insertImage(_ data: Data) -> Bool {
        guard ready, editable, let path = onImage?(data) else { return false }
        let html = "<img src=\"data:image/png;base64,\(data.base64EncodedString())\" alt=\"\" data-image=\"\(MarkdownNotes.escape(path))\">"
        command("image", html)
        return true
    }

    func prepend(_ markdown: String) {
        let html = VisualMarkdown.document(markdown).blocks.map(\.html).joined()
        if ready { command("prepend", html) } else { pendingInsert = html }
    }

    private func showDocument() {
        guard ready, let document else { return }
        call("loadDocument(\(Self.json(document)), \(Self.json(token)), \(editable), \(Self.json(placeholderSelection ?? "")), \(endSelection), \(focusRequested))")
        if let pendingInsert { self.pendingInsert = nil; command("prepend", pendingInsert) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === view else { return }
        ready = true
        theme(dark: dark, compact: compact, placeholder: placeholder)
        showDocument()
        if focusRequested { focus() }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.navigationType == .other && action.request.url?.scheme == "about" ? .allow : .cancel)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.webView === view, message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any], body["token"] as? String == token else { return }
        if let text = body["markdown"] as? String { onChange?(text) }
        else if let base64 = body["image"] as? String, let data = Data(base64Encoded: base64), let png = NoteImage.png(from: data) { _ = insertImage(png) }
    }

    fileprivate func call(_ script: String) {
        guard let view else { return }
        view.evaluateJavaScript(script, in: nil, in: Self.world) { result in
            if case .failure(let error) = result { DebugLog.write("редактор заметки: ошибка WebKit \(error._code)") }
        }
    }

    private static func json<T: Encodable>(_ value: T) -> String {
        guard let data = try? JSONEncoder().encode(value), let string = String(data: data, encoding: .utf8) else { return "null" }
        return string
    }

    static let page = """
    <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
    <style>
    :root { color-scheme: light dark; --fg: #26262b; --secondary: #686870; --border: #c9c9d0; --fill: rgba(0,0,0,.045); --link: #0067ce; }
    :root.dark { color-scheme: dark; --fg: #e4e4e7; --secondary: #b0b0b8; --border: #55555e; --fill: rgba(255,255,255,.07); --link: #7db8ff; }
    :root.light { color-scheme: light; } * { box-sizing: border-box; }
    body { margin: 0; background: transparent; color: var(--fg); font: 14px/1.6 -apple-system, system-ui, sans-serif; overflow-wrap: anywhere; }
    #editor { --inset-x: 22px; --inset-y: 18px; position: relative; min-height: 100vh; padding: var(--inset-y) var(--inset-x); outline: none; caret-color: var(--fg); }
    .compact #editor { --inset-x: 8px; --inset-y: 5px; }
    #editor[data-empty="true"]:not(:focus-within)::before { content: attr(data-placeholder); position: absolute; inset: var(--inset-y) var(--inset-x) auto; color: var(--secondary); pointer-events: none; }
    #editor[data-empty="true"]:has(> h1):not(:focus-within)::before { font-size: 1.7em; line-height: 1.25; font-weight: 650; }
    #editor > :first-child { margin-top: 0; }
    h1,h2,h3,h4,h5,h6 { line-height: 1.25; margin: .9em 0 .45em; font-weight: 650; } [data-block]:first-child > :first-child { margin-top: 0; }
    h1 { font-size: 1.7em; } h2 { font-size: 1.4em; } h3 { font-size: 1.2em; } h4,h5,h6 { font-size: 1.05em; }
    p { margin: .55em 0; } ul,ol { padding-left: 1.6em; margin: .6em 0; } li p { margin: .15em 0; } li ul,li ol { margin: .15em 0; }
    hr { border: 0; border-top: 1px solid var(--border); margin: 1.1em 0; } blockquote { margin: .8em 0; border-left: 3px solid var(--border); padding: .3em 1em; color: var(--secondary); }
    code { font: .9em SFMono-Regular, Menlo, monospace; background: var(--fill); padding: .12em .3em; border-radius: 4px; } pre { white-space: pre-wrap; overflow-x: auto; padding: 12px; background: var(--fill); border-radius: 8px; } pre code { background: none; padding: 0; }
    .table { overflow-x: auto; margin: .7em 0 1.1em; } table { border-collapse: collapse; width: 100%; } th,td { border: 1px solid var(--border); padding: 8px 10px; text-align: left; vertical-align: top; min-width: 46px; } th { background: var(--fill); font-weight: 650; }
    td:focus-within,th:focus-within { outline: 1px solid var(--link); outline-offset: -1px; } tbody tr:nth-child(even) { background: var(--fill); } a { color: var(--link); text-decoration: underline; }
    img { display: block; max-width: 100%; max-height: 65vh; width: auto; height: auto; margin: .7em 0; border-radius: 8px; } img:focus, img::selection { outline: 2px solid var(--link); }
    td img,th img { max-height: 180px; }
    .check { font-family: -apple-system; cursor: pointer; color: var(--link); user-select: none; } li:has(> p > .check), li:has(> .check) { list-style: none; } .missing-image { color: var(--secondary); } .table:focus-within { border-radius: 4px; }
    </style></head><body><main id="editor" contenteditable="false" spellcheck="true"></main></body></html>
    """
}

final class VisualNoteWebView: SearchableWebView {
    override var findPrompt: String { String(localized: "Найти в заметке") }
    weak var editor: VisualNoteController?

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        if menu.items.contains(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierCopy" && $0.isEnabled }) {
            CaptureSources.addCommand(to: menu, for: self)
        }
    }

    @objc func paste(_ sender: Any?) {
        if editor?.pasteImage(from: .general) != true { editor?.command("pasteText", NSPasteboard.general.string(forType: .string) ?? "") }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        NoteImage.canRead(sender.draggingPasteboard) ? .copy : super.draggingEntered(sender)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if NoteImage.canRead(sender.draggingPasteboard), let editor {
            let point = convert(sender.draggingLocation, from: nil)
            editor.call("selectPoint(\(point.x), \(isFlipped ? point.y : bounds.height - point.y))")
            if editor.pasteImage(from: sender.draggingPasteboard) { return true }
        }
        return super.performDragOperation(sender)
    }

    static func focused(in window: NSWindow?) -> VisualNoteWebView? {
        // Поле поиска — дочерний вид WebKit, но у него свои ⌘Z и ввод.
        guard !(window?.firstResponder is NSText) else { return nil }
        var responder = window?.firstResponder as? NSView
        while let current = responder {
            if let web = current as? VisualNoteWebView { return web }
            responder = current.superview
        }
        return nil
    }
}

struct VisualNoteEditor: NSViewRepresentable {
    let controller: VisualNoteController
    var autofocus = false
    var paper = false
    var compact = false
    var placeholder = ""
    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> VisualNoteWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let content = configuration.userContentController
        content.add(controller, contentWorld: VisualNoteController.world, name: "note")
        content.addUserScript(WKUserScript(source: VisualNoteScript.source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: VisualNoteController.world))
        let view = VisualNoteWebView(frame: .zero, configuration: configuration)
        view.editor = controller
        view.navigationDelegate = controller
        view.setValue(false, forKey: "drawsBackground")
        view.registerForDraggedTypes([.fileURL, .png, .tiff])
        controller.attach(view)
        if autofocus { controller.focus() }
        return view
    }

    func updateNSView(_ view: VisualNoteWebView, context: Context) {
        controller.theme(dark: colorScheme == .dark && !paper, compact: compact, placeholder: placeholder)
    }

    static func dismantleNSView(_ nsView: VisualNoteWebView, coordinator: ()) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "note", contentWorld: VisualNoteController.world)
        if nsView.editor?.view === nsView { nsView.editor?.view = nil }
    }
}
