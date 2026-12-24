import AppKit
import SwiftUI
import TrudaybookCore

struct CaptureSettingsView: View {
    @ObservedObject var sources: CaptureSources
    @ObservedObject private var shortcuts = SystemHotKeys.shared

    private var display: String { sources.shortcut.combo.display }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            keys
            access
            trial
        }
        .onAppear { sources.refreshAccess() }
        .onDisappear { sources.cancelRecording() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            sources.refreshAccess()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if SettingsWindow.current?.isKeyWindow != true { sources.cancelRecording() }
        }
    }

    private var keys: some View {
        SettingsCard(title: String(localized: "Сочетание клавиш"), icon: "keyboard") {
            if sources.recording {
                HStack {
                    Text("Нажмите новое сочетание").font(.headline)
                    Spacer()
                    Button("Отмена") { sources.cancelRecording() }
                }
                SettingsHint(sources.recordingError ?? String(localized: "Выберите букву или цифру с двумя модификаторами либо ⌥Пробел."))
            } else {
                HStack(spacing: Space.md) {
                    Text("Создать из выделения…")
                    Spacer()
                    GlassPicker("Сочетание клавиш", selection: Binding(get: { sources.shortcut }, set: sources.choose)) {
                        ForEach(CaptureShortcut.presets, id: \.self) { shortcut in
                            Text(verbatim: shortcut.combo.display).tag(shortcut)
                        }
                        if !CaptureShortcut.presets.contains(sources.shortcut) {
                            Text(verbatim: display).tag(sources.shortcut)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 126)
                    Button("Задать своё…") { sources.startRecording() }
                }
            }
            if shortcuts.conflicts.contains(.capture) {
                InlineNotice(String(localized: "Не удалось назначить \(display) для всех программ. Выберите другое сочетание или освободите это в другой программе."))
                Button("Проверить ещё раз") { sources.configureHotKey() }
            } else if sources.demo {
                SettingsHint(String(localized: "В тестовом режиме сочетание работает только внутри Trudaybook."))
            } else if sources.hotKeyEnabled {
                Label(String(localized: "\(display) активно, пока Trudaybook запущен"), systemImage: "checkmark.circle")
                    .foregroundStyle(Palette.successText)
                    .font(.app(.label))
            } else {
                SettingsHint(String(localized: "Сочетание работает только внутри Trudaybook."))
            }
        }
    }

    private var trial: some View {
        SettingsCard(title: String(localized: "Проверка захвата"), icon: "text.viewfinder") {
            HStack(spacing: Space.md) {
                CaptureExampleField()
                    .padding(.horizontal, Space.md)
                    .frame(minHeight: ControlMetrics.fieldHeight)
                    .glassFieldSurface()
                Button("Выделить пример") { CaptureExampleField.select() }
            }
            SettingsHint(String(localized: "Выделите пример и нажмите \(display). В панели нажмите ⌘4 для заметки или Esc, чтобы закрыть без сохранения."))
        }
        .disabled(sources.recording)
    }

    private var access: some View {
        SettingsCard(title: String(localized: "Текст из других программ"), icon: "macwindow.on.rectangle") {
            Toggle("Открывать панель из любой программы", isOn: $sources.hotKeyEnabled)
                .toggleStyle(GlassSwitchStyle())
            Toggle("Получать выделенный текст при нажатии клавиш", isOn: $sources.readSelection)
                .toggleStyle(GlassSwitchStyle())
                .disabled(!sources.hotKeyEnabled)
            if sources.hotKeyEnabled && sources.readSelection {
                accessControls
            } else if sources.hotKeyEnabled {
                SettingsHint(String(localized: "Откроется пустая панель. Скопируйте текст и вставьте его с помощью ⌘V."))
            }
            SettingsHint(String(localized: "Выделите текст и выберите «Службы → Создать в Trudaybook…» в меню приложения. Для этого не нужен универсальный доступ."))
        }
        .disabled(sources.recording)
    }

    @ViewBuilder private var accessControls: some View {
        Divider()
        if CapturePrivacy.perApplication {
            SettingsHint(String(localized: "В разделе «Конфиденциальность и безопасность» откройте «Обход защиты системы и приложений». Нажмите «+», добавьте Trudaybook и выберите только программы, из которых нужен текст."))
            if let app = sources.accessTarget {
                if sources.accessGranted {
                    Label("Есть доступ к «\(app)»", systemImage: "checkmark.circle")
                        .foregroundStyle(Palette.successText)
                } else {
                    SettingsHint(String(localized: "Доступ к «\(app)» не подтверждён. Для режима «Сначала спрашивать» запросите временный доступ, затем повторите захват."))
                    Button("Запросить доступ к «\(app)»…") { sources.requestTargetAccess() }
                    if sources.targetRequested {
                        SettingsHint(String(localized: "Если macOS не показала запрос, откройте системные настройки и проверьте список программ у Trudaybook."))
                    }
                }
            }
        } else if sources.accessGranted {
            Label("Универсальный доступ разрешён", systemImage: "checkmark.circle")
                .foregroundStyle(Palette.successText)
        } else {
            SettingsHint(String(localized: "В разделе «Конфиденциальность и безопасность» откройте «Универсальный доступ» и включите Trudaybook. Если его нет в списке, добавьте его кнопкой «+» из папки «Программы»."))
        }
        HStack(spacing: Space.md) {
            Button("Открыть системные настройки…") { sources.openAccessSettings() }
            if !CapturePrivacy.perApplication || sources.accessTarget != nil {
                Button("Проверить доступ") { sources.refreshAccess() }
            }
        }
        .disabled(sources.demo)
        if sources.accessOpenFailed {
            InlineNotice(String(localized: "Не удалось открыть «Системные настройки». Откройте их вручную через меню Apple."))
        }
        SettingsHint(String(localized: "Разрешение macOS даёт возможность управлять программами. Trudaybook читает только выделение по нажатию \(display). Для проверки выделите текст в другой программе и нажмите эти клавиши."))
    }
}

/// Проба использует такое же настоящее выделение, как любое другое поле.
/// Текст не попадает в настройки и не требует обращения к общему буферу.
struct CaptureExampleField: NSViewRepresentable {
    private static weak var current: NSTextField?

    static func select() {
        current?.selectText(nil)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: String(localized: "Купить хлеб завтра"))
        field.isBordered = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.focusRingType = .none
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setAccessibilityLabel(String(localized: "Проверка захвата"))
        Self.current = field
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {}
}
