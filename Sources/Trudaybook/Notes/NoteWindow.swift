import AppKit
import SwiftUI
import TrudaybookCore

/// Состояние окна заметки: какой период открыт, редактор и помощник.
/// Живёт дольше вида: повестка, которую Trunook готовит минуту, должна
/// дойти до заметки, даже если окно успели перерисовать.
@MainActor
final class NoteWindowModel: ObservableObject {
    let session = NoteSession()
    let assistant = NoteAssistant()
}

/// Отдельное окно ежедневной заметки.
///
/// День — тот же, что выбран в главном окне: листая заметку, человек
/// листает и таймлайн, и заметка под календарём всегда про тот же день.
@MainActor
enum NoteWindow {
    private static var window: NSWindow?
    static let state = NoteWindowModel()

    /// Открытое окно — для отладочного снимка.
    static var current: NSWindow? { window?.isVisible == true ? window : nil }

    /// «Суббота, 27 сентября», «Неделя 39 · 21 – 27 сентября», «Сентябрь 2026».
    static func title(_ period: NotePeriod, day: Date, calendar: Calendar) -> String {
        switch period {
        case .day:
            return Format.dayTitle(day)
        case .week:
            let number = NoteKeys.isoCalendar(timeZone: calendar.timeZone).component(.weekOfYear, from: day)
            let days = NoteKeys.days(.week, containing: day, calendar: calendar)
            return String(localized: "Неделя \(number) · \(Format.weekTitle(days))")
        case .month:
            return Format.month(day)
        }
    }

    static func show(model: AppModel) {
        let model = TourWindow.owner(model)
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let hosting = NSHostingView(rootView: NoteWindowView(state: state).environmentObject(model).glassControls())
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = String(localized: "Заметка")
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // Пустая панель инструментов — заголовок высотой 52: кнопки окна
        // встают по центру строки периода, как в главном окне.
        window.toolbar = NSToolbar(identifier: "TrudaybookNote")
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        window.minSize = NSSize(width: 620, height: 460)
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("TrudaybookNote")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        self.window = window
    }
}

struct NoteWindowView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var state: NoteWindowModel
    @ObservedObject private var session: NoteSession
    @ObservedObject private var assistant: NoteAssistant
    @ViewState private var sourceMode = false

    init(state: NoteWindowModel) {
        self.state = state
        _session = ObservedObject(wrappedValue: state.session)
        _assistant = ObservedObject(wrappedValue: state.assistant)
    }

    private static let gap: CGFloat = 8

    var body: some View {
        VStack(spacing: Self.gap) {
            header
            VStack(alignment: .leading, spacing: 0) {
                if case let .failed(message, offline) = assistant.state {
                    failure(message, offline: offline)
                }
                MarkdownNoteControls(editor: session.editor, visual: sourceMode ? nil : session.visualEditor, onImage: session.attachImage)
                    .disabled(session.problem != nil).padding(.horizontal, Space.lg).padding(.vertical, Space.sm)
                Divider().opacity(0.5)
                if let problem = session.problem { InlineNotice(problem).padding(.horizontal, Space.lg) }
                ZStack(alignment: .topLeading) {
                    if session.isEmpty {
                        Text(placeholder).foregroundStyle(.tertiary)
                            .padding(.horizontal, Space.xxl).padding(.vertical, Space.lg).allowsHitTesting(false)
                    }
                    if sourceMode {
                        NoteEditorView(controller: session.editor, autofocus: true, inset: NSSize(width: 12, height: 10), onAttach: session.attached, onImage: session.attachImage)
                    } else { VisualNoteEditor(controller: session.visualEditor, autofocus: true) }
                }.glassFieldSurface(multiline: true).padding(Space.lg)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: Panel.radius, style: .continuous))
            .background(GlassPanelBackground(cornerRadius: Panel.radius))
        }
        .padding(.horizontal, Self.gap)
        .padding(.bottom, Self.gap)
        .padding(.top, Space.md)
        .frame(minWidth: 600, minHeight: 440)
        .ignoresSafeArea(edges: .top)
        .background {
            AppBackgroundView()
                .background(WindowAppearanceSetter(appearance: model.windowAppearance))
        }
        .environment(\.auroraTheme, model.customBackground)
        .onAppear(perform: open)
        .onChange(of: model.day) { _, _ in open() }
        .onChange(of: model.noteRevision) { _, _ in session.reload() }
    }

    // MARK: - Строка периода

    /// Слева — место под кнопки окна, затем период и дата; справа — Trunook.
    private var header: some View {
        HStack(spacing: Space.lg) {
            HStack(spacing: Space.xxs) {
                Button { step(-1) } label: { Image(systemName: "chevron.left").frame(width: 22, height: 22) }
                    .labelHelp(previousHelp)
                Button { step(1) } label: { Image(systemName: "chevron.right").frame(width: 22, height: 22) }
                    .labelHelp(nextHelp)
            }
            .buttonStyle(.borderless)
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Button { sourceMode.toggle() } label: {
                Label(sourceMode ? String(localized: "Редактор") : "Markdown", systemImage: sourceMode ? "pencil" : "chevron.left.forwardslash.chevron.right")
            }.buttonStyle(.bordered)
            generateButton
        }
        // Кнопки окна кончаются на 78 pt.
        .padding(.leading, MainView.windowButtonsWidth + Space.xxs)
        .padding(.trailing, Space.sm)
        .frame(height: 36)
    }

    @ViewBuilder
    private var generateButton: some View {
        if case .working(let text) = assistant.state {
            HStack(spacing: Space.md) {
                ProgressView().controlSize(.small)
                Text(text).font(.callout).foregroundStyle(Palette.secondaryText).lineLimit(1)
            }
            .glassCapsule()
        } else {
            Button(action: generate) {
                Label(generateTitle, systemImage: "sparkles")
            }
            .buttonStyle(.borderedProminent)
            .help(generateHelp)
        }
    }

    private func failure(_ message: String, offline: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.md) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.warningText)
            Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if offline {
                Button("Вставить без модели") { assistant.insertAgendaWithoutModel(session: session) }
                    .help("Встречи с разделом «Протокол», напоминания и важные письма — без главного на день")
            }
            Button("Ещё раз", action: generate)
            Button { assistant.dismiss() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .labelHelp(String(localized: "Закрыть"))
        }
        .controlSize(.small)
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.md)
        .background(Palette.warning.opacity(Alpha.wash))
    }

    // MARK: - Период

    private var title: String { Format.dayTitle(model.day) }
    private var placeholder: String { String(localized: "Что важно в этот день…") }
    private var generateTitle: String { String(localized: "Повестка дня") }
    private var generateHelp: String { String(localized: "Модель соберёт повестку: главное на день, встречи с местом для протокола, напоминания и важные письма") }
    private var previousHelp: String { String(localized: "Предыдущий день") }
    private var nextHelp: String { String(localized: "Следующий день") }
    private func step(_ direction: Int) { model.show(day: NoteKeys.shift(model.day, by: direction, .day, calendar: model.calendar)) }
    private func open() { session.open(model.noteKey(.day, for: model.day), model: model) }
    private func generate() {
        sourceMode = false
        assistant.agenda(model: model, day: model.day, session: session)
    }
}
