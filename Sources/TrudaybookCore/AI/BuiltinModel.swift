import Foundation

/// Одна запись соответствует конкретному файлу, независимо от имени на диске.
public struct BuiltinModel: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let bytes: Int64

    public var digest: String { id }

    public init(id: String, name: String, bytes: Int64) {
        self.id = id
        self.name = name
        self.bytes = bytes
    }
}

extension BuiltinModel {
    public struct Entry: Sendable {
        public let model: BuiltinModel
        let repository: String
        let revision: String
        let memoryGiB: Int64

        /// Ревизия, длина и SHA принадлежат конкретному файлу Q4_K_M.
        /// Названия из пользовательских файлов в адреса не подставляются.
        public var url: URL {
            URL(string: "https://huggingface.co/unsloth/\(repository)-GGUF/resolve/\(revision)/\(repository)-Q4_K_M.gguf?download=true")!
        }
        public var minimumRAM: Int64 { memoryGiB << 30 }
    }

    /// В проверках писем 4B отвечала быстрее. Сам по себе запас памяти
    /// не даёт оснований предложить более тяжёлую модель.
    public static let primary = Entry(
        model: BuiltinModel(id: "00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4",
                            name: "Qwen3.5 4B", bytes: 2_740_937_888),
        repository: "Qwen3.5-4B", revision: "e87f176479d0855a907a41277aca2f8ee7a09523", memoryGiB: 8
    )

    public static func recommendation(ram: Int64, disk: Int64, needsDownload: Bool) -> BuiltinModel? {
        guard ram >= primary.minimumRAM,
              !needsDownload || disk >= primary.model.bytes + Ollama.diskReserve else { return nil }
        return primary.model
    }

    public static func choose(id: String?, installed: [BuiltinModel]) -> BuiltinModel? {
        // Пропавшую или удалённую модель не заменяем другой молча.
        if let id { return installed.first { $0.id == id } }
        return installed.count == 1 ? installed.first : nil
    }
}
