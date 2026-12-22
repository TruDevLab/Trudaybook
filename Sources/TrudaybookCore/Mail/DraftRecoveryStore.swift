import Foundation

/// Последняя несинхронизированная версия черновика. На диске только AES-GCM,
/// отдельный атомарно заменяемый файл на письмо, чтобы сбой не затронул соседние.
public final class DraftRecoveryStore {
    public struct Record: Identifiable, Codable, Hashable, Sendable {
        public let id: UUID
        public var mail: OutgoingMail
        public var replyID: String?
        public var updated: Date

        public init(id: UUID, mail: OutgoingMail, replyID: String? = nil, updated: Date = Date()) {
            self.id = id
            self.mail = mail
            self.replyID = replyID
            self.updated = updated
        }
    }

    private let directory: URL?
    private let sealer: DataSealer?
    private var records: [UUID: Record] = [:]

    /// Для деморежима — отдельное хранилище в памяти.
    public init() {
        directory = nil
        sealer = nil
    }

    public init(directory: URL, sealer: DataSealer) throws {
        self.directory = directory
        self.sealer = sealer
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        for file in try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            guard file.pathExtension == "draft", let data = try? Data(contentsOf: file),
                  DataSealer.isSealed(data), let opened = sealer.open(data),
                  let record = try? JSONDecoder().decode(Record.self, from: opened),
                  file.deletingPathExtension().lastPathComponent == record.id.uuidString else { continue }
            records[record.id] = record
        }
    }

    public var all: [Record] { records.values.sorted { $0.updated > $1.updated } }

    public func save(_ record: Record) throws {
        if let directory, let sealer {
            let file = directory.appendingPathComponent(record.id.uuidString).appendingPathExtension("draft")
            let encrypted = try sealer.seal(JSONEncoder().encode(record))
            try encrypted.write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        records[record.id] = record
    }

    public func remove(_ id: UUID) throws {
        if let directory {
            let file = directory.appendingPathComponent(id.uuidString).appendingPathExtension("draft")
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        }
        records[id] = nil
    }
}
