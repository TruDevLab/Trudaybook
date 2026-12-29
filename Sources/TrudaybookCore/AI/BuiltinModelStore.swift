import CryptoKit
import Darwin
import Foundation

/// Имя из GGUF используется только для показа. Две версии с одинаковым
/// названием могут содержать разные токенизаторы, шаблоны и веса.
public struct BuiltinModelStore: Sendable {
    public enum Failure: Error, Equatable { case unsupported, disk, access, missing }

    private static let titleKey = "com.trudaybook.Trudaybook.modelName"
    private let root: URL
    private let blobs: URL
    private let bytes: Int64
    private let digest: String
    private let tryClone: Bool

    var fileName: String { digest + ".gguf" }

    public init(demo: Bool, model: BuiltinModel = BuiltinModel.primary.model) {
        let files = FileManager.default
        let base = files.urls(for: demo ? .cachesDirectory : .applicationSupportDirectory, in: .userDomainMask)[0]
        self.init(root: base.appendingPathComponent(demo ? "TrudaybookDemo" : "Trudaybook"),
                  blobs: files.homeDirectoryForCurrentUser.appendingPathComponent(".ollama/models/blobs"),
                  bytes: model.bytes, digest: model.digest)
    }

    init(root: URL, blobs: URL, bytes: Int64, digest: String, tryClone: Bool = true) {
        self.root = root
        self.blobs = blobs
        self.bytes = bytes
        self.digest = digest
        self.tryClone = tryClone
    }

    /// Быстрые проверки для настроек. Содержимому доверяем только после openVerified().
    public var installed: Bool {
        guard let directory = try? folder(create: false) else { return false }
        defer { close(directory) }
        return (try? ownedFile(in: directory, name: fileName))?.st_size == bytes
    }

    public var ollamaSource: URL? {
        guard Self.validDigest(digest) else { return nil }
        let source = blobs.appendingPathComponent("sha256-" + digest)
        guard let file = try? Self.openSource(source, bytes: bytes) else { return nil }
        close(file)
        return source
    }

    /// Предварительно скачанный GGUF можно установить без второго обращения
    /// в сеть. Имя и размер нужны только для показа кнопки, SHA сверяем заново.
    public var cachedSource: URL? {
        let entry = BuiltinModel.primary
        guard entry.model.id == digest else { return nil }
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TrudaybookInference/Models")
            .appendingPathComponent(entry.url.lastPathComponent)
        guard let file = try? Self.openSource(url, bytes: bytes) else { return nil }
        close(file)
        return url
    }

    public func install(from url: URL, progress: @Sendable (Double) -> Void) throws {
        try Task.checkCancellation()
        let input = try Self.openSource(url, bytes: bytes)
        defer { close(input) }
        let directory = try folder(create: true)
        defer { close(directory) }
        let temporary = "." + UUID().uuidString + ".part"
        let copy = try stage(input, in: directory, name: temporary, progress: progress)
        defer { close(copy); unlinkat(directory, temporary, 0) }
        try commit(in: directory, temporary: temporary)
        progress(1)
    }

    // MARK: - Свои модели

    /// Заголовок проверяем до выделения места. Совместимость с движком
    /// определяет служба в песочнице на независимой копии.
    public static func customBytes(at url: URL) throws -> Int64 {
        let input = try openSource(url)
        defer { close(input) }
        return try ggufSize(input)
    }

    private static func ggufSize(_ file: Int32) throws -> Int64 {
        var info = stat()
        var header = [UInt8](repeating: 0, count: 8)
        guard fstat(file, &info) == 0 else { throw Failure.access }
        guard info.st_size >= 24, pread(file, &header, 8, 0) == 8,
              header.prefix(4).elementsEqual("GGUF".utf8),
              [2, 3].contains(header[4]), header.suffix(3).allSatisfy({ $0 == 0 }) else {
            throw Failure.unsupported
        }
        return info.st_size
    }

