import CryptoKit
import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Копия встроенной модели")
struct BuiltinModelStoreTests {
    private struct Sample {
        let files = FileManager.default
        // /tmp — символьная ссылка. Хранилище намеренно не проходит по ссылкам.
        let base = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
        let data: Data
        let source: URL
        let store: BuiltinModelStore
        var root: URL { base.appendingPathComponent("TrudaybookDemo") }
        var folder: URL { root.appendingPathComponent("Models") }
        var model: URL { folder.appendingPathComponent(store.fileName) }

        init(tryClone: Bool = true, data: Data = Data("GGUF sample".utf8)) throws {
            self.data = data
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            source = base.appendingPathComponent("sha256-" + digest)
            store = BuiltinModelStore(root: base.appendingPathComponent("TrudaybookDemo"), blobs: base,
                                      bytes: Int64(data.count), digest: digest, tryClone: tryClone)
            try files.createDirectory(at: base, withIntermediateDirectories: false)
            try data.write(to: source)
        }

        func cleanUp() { try? files.removeItem(at: base) }
    }

    private static let gguf = Data([71, 71, 85, 70, 3, 0, 0, 0]) + Data(repeating: 0, count: 16)

    @Test("Путь к штатной модели и своему файлу зависит только от SHA-256")
    func fileName() {
        #expect(BuiltinModelStore(demo: false).fileName == BuiltinModel.primary.model.id + ".gguf")
        let another = BuiltinModel(id: String(repeating: "a", count: 64), name: "../Qwen3", bytes: 42)
        #expect(BuiltinModelStore(demo: true, model: another).fileName == another.id + ".gguf")
    }

    @Test("Некорректный идентификатор не попадает в путь")
    func invalidID() throws {
        let sample = try Sample()
        defer { sample.cleanUp() }
        for id in ["../other", "", String(repeating: "0", count: 63), String(repeating: "G", count: 64)] {
            let store = BuiltinModelStore(root: sample.root, blobs: sample.base,
                                          bytes: Int64(sample.data.count), digest: id)
            #expect(!store.installed)
            #expect(store.ollamaSource == nil)
            #expect(throws: BuiltinModelStore.Failure.unsupported) { try store.remove() }
            #expect(throws: BuiltinModelStore.Failure.unsupported) { try store.openVerified() }
            #expect(throws: BuiltinModelStore.Failure.unsupported) { try store.install(from: sample.source) { _ in } }
        }
    }

    @Test("Свои файлы с одинаковым именем независимы, повторный импорт не меняет копию", arguments: [true, false])
    func customModels(tryClone: Bool) async throws {
        let sample = try Sample(tryClone: tryClone, data: Self.gguf)
        defer { sample.cleanUp() }
        let store = sample.store
        #expect(try BuiltinModelStore.customBytes(at: sample.source) == Int64(sample.data.count))
        let first = try await store.importCustom(from: sample.source, progress: { _ in }) { reader in
            #expect(fcntl(reader.fileDescriptor, F_GETFL) & O_ACCMODE == O_RDONLY)
            let contents = try reader.readToEnd()
            #expect(contents == sample.data)
            #expect(store.customModels().isEmpty)
            return "Qwen/3\n\u{202e}Test"
        }
        #expect(first.name == "Qwen 3 Test")
        #expect(store.installed)
        let attributes = try sample.files.attributesOfItem(atPath: sample.model.path)
        let again = try await store.importCustom(from: sample.source, progress: { _ in }) { _ in "Qwen 3" }
        #expect(again == first)
        let after = try sample.files.attributesOfItem(atPath: sample.model.path)
        #expect(after[.systemFileNumber] as? NSNumber == attributes[.systemFileNumber] as? NSNumber)
        let otherData = Self.gguf + Data([1])
        try otherData.write(to: sample.source)
        let second = try await store.importCustom(from: sample.source, progress: { _ in }) { _ in "Qwen 3 Test" }
        #expect(first.id != second.id)
        let reloaded = BuiltinModelStore(root: sample.root, blobs: sample.base, bytes: second.bytes, digest: second.id)
        #expect(reloaded.customModels() == [first, second].sorted { $0.id < $1.id })
        try sample.files.removeItem(at: sample.source)
        try store.remove()
        #expect(reloaded.customModels() == [second])
        let file = try reloaded.openVerified()
        defer { try? file.close() }
        #expect(try file.readToEnd() == otherData)
        try reloaded.remove()
        #expect(store.customModels().isEmpty)
    }

