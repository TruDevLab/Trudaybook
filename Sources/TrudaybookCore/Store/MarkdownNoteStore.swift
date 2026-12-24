import Foundation

/// Файлы Markdown остаются обычными файлами пользователя. Относительные
/// пути ограничены выбранной папкой; ссылки за её пределы не открываются.
public struct MarkdownNoteStore: Sendable {
    public let root: URL
    private static let filePrefix = "file:"

    public init(root: URL) { self.root = root.standardizedFileURL.resolvingSymlinksInPath() }

    public func url(for key: String) throws -> URL {
        let path: String
        if NoteKeys.parse(key) != nil { path = key + ".md" }
        else if key.hasPrefix(Self.filePrefix) { path = String(key.dropFirst(Self.filePrefix.count)) }
        else if NoteKeys.isFreeKey(key) { path = String(key.dropFirst(NoteKeys.freePrefix.count)) + ".md" }
        else { throw CocoaError(.fileReadInvalidFileName) }
        guard (path as NSString).pathExtension.lowercased() == "md" else { throw CocoaError(.fileReadInvalidFileName) }
        return try contained(path)
    }

    public func directory(_ path: String) throws -> URL {
        path.isEmpty ? root : try contained(path)
    }

    private func contained(_ path: String) throws -> URL {
        let components = path.components(separatedBy: "/")
        guard components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        var url = root
        for component in components {
            url.appendPathComponent(component)
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
                throw CocoaError(.fileReadNoPermission)
            }
        }
        let prefix = root.path == "/" ? "/" : root.path + "/"
        guard url.resolvingSymlinksInPath().path.hasPrefix(prefix) else {
            throw CocoaError(.fileReadNoPermission)
        }
        return url
    }

    public func fileKey(for relativePath: String) -> String { Self.filePrefix + relativePath }

    public func key(for relativePath: String) -> String {
        let name = (relativePath as NSString).deletingPathExtension
        if (relativePath as NSString).pathExtension == "md", !name.contains("/"), NoteKeys.parse(name) != nil { return name }
        return Self.filePrefix + relativePath
    }

    public func read(_ key: String) throws -> StoredNote? {
        let url = try url(for: key)
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
            guard values.isRegularFile == true else { throw CocoaError(.fileReadUnsupportedScheme) }
            let text = try String(contentsOf: url, encoding: .utf8)
            let updated = values.contentModificationDate ?? .distantPast
            return StoredNote(key: key, text: text, updated: updated)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }

    public func write(_ text: String, key: String, at date: Date? = nil, createOnly: Bool = false) throws {
        let url = try url(for: key)
        let data = Data(text.utf8)
        if createOnly { try data.write(to: url, options: [.withoutOverwriting]) }
        else { try data.write(to: url, options: [.atomic]) }
        if let date { try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path) }
    }

    /// Удалённая заметка доступна в Корзине Finder.
    public func trash(_ key: String) throws {
        try FileManager.default.trashItem(at: url(for: key), resultingItemURL: nil)
    }

    public func entries(in folder: String, datedKeys: Bool = true) throws -> (folders: [String], notes: [StoredNote]) {
        let directory = try directory(folder)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey, .contentModificationDateKey]
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        var folders: [String] = []
        var notes: [StoredNote] = []
        for url in urls {
            try Task.checkCancellation()
            let values = try url.resourceValues(forKeys: keys)
            guard values.isSymbolicLink != true, values.isPackage != true else { continue }
            let path = folder.isEmpty ? url.lastPathComponent : folder + "/" + url.lastPathComponent
            if values.isDirectory == true { folders.append(path) }
            else if values.isRegularFile == true, url.pathExtension.lowercased() == "md" {
                // Нечитаемый файл всё равно виден в списке. При открытии
                // редактор покажет ошибку и не сможет затереть содержимое.
                let key = datedKeys ? key(for: path) : fileKey(for: path)
                notes.append(StoredNote(key: key, text: (try? String(contentsOf: url, encoding: .utf8)) ?? "",
                                        updated: values.contentModificationDate ?? .distantPast))
            }
        }
        return (folders.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, notes.sorted { $0.updated > $1.updated })
    }
    /// Дерево без скрытых каталогов, пакетов и ссылок. Содержимое обычных
    /// Markdown-файлов нужно для поиска и общего указателя тегов.
    /// Если ежедневные записи и обычные файлы в одном корне, читаем
    /// каждый файл один раз. Дата в подпапке остаётся обычным именем.
    public func tree(excluding excluded: URL? = nil) throws -> (folders: [String], notes: [StoredNote]) {
        var folders: [String] = []
        var notes: [StoredNote] = []
        var pending = [""]
        while let folder = pending.popLast() {
            try Task.checkCancellation()
            let entries: (folders: [String], notes: [StoredNote])
            do { entries = try self.entries(in: folder, datedKeys: false) }
            catch { if folder.isEmpty || error is CancellationError { throw error }; continue }
            let children = entries.folders.filter { folder in
                guard let excluded, let url = try? directory(folder) else { return true }
                return url.standardizedFileURL.path != excluded.standardizedFileURL.path
            }
            folders += children
            if folder.isEmpty, excluded?.standardizedFileURL.path == root.path {
                notes += entries.notes.map { note in
                    let path = String(note.key.dropFirst(Self.filePrefix.count))
                    let day = key(for: path)
                    guard NoteKeys.isDayKey(day) else { return note }
                    return StoredNote(key: day, text: note.text, updated: note.updated)
                }
            } else {
                notes += entries.notes
            }
            pending += children
        }
        return (folders, notes)
    }

    /// Имя файла можно сократить и очистить, текст запроса сохраняем
    /// полностью. Пишем один раз, чтобы при ошибке не осталось пустышки.
    public func createFreeNote(in folder: String, from text: String, template: String,
                               date: String, fallbackTitle: String, dailyRoot: URL?) throws -> String {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = input.prefix { !$0.isNewline }
        let title = first.isEmpty ? fallbackTitle : String(first).replacingOccurrences(
            of: #"^#{1,6}\s+"#, with: "", options: .regularExpression)
        let name = MarkdownNotes.safeTitle(title) ?? fallbackTitle
        let usesTitle = MarkdownNotes.content(template).body.contains("{{title}}")
        var content = MarkdownNotes.template(template, date: date, title: title)
        if !content.isEmpty, !content.hasSuffix("\n") { content += "\n" }
        if !input.isEmpty {
            let body = usesTitle ? input.dropFirst(first.count).trimmingCharacters(in: .newlines)
                : "# " + title + input.dropFirst(first.count)
            if !body.isEmpty {
                if !content.isEmpty, !content.hasSuffix("\n\n") { content += "\n" }
                content += body + "\n"
            }
        }
        return try writeFreeNote(content, in: folder, named: name, dailyRoot: dailyRoot)
    }

    /// При захвате имя файла заполняют отдельно. Первая строка выделения
    /// может быть кодом или частью таблицы, поэтому оставляем её на месте.
    public func createFreeNote(in folder: String, title: String, body: String, template: String,
                               date: String, dailyRoot: URL?) throws -> String {
        guard let name = MarkdownNotes.safeTitle(title) else { throw CocoaError(.fileWriteInvalidFileName) }
        var content = MarkdownNotes.template(template, date: date, title: name)
        if !content.isEmpty {
            if !content.hasSuffix("\n") { content += "\n" }
            if !content.hasSuffix("\n\n") { content += "\n" }
        }
        return try writeFreeNote(content + body, in: folder, named: name, dailyRoot: dailyRoot)
    }

    private func writeFreeNote(_ content: String, in folder: String, named name: String, dailyRoot: URL?) throws -> String {
        // ГГГГ-ММ-ДД.md в общей папке зарезервирован для заметки дня.
        let reserved = folder.isEmpty && dailyRoot?.path == root.path && NoteKeys.isDayKey(name)
        var index = reserved ? 2 : 1
        while true {
            let filename = name + (index == 1 ? "" : " (\(index))") + ".md"
            let key = fileKey(for: folder.isEmpty ? filename : folder + "/" + filename)
            do { try write(content, key: key, createOnly: true); return key }
            catch let failure as CocoaError where failure.code == .fileWriteFileExists { index += 1 }
        }
    }

    public func rename(_ key: String, to title: String) throws -> String {
        guard let safe = MarkdownNotes.safeTitle(title) else { throw CocoaError(.fileWriteInvalidFileName) }
        let source = try url(for: key)
        let folder = source.deletingLastPathComponent()
        let relative = String(folder.path.dropFirst(root.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var index = 1
        while true {
            let filename = safe + (index == 1 ? "" : " (\(index))") + ".md"
            let newKey = fileKey(for: relative.isEmpty ? filename : relative + "/" + filename)
            let destination = try url(for: newKey)
            if destination.path == source.path { return key }
            do { try FileManager.default.moveItem(at: source, to: destination); return newKey }
            catch let failure as CocoaError where failure.code == .fileWriteFileExists { index += 1 }
        }
    }

    /// Разрешаем только локальные изображения внутри корня выбранного
    /// хранилища. Сначала ищем рядом с заметкой, затем от корня.
    public func imageURL(_ reference: URL, noteKey: String) -> URL? {
        guard reference.scheme == nil || reference.isFileURL, let note = try? url(for: noteKey) else { return nil }
        let path = reference.isFileURL ? reference.path : reference.relativeString.removingPercentEncoding ?? reference.relativeString
        let candidates: [URL] = path.hasPrefix("/") ? [URL(fileURLWithPath: path)] : [note.deletingLastPathComponent().appendingPathComponent(path), root.appendingPathComponent(path)]
        let rootPrefix = root.path == "/" ? "/" : root.path + "/"
        for candidate in candidates {
            let standardized = candidate.standardizedFileURL
            guard standardized.path.hasPrefix(rootPrefix), let safe = try? contained(String(standardized.path.dropFirst(rootPrefix.count))),
                  (try? safe.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            return safe
        }
        // Короткие ссылки Obsidian могут указывать на файл вложений в
        // другой подпапке. При совпадении имён не выбираем случайный файл.
        guard !path.contains("/"), !path.isEmpty,
              let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return nil }
        var found: URL?
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true { enumerator.skipDescendants(); continue }
            guard url.lastPathComponent == path, values?.isRegularFile == true, url.path.hasPrefix(rootPrefix),
                  let safe = try? contained(String(url.path.dropFirst(rootPrefix.count))) else { continue }
            if found != nil { return nil }
            found = safe
        }
        return found
    }

    /// Картинки, вставленные в редактор, лежат рядом с заметкой; при
    /// переименовании файла относительная ссылка продолжает работать.
    public func saveImage(_ png: Data, noteKey: String) throws -> String {
        let note = try url(for: noteKey)
        let relative = String(note.deletingLastPathComponent().path.dropFirst(root.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let folder = (relative.isEmpty ? "" : relative + "/") + ".attachments"
        let directory = try contained(folder)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let filename = UUID().uuidString + ".png"
        let target = try contained(folder + "/" + filename)
        try png.write(to: target, options: [.withoutOverwriting])
        return ".attachments/" + filename
    }

}
