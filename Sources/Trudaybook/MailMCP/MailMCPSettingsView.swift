import AppKit
import SwiftUI
import TrudaybookCore

struct MailMCPSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var selectedID: String?
    @ViewState private var copied = false

    private var boxes: [CombinedMailProvider.Box] { model.mailMCPBoxes }
    private var enabled: Bool { model.mailMCPAccountID != nil }

    private var selectedAccount: String? {
        [model.mailMCPAccountID, selectedID, model.newMailAccountID].compactMap { $0 }
            .first { id in boxes.contains { $0.accountID == id } } ?? boxes.first?.accountID
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            SettingsCard(title: String(localized: "Локальный доступ к почте"), icon: "link") {
                if !boxes.isEmpty {
                    Picker("Почтовый ящик", selection: Binding(
                        get: { selectedAccount ?? "" },
                        set: { id in
                            selectedID = id
                            if enabled { model.setMailMCPAccount(id) }
                        }
                    )) {
                        ForEach(boxes, id: \.accountID) { box in
                            Text(box.name).tag(box.accountID)
                        }
                    }
                }

                Toggle("Разрешить доступ по MCP", isOn: Binding(
                    get: { enabled },
                    set: { allow in
                        selectedID = selectedAccount
                        model.setMailMCPAccount(allow ? selectedAccount : nil)
                    }
                ))
                .disabled(boxes.isEmpty && !enabled)

                if boxes.isEmpty {
                    SettingsHint(String(localized: "Подключите почтовый ящик, чтобы включить MCP."))
                }
                SettingsHint(String(localized: "Настройка сохраняется после перезапуска. Локальные клиенты могут читать Входящие выбранного ящика. Перенос в архив требует подтверждения в Trudaybook."))

                SettingsHint(String(localized: "При включении доступ имеют локальные процессы вашей учётной записи macOS. Включайте только для доверенных клиентов."))
            }
            SettingsCard(title: String(localized: "Локальный доступ к календарю"), icon: "calendar") {
                Toggle("Разрешить доступ к календарю по MCP", isOn: $model.calendarMCPEnabled)
                SettingsHint(String(localized: "Агент может читать видимые календари и открывать черновики встреч. Сохранение и отправка приглашений выполняются вручную в редакторе."))
            }
            SettingsCard(title: String(localized: "Подключение клиентов"), icon: "terminal") {
                VStack(alignment: .leading, spacing: Space.sm) {
                    Button("Скопировать команду для Codex") { copyCommand(claude: false) }
                    Button("Скопировать команду для Claude Code") { copyCommand(claude: true) }
                    Button("Скопировать конфигурацию MCP") { copyConfiguration() }
                    if copied {
                        Label("Скопировано", systemImage: "checkmark.circle.fill")
                            .font(.caption).foregroundStyle(Palette.successText)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
                SettingsHint(String(localized: "Для Orca и Claude Desktop используйте конфигурацию JSON. В Codex и Claude Code выполните скопированную команду в терминале и откройте новый чат."))
                SettingsHint(String(localized: "Внешний клиент может передавать содержимое писем своей облачной модели. Сам MCP не отправляет данные сторонним сервисам."))
                SettingsHint(String(localized: "Добавьте конфигурацию в клиент с поддержкой MCP по stdio. Используйте доверенный клиент и проверьте, где он обрабатывает тексты писем."))
            }
        }
    }

    private func copyCommand(claude: Bool) {
        guard let executable = Bundle.main.executableURL else { return }
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(LocalMailMCP.clientCommand(executable: executable.path, claude: claude,
                                                                          demo: model.options.demo), forType: .string)
    }

    private func copyConfiguration() {
        guard let executable = Bundle.main.executableURL else { return }
        var arguments = ["--mcp"]
        if model.options.demo { arguments.append("--demo") }
        guard let config = LocalMailMCP.encode([
            "mcpServers": ["trudaybook": ["command": executable.path, "args": arguments]],
        ]) else { return }
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(String(decoding: config, as: UTF8.self), forType: .string)
    }
}
