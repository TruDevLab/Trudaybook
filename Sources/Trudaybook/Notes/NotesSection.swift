import AppKit
import SwiftUI
import UniformTypeIdentifiers
import TrudaybookCore

@MainActor
final class NotesSectionModel: ObservableObject {
    enum Mode: String, Sendable { case day, free }

    @Published var mode: Mode = .day
    @Published var sourceMode = false
    @Published var folder = ""
    @Published var expanded: Set<String> = []
    @Published var selectedKey: String?
    @Published var search = ""
    @Published var tag: String?
    @Published var settingsOpen = false
    @Published private(set) var folders: [String] = []
    @Published private(set) var notes: [StoredNote] = []
    @Published private(set) var listProblem: String?
    @Published private(set) var loading = false
    private var scanTask: Task<Void, Never>?
    private var editedWhileLoading: Set<String> = []
    private var indexedMode: Mode?
    private var indexedRoot: URL?
    private var tagsByKey: [String: Set<String>] = [:]
    var searchWasFocused = false
    let session = NoteSession()
    let assistant = NoteAssistant()

    var tags: [String] { Array(Set(tagsByKey.values.flatMap { $0 })).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    var isFiltering: Bool { tag != nil || !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func tags(for key: String) -> [String] { (tagsByKey[key] ?? []).sorted() }

    func matching(_ note: StoredNote) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (tag == nil || tagsByKey[note.key]?.contains(tag ?? "") == true) &&
            (query.isEmpty || note.text.localizedCaseInsensitiveContains(query) || fileName(of: note.key).localizedCaseInsensitiveContains(query))
    }

    func reload(model: AppModel) {
        scanTask?.cancel()
        let requested = mode
        let store = model.noteStore(for: mode == .day ? model.noteKey(.day, for: model.now) : "file:")
        let dailyRoot = model.dailyNotesFolder.map { MarkdownNoteStore(root: $0).root }
        if indexedMode != requested || indexedRoot != store?.root {
            folders = []; notes = []; tagsByKey = [:]
        }
        indexedMode = requested
        indexedRoot = store?.root
        editedWhileLoading = []
        listProblem = nil
        session.onRename = { [weak self, weak model] old, new in
            guard let self, let model else { return }
            if self.loading { self.editedWhileLoading.insert(old) }
            self.notes.removeAll { $0.key == old }
            self.tagsByKey[old] = nil
            self.update(new, model: model)
            if self.selectedKey == old { self.selectedKey = new }
        }
        guard let store else { loading = false; return }
        let scan: @Sendable () throws -> Index = {
            let entries = try requested == .day ? store.entries(in: "") : store.tree(excluding: dailyRoot)
            let notes = entries.notes.filter { note in
                if requested == .day { return NoteKeys.isDayKey(note.key) }
                let relative = String(note.key.dropFirst("file:".count))
                let url = store.root.appendingPathComponent(relative)
                return !(url.deletingLastPathComponent().path == dailyRoot?.path && NoteKeys.isDayKey(url.deletingPathExtension().lastPathComponent))
            }
            let tags = Dictionary(uniqueKeysWithValues: notes.map { ($0.key, MarkdownNotes.tags(in: $0.text)) })
            return Index(folders: entries.folders, notes: notes, tags: tags)
        }
        loading = true
        if model.options.demo, model.options.notesPreview != "async" {
            apply(Result { try scan() }, model: model)
        } else {
            // Большое дерево и чтение Markdown-файлов выполняются вне UI.
            let work = Task.detached(priority: .userInitiated, operation: scan)
            scanTask = Task { [weak self, weak model] in
                let result = await withTaskCancellationHandler(operation: { await work.result }, onCancel: { work.cancel() })
                guard !Task.isCancelled, let self, let model else { return }
                self.apply(result, model: model)
            }
        }
    }

    private struct Index: Sendable {
        let folders: [String]
        let notes: [StoredNote]
        let tags: [String: Set<String>]
    }

    private func apply(_ result: Result<Index, Error>, model: AppModel) {
        loading = false
        switch result {
        case .success(let index):
            folders = index.folders; notes = index.notes; tagsByKey = index.tags
            // Если пользователь создавал/правил заметку во время чтения,
            // свежий файл важнее снимка каталога.
            for key in editedWhileLoading { update(key, model: model) }
            if let tag, !tags.contains(tag) { self.tag = nil }
        case .failure(let error):
            listProblem = String(localized: "Папка заметок недоступна: \(error.localizedDescription)")
        }
        editedWhileLoading = []
    }

    func update(_ key: String, model: AppModel) {
        guard (mode == .day) == NoteKeys.isDayKey(key) else { return }
        if loading { editedWhileLoading.insert(key) }
        if let note = try? model.readNote(key) {
            if let index = notes.firstIndex(where: { $0.key == key }) { notes[index] = note }
            else { notes.append(note) }
            tagsByKey[key] = MarkdownNotes.tags(in: note.text)
        } else {
            notes.removeAll { $0.key == key }
            tagsByKey[key] = nil
        }
    }

    func open(_ key: String, model: AppModel, new: Bool = false) {
        session.open(key, model: model, automaticTitle: new)
        selectedKey = key
        sourceMode = false
        if mode == .free { folder = parent(of: key) }
    }

    func choose(_ mode: Mode, model: AppModel) {
        session.close()
        selectedKey = nil
        self.mode = mode
        search = ""
        tag = nil
        reload(model: model)
        if mode == .day { open(model.noteKey(.day, for: model.now), model: model) }
    }

    func newNote(model: AppModel, in target: String? = nil) {
        if mode != .free { choose(.free, model: model) }
        if let target { folder = target }
        search = ""; tag = nil
        guard let key = model.createNote(in: folder) else { return }
        expandParents(folder)
        update(key, model: model)
        open(key, model: model, new: true)
    }

    func fileName(of key: String) -> String {
        key.hasPrefix("file:") ? (String(key.dropFirst(5)) as NSString).lastPathComponent : key + ".md"
    }

    func parent(of key: String) -> String {
        guard key.hasPrefix("file:") else { return "" }
        return (String(key.dropFirst(5)) as NSString).deletingLastPathComponent
    }

    func expandParents(_ path: String) {
        var parent = path
        while !parent.isEmpty { expanded.insert(parent); parent = (parent as NSString).deletingLastPathComponent }
    }

    func toggle(_ path: String) {
        folder = path
        if expanded.contains(path) { expanded.remove(path) } else { expanded.insert(path) }
    }

    /// Используется в демо для выбора открытой ветки дерева.
    func browse(_ path: String, model: AppModel) {
        choose(.free, model: model)
        folder = path
        expandParents(path)
    }
}

struct NotesSectionView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var state: NotesSectionModel
    @ObservedObject private var session: NoteSession
    @ObservedObject private var assistant: NoteAssistant
    @AppStorage("noteOnWhite") private var paper = false
    @FocusState private var searchFocused: Bool
    @ViewState private var deleting: String?
    @ViewState private var compactListOpen = false

