import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NoteSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ViewState private var daily = true
    @ViewState private var folderProblem: String?
    @ViewState private var templateProblem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            SettingsCard(title: String(localized: "Папки заметок"), icon: "folder") {
                folderRow(daily: true)
                Divider()
                folderRow(daily: false)
                SettingsHint(String(localized: "При смене папки существующие файлы остаются на месте."))
                if let folderProblem { InlineNotice(folderProblem) }
            }
            SettingsCard(title: String(localized: "Названия заметок"), icon: "textformat") {
                Toggle("Название заметки с помощью ИИ", isOn: $model.noteAITitles)
                    .toggleStyle(GlassSwitchStyle())
                    .disabled(!model.aiEnabled)
                SettingsHint(String(localized: "По умолчанию новая произвольная заметка получает имя из заголовка или первой строки текста."))
                if !model.aiEnabled { SettingsHint(String(localized: "ИИ выключен в Настройках → ИИ.")) }
            }
            templates
        }
    }

    private func kind(_ daily: Bool) -> String {
        daily ? String(localized: "Ежедневные") : String(localized: "Произвольные")
    }

    private func folderRow(daily: Bool) -> some View {
        let url = daily ? model.dailyNotesFolder : model.notesFolder
        return HStack(spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(kind(daily)).font(.app(.text, weight: .medium))
                if let path = url?.path {
                    Text(verbatim: path).font(.app(.label)).foregroundStyle(Palette.secondaryText)
                        .lineLimit(1).truncationMode(.middle).help(path)
                }
            }
            Spacer(minLength: 0)
            Button("Выбрать папку") {
                // Смена любой папки обновляет оба редактора через noteRevision.
                guard !model.notesSectionState.session.hasUnsavedEdits,
                      NoteWindow.current == nil || !NoteWindow.state.session.hasUnsavedEdits else {
                    folderProblem = String(localized: "Правки не сохранены. Скопируйте текст перед обновлением.")
                    return
                }
                folderProblem = nil
                model.chooseNotesFolder(daily: daily)
                if url != (daily ? model.dailyNotesFolder : model.notesFolder) {
                    model.notesSectionState.folderChanged(daily: daily, model: model)
                }
            }
            .accessibilityLabel(daily ? String(localized: "Папка ежедневных заметок") : String(localized: "Папка заметок"))
            .accessibilityHint("Выбрать папку")
            .fixedSize()
            .keyboardFocusRing()
        }
    }

    private var templates: some View {
        SettingsCard(title: String(localized: "Шаблоны заметок"), icon: "doc.text") {
            HStack(spacing: Space.md) {
                CapsulePicker("Шаблоны заметок", selection: $daily, values: [true, false]) { Text(kind($0)) }
                Spacer(minLength: 0)
                Button("Загрузить .md") { importTemplate() }.fixedSize()
            }
            SettingsHint(String(localized: "Шаблон вставляется при создании. Используйте {{date}} и {{title}}. Пустой шаблон не используется."))
            TextEditor(text: daily ? $model.noteDailyTemplate : $model.noteFreeTemplate)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(Space.xs)
                .frame(height: 116)
                .glassFieldSurface(multiline: true)
                .accessibilityLabel(kind(daily))
                .id(daily)
            if let templateProblem { InlineNotice(templateProblem) }
        }
        .onChange(of: daily) { _, _ in templateProblem = nil }
    }

    private func importTemplate() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            templateProblem = String(localized: "Не удалось прочитать шаблон. Выберите файл Markdown в кодировке UTF-8.")
            return
        }
        templateProblem = nil
        if daily { model.noteDailyTemplate = content } else { model.noteFreeTemplate = content }
    }
}
