import Foundation
import Testing
@testable import TrudaybookCore

@Suite("Каталог встроенных моделей")
struct BuiltinCatalogueTests {
    private let entry = BuiltinModel.primary
    private let gib: Int64 = 1 << 30

    @Test("У единственной предлагаемой модели закреплены ревизия, размер и контрольная сумма")
    func primary() {
        #expect(entry.model.id.count == 64)
        #expect(entry.model.id.allSatisfy { $0.isHexDigit })
        #expect(entry.model.bytes == 2_740_937_888)
        #expect(entry.minimumRAM == 8 * gib)
        #expect(entry.revision.count == 40)
        #expect(entry.url.path.contains("/resolve/" + entry.revision + "/"))
        #expect(entry.url.lastPathComponent == "Qwen3.5-4B-Q4_K_M.gguf")
        #expect(BuiltinModelDownload.allowed(entry.url))
    }

    @Test("При любом запасе памяти рекомендуем только 4B, для загрузки учитываем место на диске")
    func capacity() {
        let primary = BuiltinModel.primary.model
        #expect(primary.name == "Qwen3.5 4B")
        func pick(_ ram: Int64, disk: Int64 = 30 << 30, local: Bool = false) -> BuiltinModel? {
            BuiltinModel.recommendation(ram: ram * gib, disk: disk, needsDownload: !local)
        }
        #expect(pick(4) == nil)
        for ram: Int64 in [8, 16, 24, 32, 64, 128] {
            #expect(pick(ram) == primary)
        }
        let needed = primary.bytes + Ollama.diskReserve
        #expect(pick(24, disk: needed) == primary)
        #expect(pick(24, disk: needed - 1) == nil)
        #expect(pick(24, disk: 0, local: true) == primary)
        #expect(pick(4, disk: 0, local: true) == nil)
    }

    @Test("Обновление сохраняет прежний выбор. Удалённую модель не подменяем")
    func selection() {
        let small = entry.model
        let own = BuiltinModel(id: String(repeating: "a", count: 64), name: small.name, bytes: 42)
        let installed = [small, own]
        #expect(BuiltinModel.choose(id: small.id, installed: installed) == small)
        #expect(BuiltinModel.choose(id: own.id, installed: installed) == own)
        #expect(BuiltinModel.choose(id: own.id, installed: [small]) == nil)
        #expect(BuiltinModel.choose(id: "", installed: [small]) == nil)
        #expect(BuiltinModel.choose(id: nil, installed: installed) == nil)
        #expect(BuiltinModel.choose(id: nil, installed: [small]) == small)
    }

    @Test("Загрузчик отклоняет посторонние узлы, учётные данные и незащищённые адреса")
    func destinations() {
        for name in ["https://us.aws.cdn.hf.co/x", "https://cas-bridge.xethub.hf.co/get"] {
            #expect(BuiltinModelDownload.allowed(URL(string: name)))
        }
        for name in ["https://evilcdn.hf.co/a", "https://huggingface.co.bad.example/x",
                     "https://user:secret@huggingface.co/x", "http://cdn.hf.co/a",
                     "https://huggingface.co:444/x", "file:///tmp/x", "https://127.0.0.1/x"] {
            #expect(!BuiltinModelDownload.allowed(URL(string: name)))
        }
    }

    @Test("Пользовательская модель не задаёт адрес загрузки")
    func foreign() async {
        let model = BuiltinModel(id: entry.model.id, name: "https://example.test", bytes: 20)
        await #expect(throws: BuiltinModelDownload.Failure.source) {
            try await BuiltinModelDownload.install(model, demo: true) { _ in }
        }
    }

    @Test("Загрузчик записывает файл во временный каталог, отклоняет ошибки и обрыв без сети")
    func fixture() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ModelFixture.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        func request(_ path: String) async throws -> URL {
            try await BuiltinModelDownload.fetch(URL(string: "https://huggingface.co/" + path)!,
                                                 bytes: 4, session: session) { _ in }
        }
        let downloaded = try await request("ok")
        defer { try? FileManager.default.removeItem(at: downloaded) }
        #expect(try Data(contentsOf: downloaded) == ModelFixture.bytes)
        let fd = open(downloaded.path, O_RDONLY | O_NOFOLLOW_ANY)
        #expect(fd >= 0)
        if fd >= 0 { close(fd) }
        await #expect(throws: BuiltinModelDownload.Failure.source) { _ = try await request("missing") }
        await #expect(throws: BuiltinModelDownload.Failure.size) { _ = try await request("short") }
    }
}

private final class ModelFixture: URLProtocol, @unchecked Sendable {
    static let bytes = Data("GGUF".utf8)
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let response = HTTPURLResponse(url: url, statusCode: url.lastPathComponent == "missing" ? 404 : 200,
                                       httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: url.lastPathComponent == "short" ? Data([1]) : Self.bytes)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