    init(state: NotesSectionModel) {
        _state = ObservedObject(wrappedValue: state)
        _session = ObservedObject(wrappedValue: state.session)
        _assistant = ObservedObject(wrappedValue: state.assistant)
    }

    var body: some View {
        SectionPage(.notes) {
            GeometryReader { geometry in
                let compact = geometry.size.width < 600
                if compact {
                    if compactListOpen {
                        VStack(spacing: Space.xs) {
                            HStack {
                                Text("Заметки").font(.headline)
                                Spacer()
                                Button { compactListOpen = false } label: { Label("К заметке", systemImage: "chevron.right") }
                                    .disabled(state.selectedKey == nil)
                            }.padding(.horizontal, Space.lg)
                            list
                        }
                    } else { editor(compact: true).tourSpot(.note) }
                } else {
                    HStack(spacing: 0) {
                        list.frame(width: min(320, max(210, geometry.size.width * 0.32)))
                        Divider()
                        editor(compact: false).tourSpot(.note)
                    }
                }
            }
        }
        .onAppear {
            model.seedDemoNotes()
            state.reload(model: model)
            if state.selectedKey == nil, state.mode == .day { state.open(model.noteKey(.day, for: model.now), model: model) }
            if state.searchWasFocused || state.selectedKey == nil { compactListOpen = true }
        }
        .onDisappear { state.searchWasFocused = searchFocused; session.rememberPosition(); session.finishNaming() }
        .onChange(of: state.selectedKey) { _, key in compactListOpen = key == nil }
        .onReceive(NotificationCenter.default.publisher(for: .noteEdited)) { notification in
            if let key = notification.userInfo?["key"] as? String { state.update(key, model: model) }
        }
        .onChange(of: model.noteRevision) { _, _ in state.reload(model: model); session.reload() }
        .onChange(of: model.notesFolder) { _, _ in if state.mode == .free { state.expanded = []; state.folder = ""; state.choose(.free, model: model) } }
        .onChange(of: model.dailyNotesFolder) { _, _ in if state.mode == .day { state.choose(.day, model: model) } else { state.reload(model: model) } }
        .sheet(isPresented: $state.settingsOpen) { NotePreferencesView().environmentObject(model) }
        .confirmationDialog(String(localized: "Удалить заметку?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { key in
            Button("Удалить", role: .destructive) { delete(key) }
        } message: { _ in Text("Файл заметки будет перемещён в Корзину.") }
    }

    private struct Row: Identifiable {
        let key: String
        let title: String
        let detail: String
        let folder: Bool
        let depth: Int
        let updated: Date?
        var id: String { (folder ? "folder:" : "note:") + key }
    }

    private var rows: [Row] {
        let matching = state.notes.filter { state.matching($0) }
        if state.mode == .day {
            var rows = matching.sorted { $0.key > $1.key }.compactMap { note -> Row? in
                guard let date = NoteKeys.parse(note.key, calendar: model.calendar)?.date else { return nil }
                return Row(key: note.key, title: Format.dayTitle(date), detail: Self.snippet(note.text), folder: false, depth: 0, updated: note.updated)
            }
            let today = model.noteKey(.day, for: model.now)
            if !state.isFiltering {
                for key in Set([today, state.selectedKey ?? today]) where NoteKeys.isDayKey(key) && !rows.contains(where: { $0.key == key }) {
                    if let day = NoteKeys.parse(key, calendar: model.calendar)?.date {
                        rows.append(Row(key: key, title: Format.dayTitle(day), detail: String(localized: "Что важно в этот день…"), folder: false, depth: 0, updated: nil))
                    }
                }
            }
            return rows.sorted { $0.key > $1.key }
        }
        let files = Dictionary(grouping: matching, by: { state.parent(of: $0.key) })
        let directories = Dictionary(grouping: state.folders, by: { ($0 as NSString).deletingLastPathComponent })
        var shown: Set<String> = []
        if state.isFiltering {
            for path in files.keys {
                var folder = path
                while !folder.isEmpty { shown.insert(folder); folder = (folder as NSString).deletingLastPathComponent }
            }
        }
        func children(_ path: String, depth: Int) -> [Row] {
            var result: [Row] = []
            for folder in (directories[path] ?? []).sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) where !state.isFiltering || shown.contains(folder) {
                result.append(Row(key: folder, title: (folder as NSString).lastPathComponent, detail: "", folder: true, depth: depth, updated: nil))
                if state.expanded.contains(folder) || state.isFiltering { result += children(folder, depth: depth + 1) }
            }
            for note in (files[path] ?? []).sorted(by: { $0.key.localizedStandardCompare($1.key) == .orderedAscending }) {
                let title = (state.fileName(of: note.key) as NSString).deletingPathExtension
                result.append(Row(key: note.key, title: title, detail: Self.snippet(note.text), folder: false, depth: depth, updated: note.updated))
            }
            return result
        }
        return children("", depth: 0)
    }

