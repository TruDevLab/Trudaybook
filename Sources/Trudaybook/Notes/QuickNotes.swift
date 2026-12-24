import AppKit
import TrudaybookCore

extension AppModel {
    /// Один снимок на открытие палитры. Обычная и ежедневная папки
    /// могут совпадать, быть вложенными или лежать на разных дисках.
    func quickNoteDocuments() async -> [QuickDocument] {
        seedDemoNotes()
        let root = notesFolder, dailyRoot = dailyNotesFolder, calendar = self.calendar
        let scan = Task.detached(priority: .userInitiated) { () -> [QuickDocument] in
            let files = root.map(MarkdownNoteStore.init(root:))
            let daily = dailyRoot.map(MarkdownNoteStore.init(root:))
            var notes = (try? files?.tree(excluding: daily?.root).notes) ?? []
            if let daily, daily.root.path != files?.root.path, !Task.isCancelled {
                let entries = (try? daily.entries(in: "").notes) ?? []
                notes += entries.filter { NoteKeys.isDayKey($0.key) }
            }
            var result: [QuickDocument] = []
            result.reserveCapacity(notes.count)
            for note in notes {
                if Task.isCancelled { return [] }
                let date = NoteKeys.isDayKey(note.key) ? NoteKeys.parse(note.key, calendar: calendar)?.date : nil
                let path = date == nil ? String(note.key.dropFirst("file:".count)) : note.key
                let title = date.map(Format.dayTitle) ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                let folder = date == nil ? (path as NSString).deletingLastPathComponent : String(localized: "Заметка дня")
                let snippet = MarkdownNotes.snippet(note.text)
                let detail = [folder, snippet == title ? "" : snippet].filter { !$0.isEmpty }.joined(separator: " · ")
                result.append(QuickDocument(kind: .note, id: note.key, title: title, subtitle: detail,
                                            text: path + "\n" + note.text, date: date ?? note.updated))
            }
            return result
        }
        let result = await withTaskCancellationHandler(operation: { await scan.value }, onCancel: { scan.cancel() })
        guard !Task.isCancelled, notesFolder == root, dailyNotesFolder == dailyRoot else { return [] }
        return result
    }

    func openQuickNote(_ key: String) -> Bool {
        if let problem = quickNavigationProblem { errorMessage = problem; return false }
        // Если файл исчез после поиска, открытие не должно заново
        // создать его из шаблона ежедневной записи.
        do {
            guard try readNote(key) != nil else { throw CocoaError(.fileReadNoSuchFile) }
        } catch {
            errorMessage = String(localized: "Файл заметки не удалось открыть: \(error.localizedDescription)")
            return false
        }
        revealQuickNote(key)
        return true
    }

    var quickNoteFolder: String {
        let state = notesSectionState
        return section == .notes && state.mode == .free ? state.folder : ""
    }

    func createQuickNote(_ text: String) -> Bool {
        if let problem = quickNavigationProblem { errorMessage = problem; return false }
        guard let key = createNote(in: quickNoteFolder, from: text) else { return false }
        revealQuickNote(key, created: true, automaticTitle: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        return true
    }

    func finishCapturedNote(_ key: String, open: Bool) {
        // Даже при открытом черновике можно записать новый файл. Переход
        // в другой раздел или перезагрузка редактора затёрли бы правки.
        guard open, quickNavigationProblem == nil else {
            notesSectionState.update(key, model: self)
            return
        }
        revealQuickNote(key, created: true)
        // Сначала неактивирующая панель должна вернуть клавиатуру источнику.
        // Служба могла запустить приложение без показа главного окна.
        DispatchQueue.main.async {
            guard let window = NSApp.windows.first(where: { $0 is MainWindow }) else { return }
            if NSApp.isHidden { NSApp.unhide(nil) }
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
    }

    private func revealQuickNote(_ key: String, created: Bool = false, automaticTitle: Bool = false) {
        let state = notesSectionState
        // choose(.day) открыл бы ещё и сегодняшнюю запись с её шаблоном.
        state.mode = NoteKeys.isDayKey(key) ? .day : .free
        state.search = ""
        state.searchWasFocused = false
        state.tag = nil
        if section == .notes { state.reload(model: self) }
        if state.selectedKey == key { state.session.reload() }
        state.open(key, model: self, new: automaticTitle, atEnd: created)
        if state.mode == .free { state.expandParents(state.folder) }
        state.quickOpenRequest += 1
        assistantOpen = false
        dayCalendarOpen = false
        phoneOpen = false
        show(.notes)
    }
}