    @Test("Безымянная копия появляется в списке только после явного импорта")
    func explicitImport() async throws {
        let sample = try Sample(data: Self.gguf)
        defer { sample.cleanUp() }
        try sample.store.install(from: sample.source) { _ in }
        #expect(sample.store.customModels().isEmpty)
        let imported = try await sample.store.importCustom(from: sample.source, progress: { _ in }) { _ in "Своя модель" }
        #expect(sample.store.customModels() == [imported])
    }

    @Test("Повреждённые или отклонённые движком файлы и ссылки не попадают в список")
    func rejectCustom() async throws {
        let sample = try Sample(data: Self.gguf)
        defer { sample.cleanUp() }
        let store = sample.store
        await #expect(throws: BuiltinModelStore.Failure.unsupported) {
            try await store.importCustom(from: sample.source, progress: { _ in }) { _ in
                throw BuiltinModelStore.Failure.unsupported
            }
        }
        #expect(try sample.files.contentsOfDirectory(atPath: sample.folder.path).isEmpty)
        _ = try await store.importCustom(from: sample.source, progress: { _ in }) { _ in "Свой файл" }
        try sample.files.removeItem(at: sample.model)
        try sample.files.createSymbolicLink(at: sample.model, withDestinationURL: sample.source)
        #expect(store.customModels().isEmpty)
        #expect(throws: BuiltinModelStore.Failure.access) { try BuiltinModelStore.customBytes(at: sample.model) }
        for data in [Data(), Data(repeating: 0, count: 64), Data(Self.gguf.prefix(8))] {
            try data.write(to: sample.source)
            #expect(throws: BuiltinModelStore.Failure.unsupported) { try BuiltinModelStore.customBytes(at: sample.source) }
            await #expect(throws: BuiltinModelStore.Failure.unsupported) {
                try await store.importCustom(from: sample.source, progress: { _ in }) { _ in
                    Issue.record("Проверили неподходящий файл в службе")
                    return ""
                }
            }
        }
    }

    @Test("Отмена проверки в службе оставляет только исходный файл")
    func cancelValidation() async throws {
        let sample = try Sample(data: Self.gguf)
        defer { sample.cleanUp() }
        let request = Task {
            try await sample.store.importCustom(from: sample.source, progress: { _ in }) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return "Модель"
            }
        }
        await #expect(throws: CancellationError.self) { try await request.value }
        #expect(try sample.files.contentsOfDirectory(atPath: sample.folder.path).isEmpty)
        #expect(try Data(contentsOf: sample.source) == sample.data)
    }

    @Test("Подмена временного файла во время проверки не меняет каталог")
    func changedWhileChecking() async throws {
        let sample = try Sample(data: Self.gguf)
        defer { sample.cleanUp() }
        await #expect(throws: BuiltinModelStore.Failure.unsupported) {
            try await sample.store.importCustom(from: sample.source, progress: { _ in }) { _ in
                let contents = try sample.files.contentsOfDirectory(at: sample.folder, includingPropertiesForKeys: nil)
                let staged = try #require(contents.first { $0.pathExtension == "part" })
                try Data(repeating: 0, count: sample.data.count).write(to: staged, options: .atomic)
                return "Проверено"
            }
        }
        #expect(sample.store.customModels().isEmpty)
        #expect(try sample.files.contentsOfDirectory(atPath: sample.folder.path).isEmpty)
        #expect(try Data(contentsOf: sample.source) == sample.data)
    }

    @Test("Импорт независим от исходного файла и даёт дескриптор для чтения с начала", arguments: [true, false])
    func importModel(tryClone: Bool) throws {
        let sample = try Sample(tryClone: tryClone)
        defer { sample.cleanUp() }
        let store = sample.store
        #expect(store.ollamaSource == sample.source)
        #expect(!store.installed)
        #expect(throws: BuiltinModelStore.Failure.missing) { try store.openVerified() }
        try store.install(from: sample.source) { _ in }
        #expect(store.installed)
        try sample.files.removeItem(at: sample.source)
        #expect(store.ollamaSource == nil)
        let handle = try store.openVerified()
        defer { try? handle.close() }
        #expect(fcntl(handle.fileDescriptor, F_GETFL) & O_ACCMODE == O_RDONLY)
        #expect(try handle.readToEnd() == sample.data)
        try store.remove()
        try store.remove()
        #expect(!store.installed)
    }

    @Test("Совпадение имени и размера не заменяет проверку SHA-256")
    func verifyOnImportAndOpen() throws {
        let sample = try Sample()
        defer { sample.cleanUp() }
        let store = sample.store
        try store.install(from: sample.source) { _ in }
        let invalid = Data(repeating: 0, count: sample.data.count)
        try invalid.write(to: sample.source)
        #expect(throws: BuiltinModelStore.Failure.unsupported) { try store.install(from: sample.source) { _ in } }
        #expect(try Data(contentsOf: sample.model) == sample.data)
        #expect(try sample.files.contentsOfDirectory(atPath: sample.folder.path) == [sample.model.lastPathComponent])
        try invalid.write(to: sample.model, options: .atomic)
        #expect(throws: BuiltinModelStore.Failure.unsupported) { try store.openVerified() }
        try Data().write(to: sample.source)
        #expect(store.ollamaSource == nil)
        #expect(throws: BuiltinModelStore.Failure.unsupported) { try store.install(from: sample.source) { _ in } }
    }

    @Test("Импорт и удаление не переходят по ссылкам")
    func links() throws {
        let sample = try Sample()
        defer { sample.cleanUp() }
        let store = sample.store
        let link = sample.base.appendingPathComponent("weights.gguf")
        try sample.files.createSymbolicLink(at: link, withDestinationURL: sample.source)
        #expect(throws: BuiltinModelStore.Failure.access) { try store.install(from: link) { _ in } }
        try sample.files.createDirectory(at: sample.root, withIntermediateDirectories: false)
        try sample.files.createSymbolicLink(at: sample.folder, withDestinationURL: sample.base)
        #expect(throws: BuiltinModelStore.Failure.access) { try store.install(from: sample.source) { _ in } }
        try sample.files.removeItem(at: sample.folder)
        try sample.files.createDirectory(at: sample.folder, withIntermediateDirectories: false)
        for symbolic in [true, false] {
            if symbolic {
                try sample.files.createSymbolicLink(at: sample.model, withDestinationURL: sample.source)
            } else {
                try sample.files.linkItem(at: sample.source, to: sample.model)
            }
            #expect(!store.installed)
            #expect(throws: BuiltinModelStore.Failure.access) { try store.openVerified() }
            #expect(throws: BuiltinModelStore.Failure.access) { try store.remove() }
            #expect(throws: BuiltinModelStore.Failure.access) { try store.install(from: sample.source) { _ in } }
            try sample.files.removeItem(at: sample.model)
        }
        #expect(try Data(contentsOf: sample.source) == sample.data)
    }

    @Test("Отмена в процессе копирования или проверки сохраняет прежнюю копию", arguments: [true, false])
    func cancel(tryClone: Bool) async throws {
        let sample = try Sample(tryClone: tryClone, data: Data(repeating: 7, count: 5 << 20))
        defer { sample.cleanUp() }
        let store = sample.store
        try store.install(from: sample.source) { _ in }
        let request = Task {
            try store.install(from: sample.source) { progress in
                if progress > 0 && progress < 1 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await request.value }
        #expect(try sample.files.contentsOfDirectory(atPath: sample.folder.path) == [sample.model.lastPathComponent])
        #expect(try Data(contentsOf: sample.model) == sample.data)
        try store.remove()
        #expect(try Data(contentsOf: sample.source) == sample.data)
    }
}