    private static func snippet(_ text: String) -> String {
        let body = MarkdownNotes.content(text).body
        let lines = body.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return lines.prefix(2).map { $0.replacingOccurrences(of: #"^#{1,6}\s+|^[-*+]\s+(\[[ xX]\]\s+)?"#, with: "", options: .regularExpression) }.joined(separator: " · ")
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.xs) {
                GlassPicker("Период", selection: Binding(get: { state.mode }, set: { state.choose($0, model: model) })) {
                    Label("Ежедневные", systemImage: "sun.max").tag(NotesSectionModel.Mode.day)
                    Label("Файлы", systemImage: "folder").tag(NotesSectionModel.Mode.free)
                }.labelsHidden()
                Spacer(minLength: Space.xxs)
                BarIconButton(symbol: "gearshape", help: String(localized: "Настройки заметок")) { state.settingsOpen = true }
                BarIconButton(symbol: "arrow.clockwise", help: String(localized: "Обновить список заметок")) { state.reload(model: model); session.reload(); model.refreshNoteDays() }
            }
            if state.mode == .free {
                HStack(spacing: Space.xs) {
                    Button { state.folder = "" } label: {
                        Label(model.notesFolder?.lastPathComponent ?? "", systemImage: "folder").lineLimit(1)
                    }.buttonStyle(.plain).help(model.notesFolder?.path ?? "")
                    Spacer(minLength: 0)
                    BarIconButton(symbol: "plus", help: String(localized: "Новая заметка")) { state.newNote(model: model) }
                }
                if !state.folder.isEmpty {
                    Text(state.folder).font(.caption).foregroundStyle(Palette.secondaryText).lineLimit(1).truncationMode(.middle)
                }
            } else {
                HStack(spacing: Space.xs) {
                    Label(model.dailyNotesFolder?.lastPathComponent ?? "", systemImage: "folder").font(.callout).lineLimit(1).help(model.dailyNotesFolder?.path ?? "")
                    Spacer()
                    BarIconButton(symbol: "chevron.left", help: String(localized: "Предыдущий день")) { moveDay(-1) }
                    Button("Сегодня") { state.open(model.noteKey(.day, for: model.now), model: model) }.buttonStyle(.plain)
                    BarIconButton(symbol: "chevron.right", help: String(localized: "Следующий день")) { moveDay(1) }
                }
            }
            HStack(spacing: Space.xs) {
                ListSearchField(text: $state.search, focus: $searchFocused, prompt: "Поиск в заметках")
                tagFilter
            }
            if let tag = state.tag {
                HStack { Text("#" + tag).font(.callout).foregroundStyle(Color.accentColor); Spacer(); BarIconButton(symbol: "xmark", help: String(localized: "Сбросить фильтр")) { state.tag = nil } }
            }
            if let problem = state.listProblem { InlineNotice(problem) }
            let rows = rows
            if rows.isEmpty, state.loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if rows.isEmpty {
                EmptyState(symbol: state.isFiltering ? "magnifyingglass" : "note.text", text: state.isFiltering ? String(localized: "Ничего не нашлось") : String(localized: "Заметок пока нет"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: Space.xxs) {
                        ForEach(rows) { row in treeRow(row) }
                    }
                }
            }
        }
        .padding(Space.lg)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Panel())
        .clipShape(RoundedRectangle(cornerRadius: Panel.radius, style: .continuous))
    }

    private var tagFilter: some View {
        Menu {
            Button("Все теги") { state.tag = nil }
            ForEach(state.tags, id: \.self) { tag in
                Button { state.tag = tag } label: { if state.tag == tag { Label("#" + tag, systemImage: "checkmark") } else { Text("#" + tag) } }
            }
        } label: {
            Image(systemName: state.tag == nil ? "tag" : "tag.fill")
                .foregroundStyle(state.tag == nil ? Color.secondary : Color.accentColor)
        }
        .menuStyle(.borderlessButton).fixedSize()
        .labelHelp(state.tag.map { "#" + $0 } ?? String(localized: "Фильтр по тегам"))
    }

    @ViewBuilder private func treeRow(_ row: Row) -> some View {
        if row.folder {
            Button { state.toggle(row.key) } label: {
                HStack(spacing: Space.xs) {
                    Image(systemName: state.expanded.contains(row.key) || state.isFiltering ? "chevron.down" : "chevron.right").font(.caption).frame(width: 14)
                    Image(systemName: "folder").foregroundStyle(Palette.secondaryText)
                    Text(row.title).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, CGFloat(row.depth) * Space.xl)
                .padding(.vertical, Space.sm).padding(.trailing, Space.xs)
                .background(RoundedRectangle(cornerRadius: Radius.sm).fill(state.folder == row.key ? Fill.accentFaint : .clear))
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
            .contextMenu { Button("Новая заметка") { state.newNote(model: model, in: row.key) } }
        } else {
            NoteRow(title: row.title, detail: row.detail, tags: state.tags(for: row.key), selected: state.selectedKey == row.key) {
                state.open(row.key, model: model)
            }
            .padding(.leading, CGFloat(row.depth) * Space.xl)
            .contextMenu {
                if row.updated != nil {
                    Button("Показать в Finder") { if let url = model.noteURL(row.key) { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
                    Button("Удалить…", role: .destructive) {
                        if state.selectedKey == row.key { session.finishNaming(); deleting = state.selectedKey }
                        else { deleting = row.key }
                    }
                }
            }
        }
    }

    private func moveDay(_ step: Int) {
        let day = NoteKeys.shift(dailyDate ?? model.now, by: step, .day, calendar: model.calendar)
        state.open(model.noteKey(.day, for: day), model: model)
    }

    private var dailyDate: Date? {
        guard let key = state.selectedKey, NoteKeys.isDayKey(key) else { return nil }
        return NoteKeys.parse(key, calendar: model.calendar)?.date
    }

    private var editorTitle: String {
        if let dailyDate { return Format.dayTitle(dailyDate) }
        guard let key = state.selectedKey else { return "" }
        return model.noteURL(key)?.lastPathComponent ?? String(localized: "Новая заметка")
    }

    private func editor(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.sm) {
                if compact { BarIconButton(symbol: "sidebar.left", help: String(localized: "Список заметок")) { compactListOpen = true } }
                Text(editorTitle).font(.headline).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: Space.xs)
                if let day = dailyDate {
                    Button { state.sourceMode = false; assistant.agenda(model: model, day: day, session: session) } label: { Image(systemName: "sparkles") }
                        .disabled(assistant.isWorking).labelHelp(String(localized: "Повестка дня"))
                }
                if state.selectedKey != nil {
                    Button { state.sourceMode.toggle() } label: {
                        Label(state.sourceMode ? String(localized: "Редактор") : "Markdown", systemImage: state.sourceMode ? "pencil" : "chevron.left.forwardslash.chevron.right")
                    }.buttonStyle(.bordered).fixedSize()
                    BarIconButton(symbol: paper ? "doc.fill" : "doc", tint: paper ? Color.accentColor : nil, help: String(localized: "Заметка на белом листе и в тёмной теме")) { paper.toggle() }
                }
            }.padding(.horizontal, Space.lg).padding(.vertical, Space.sm)
            if state.selectedKey != nil {
                MarkdownNoteControls(editor: session.editor, visual: state.sourceMode ? nil : session.visualEditor, onImage: session.attachImage)
                    .disabled(session.problem != nil).padding(.horizontal, Space.lg).padding(.bottom, Space.sm)
            }
            Divider().opacity(0.5)
            assistantLine
            if let problem = session.problem { InlineNotice(problem).padding(.horizontal, Space.lg) }
            if let key = state.selectedKey {
                if !state.tags(for: key).isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.xs) {
                            ForEach(state.tags(for: key), id: \.self) { tag in
                                Button("#" + tag) { state.tag = state.tag == tag ? nil : tag }.buttonStyle(.bordered).controlSize(.small)
                            }
                        }
                    }.padding(.horizontal, Space.lg).padding(.top, Space.sm)
                }
                if state.sourceMode { source }
                else {
                    ZStack(alignment: .topLeading) {
                        if session.isEmpty { Text(dailyDate == nil ? String(localized: "Текст заметки…") : String(localized: "Что важно в этот день…"))
                            .foregroundStyle(.secondary).padding(.horizontal, Space.xxl).padding(.vertical, Space.lg).allowsHitTesting(false) }
                        VisualNoteEditor(controller: session.visualEditor, autofocus: true, paper: paper)
                    }.glassFieldSurface(multiline: true, whitePaper: paper).padding(Space.lg)
                }
            } else {
                EmptyState(symbol: "note.text", text: String(localized: "Выберите заметку или создайте новую")).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Panel()).clipShape(RoundedRectangle(cornerRadius: Panel.radius, style: .continuous))
    }

    private var source: some View {
        ZStack(alignment: .topLeading) {
            if session.isEmpty {
                Text(dailyDate == nil ? String(localized: "Текст заметки в Markdown…") : String(localized: "Что важно в этот день…"))
                    .foregroundStyle(paper ? Color.black.opacity(Alpha.disabled) : Color.secondary).padding(.horizontal, Space.xxl).padding(.vertical, Space.lg).allowsHitTesting(false)
            }
            NoteEditorView(controller: session.editor, autofocus: true, inset: NSSize(width: 12, height: 10), onAttach: session.attached, paper: paper, onImage: session.attachImage)
        }.glassFieldSurface(multiline: true, whitePaper: paper).padding(Space.lg)
    }

    @ViewBuilder private var assistantLine: some View {
        switch assistant.state {
        case .idle: EmptyView()
        case .working(let message): HStack { ProgressView().controlSize(.small); Text(message).font(.callout); Spacer() }.padding(Space.sm)
        case .failed(let message, let offline):
            HStack {
                InlineNotice(message)
                if offline { Button("Вставить без модели") { assistant.insertAgendaWithoutModel(session: session) } }
                Button { assistant.dismiss() } label: { Image(systemName: "xmark") }.labelHelp(String(localized: "Закрыть"))
            }.padding(Space.sm)
        }
    }

    private func delete(_ key: String) {
        if state.selectedKey == key { session.close(rename: false); state.selectedKey = nil }
        guard model.deleteNote(key) else { return }
        state.reload(model: model)
    }
}