    public static func importCustom(from url: URL, demo: Bool, progress: @Sendable (Double) -> Void,
                                    validate: @Sendable (FileHandle) async throws -> String) async throws -> BuiltinModel {
        try await Self(demo: demo).importCustom(from: url, progress: progress, validate: validate)
    }

    func importCustom(from url: URL, progress: @Sendable (Double) -> Void,
                      validate: @Sendable (FileHandle) async throws -> String) async throws -> BuiltinModel {
        try Task.checkCancellation()
        let input = try Self.openSource(url)
        defer { close(input) }
        let size = try Self.ggufSize(input)
        // Сначала распознаём уже установленный файл. На другом томе новая копия
        // даже на время проверки могла бы потребовать ещё несколько гигабайт.
        let id = try Self.checksum(input, count: size) { progress($0 * 0.4) }
        let known = Self.knownModel(id: id)
        let store = Self(root: root, blobs: blobs, bytes: size, digest: id, tryClone: tryClone)
        let directory = try store.folder(create: true)
        defer { close(directory) }
        if store.installed, let existing = try? store.openVerified() {
            defer { try? existing.close() }
            // У копии от прежней версии может не быть имени. Тогда при явном
            // импорте запишем его вместе с заново проверенной копией ниже.
            let name = Self.customTitle(existing.fileDescriptor)
            if let model = known ?? name.map({ BuiltinModel(id: id, name: $0, bytes: size) }) {
                _ = try await validate(existing)
                try Task.checkCancellation()
                progress(1)
                return model
            }
        }
        try Task.checkCancellation()
        let temporary = "." + UUID().uuidString + ".part"
        let copy = try store.stage(input, in: directory, name: temporary) { progress(0.4 + $0 * 0.55) }
        defer { close(copy); unlinkat(directory, temporary, 0) }
        let descriptor = fcntl(copy, F_DUPFD_CLOEXEC, 0)
        guard descriptor >= 0 else { throw Failure.access }
        let reader = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? reader.close() }
        var before = stat()
        guard fstat(copy, &before) == 0 else { throw Failure.access }
        progress(0.95)
        let title = try await validate(reader)
        try Task.checkCancellation()
        try store.checkIdentity(before, in: directory, name: temporary)
        let model = known ?? BuiltinModel(id: id, name: Self.title(title, source: url, id: id), bytes: size)
        // Имя переносится вместе с файлом одним renameat. Прерванный импорт
        // не оставит отдельной записи каталога без весов или наоборот.
        if known == nil {
            let label = Data(model.name.utf8)
            guard fchmod(copy, 0o600) == 0,
                  label.withUnsafeBytes({ fsetxattr(copy, Self.titleKey, $0.baseAddress, $0.count, 0, 0) }) == 0,
                  fchmod(copy, 0o400) == 0 else { throw Self.fileError() }
        }
        try store.commit(in: directory, temporary: temporary)
        progress(1)
        return model
    }

    private static func knownModel(id: String) -> BuiltinModel? {
        id == BuiltinModel.primary.model.id ? BuiltinModel.primary.model : nil
    }

    public static func customModels(demo: Bool) -> [BuiltinModel] {
        Self(demo: demo).customModels()
    }

    func customModels() -> [BuiltinModel] {
        guard let directory = try? folder(create: false) else { return [] }
        guard let listing = fdopendir(directory) else { close(directory); return [] }
        defer { closedir(listing) }
        var result: [BuiltinModel] = []
        while let entry = readdir(listing) {
            let item = entry.pointee
            let name = withUnsafeBytes(of: item.d_name) { String(decoding: $0.prefix(Int(item.d_namlen)), as: UTF8.self) }
            guard name.hasSuffix(".gguf") else { continue }
            let id = String(name.dropLast(5))
            guard Self.validDigest(id), Self.knownModel(id: id) == nil,
                  let info = try? ownedFile(in: directory, name: name), info.st_size >= 24,
                  let file = try? Self.readOnly(in: directory, name: name, bytes: info.st_size) else { continue }
            defer { close(file) }
            guard let title = Self.customTitle(file) else { continue }
            result.append(BuiltinModel(id: id, name: title, bytes: info.st_size))
        }
        return result.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    private static func customTitle(_ file: Int32) -> String? {
        var data = [UInt8](repeating: 0, count: 256)
        let length = fgetxattr(file, titleKey, &data, 256, 0, 0)
        guard length > 0, let value = String(bytes: data.prefix(length), encoding: .utf8) else { return nil }
        let name = cleanTitle(value)
        return name.isEmpty ? nil : name
    }

    private static func title(_ suggestion: String, source: URL, id: String) -> String {
        let name = cleanTitle(suggestion)
        if !name.isEmpty { return name }
        let fallback = cleanTitle(source.deletingPathExtension().lastPathComponent)
        return fallback.isEmpty ? "GGUF " + id.prefix(8) : fallback
    }

    private static func cleanTitle(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_().+"))
        let text = String(String.UnicodeScalarView(value.unicodeScalars.prefix(64).map { allowed.contains($0) ? $0 : " " }))
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func validDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    // MARK: - Общая подготовка и открытие модели

    private func stage(_ input: Int32, in directory: Int32, name temporary: String,
                       progress: (Double) -> Void) throws -> Int32 {
        let cloned = tryClone && fclonefileat(input, directory, temporary, UInt32(CLONE_NOOWNERCOPY)) == 0
        var cleanup = cloned
        defer { if cleanup { unlinkat(directory, temporary, 0) } }
        if !cloned {
            // На другом томе клон невозможен. Оставляем запас как при скачивании в Ollama.
            var volume = statfs()
            guard fstatfs(directory, &volume) == 0 else { throw Failure.access }
            guard Int64(volume.f_bavail) * Int64(volume.f_bsize) - Ollama.diskReserve >= bytes else {
                throw Failure.disk
            }
            let output = openat(directory, temporary, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o400)
            guard output >= 0 else { throw Self.fileError() }
            cleanup = true
            defer { close(output) }
            try Self.readBlocks(input, bytes: bytes, progress: { progress($0 * 0.5) }) { block in
                var written = 0
                while written < block.count {
                    let n = write(output, block.baseAddress! + written, block.count - written)
                    if n < 0 && errno == EINTR { continue }
                    guard n > 0 else { throw Self.fileError() }
                    written += n
                }
            }
            guard fsync(output) == 0 else { throw Self.fileError() }
        }
        let copy = try Self.readOnly(in: directory, name: temporary, bytes: bytes)
        defer { if cleanup { close(copy) } }
        guard fchmod(copy, 0o400) == 0 else { throw Failure.access }
        try verify(copy, in: directory, name: temporary) { progress(cloned ? $0 : 0.5 + $0 * 0.5) }
        cleanup = false
        return copy
    }

    private func commit(in directory: Int32, temporary: String) throws {
        try Task.checkCancellation()
        // Если файл по этому имени был подменён ссылкой, не трогаем его.
        _ = try ownedFile(in: directory, name: fileName)
        guard renameat(directory, temporary, directory, fileName) == 0 else { throw Self.fileError() }
    }

    /// В службу передаётся тот самый дескриптор, по которому проверены все байты.
    /// Повторное открытие по пути после проверки допускало бы подмену файла.
    public func openVerified() throws -> FileHandle {
        let directory = try folder(create: false)
        defer { close(directory) }
        let file = try Self.readOnly(in: directory, name: fileName, bytes: bytes)
        do {
            try verify(file, in: directory, name: fileName) { _ in }
            return FileHandle(fileDescriptor: file, closeOnDealloc: true)
        } catch {
            close(file)
            throw error
        }
    }

    public func remove() throws {
        let directory: Int32
        do { directory = try folder(create: false) } catch Failure.missing { return }
        defer { close(directory) }
        guard try ownedFile(in: directory, name: fileName) != nil else { return }
        guard unlinkat(directory, fileName, 0) == 0 else { throw Self.fileError() }
    }

    // MARK: - Доступ без переходов по ссылкам

    private static func fileError() -> Failure {
        switch errno {
        case ENOENT: .missing
        case ENOSPC, EDQUOT: .disk
        default: .access
        }
    }

    /// Все операции с именами выполняем относительно открытой папки. Подмена Models
    /// ссылкой не должна перенаправить импорт или удаление в чужой каталог.
    private func folder(create: Bool) throws -> Int32 {
        guard Self.validDigest(digest), bytes > 0 else { throw Failure.unsupported }
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC
        var directory = open(root.deletingLastPathComponent().path, flags)
        guard directory >= 0 else { throw Self.fileError() }
        do {
            for name in [root.lastPathComponent, "Models"] {
                if create, mkdirat(directory, name, 0o700) != 0, errno != EEXIST { throw Self.fileError() }
                let next = openat(directory, name, flags)
                guard next >= 0 else { throw Self.fileError() }
                close(directory)
                directory = next
                var info = stat()
                guard fstat(directory, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o022 == 0 else {
                    throw Failure.access
                }
            }
            return directory
        } catch {
            close(directory)
            throw error
        }
    }

    private func ownedFile(in directory: Int32, name: String) throws -> stat? {
        var info = stat()
        guard fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            if errno == ENOENT { return nil }
            throw Self.fileError()
        }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(), info.st_nlink == 1 else {
            throw Failure.access
        }
        return info
    }

    private static func openSource(_ url: URL, bytes: Int64? = nil) throws -> Int32 {
        guard url.isFileURL, (url.host ?? "").isEmpty, !url.path.utf8.contains(0) else { throw Failure.access }
        return try readOnly(in: AT_FDCWD, name: url.path, bytes: bytes, imported: false)
    }

    private static func readOnly(in directory: Int32, name: String, bytes: Int64?, imported: Bool = true) throws -> Int32 {
        // O_NONBLOCK не даст зависнуть на именованном канале до проверки типа.
        let file = openat(directory, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard file >= 0 else { throw Self.fileError() }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              !imported || (info.st_uid == geteuid() && info.st_nlink == 1) else {
            close(file)
            throw Failure.access
        }
        if let bytes, info.st_size != bytes {
            close(file)
            throw Failure.unsupported
        }
        return file
    }

    private func verify(_ file: Int32, in directory: Int32, name: String, progress: (Double) -> Void) throws {
        var before = stat()
        guard fstat(file, &before) == 0 else { throw Failure.access }
        let actual = try Self.checksum(file, count: bytes, progress: progress)
        guard actual == digest else { throw Failure.unsupported }
        try checkIdentity(before, in: directory, name: name)
    }

    private func checkIdentity(_ before: stat, in directory: Int32, name: String) throws {
        guard let after = try ownedFile(in: directory, name: name), after.st_size == bytes,
              before.st_dev == after.st_dev, before.st_ino == after.st_ino,
              before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
              before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec else {
            throw Failure.unsupported
        }
    }

    private static func checksum(_ file: Int32, count: Int64, progress: (Double) -> Void) throws -> String {
        var hash = SHA256()
        try readBlocks(file, bytes: count, progress: progress) { hash.update(bufferPointer: $0) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func readBlocks(_ file: Int32, bytes: Int64, progress: (Double) -> Void,
                                   consume: (UnsafeRawBufferPointer) throws -> Void) throws {
        var buffer = [UInt8](repeating: 0, count: 4 << 20)
        var done: Int64 = 0
        try buffer.withUnsafeMutableBytes { raw in
            while done < bytes {
                try Task.checkCancellation()
                let n = pread(file, raw.baseAddress!, min(raw.count, Int(bytes - done)), done)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw Failure.access }
                try consume(UnsafeRawBufferPointer(rebasing: raw[..<n]))
                done += Int64(n)
                if done < bytes { progress(Double(done) / Double(bytes)) }
            }
        }
        try Task.checkCancellation()
    }
}