private struct NoteRow: View {
    let title: String
    let detail: String
    let tags: [String]
    let selected: Bool
    let action: () -> Void
    @ViewState private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).fontWeight(.semibold).lineLimit(1)
                if !detail.isEmpty { Text(detail).font(.callout).foregroundStyle(Palette.secondaryText).lineLimit(1) }
                if !tags.isEmpty { Text(tags.prefix(3).map { "#" + $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Palette.secondaryText).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.md).padding(.vertical, Space.sm)
            .background(RoundedRectangle(cornerRadius: Radius.md).fill(hovered && !selected ? Fill.faint : .clear))
            .overlay(alignment: .leading) { if selected { Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, Space.xs).allowsHitTesting(false) } }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).focusEffectDisabled().onHover { hovered = $0 }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct NotePreferencesView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var daily = true

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Настройки заметок").font(.title2.weight(.semibold))
            folderRow(String(localized: "Папка заметок"), url: model.notesFolder, daily: false)
            folderRow(String(localized: "Папка ежедневных заметок"), url: model.dailyNotesFolder, daily: true)
            Toggle("Название заметки с помощью ИИ", isOn: $model.noteAITitles).disabled(!model.aiEnabled)
            Divider()
            HStack {
                Text("Шаблоны заметок").font(.headline)
                Spacer()
                Picker("Шаблоны заметок", selection: $daily) {
                    Text("Ежедневные").tag(true)
                    Text("Произвольные").tag(false)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Text("Шаблон вставляется при создании. Используйте {{date}} и {{title}}. Пустой шаблон не используется.").font(.callout).foregroundStyle(Palette.secondaryText)
            TextEditor(text: daily ? $model.noteDailyTemplate : $model.noteFreeTemplate)
                .font(.system(.body, design: .monospaced)).scrollContentBackground(.hidden)
                .frame(minHeight: 160).glassFieldSurface(multiline: true)
            HStack {
                Button("Загрузить .md") { importTemplate() }
                Spacer()
                Button("Готово") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }.padding(Space.section).frame(width: 540)
    }

    private func folderRow(_ title: String, url: URL?, daily: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(.callout.weight(.medium))
                Text(url?.path ?? "").font(.caption).foregroundStyle(Palette.secondaryText).lineLimit(1).truncationMode(.middle).help(url?.path ?? "")
            }
            Spacer()
            Button("Выбрать папку") { model.chooseNotesFolder(daily: daily) }.keyboardFocusRing()
        }
    }

    private func importTemplate() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url, let content = try? String(contentsOf: url, encoding: .utf8) else { return }
        if daily { model.noteDailyTemplate = content } else { model.noteFreeTemplate = content }
    }
}
