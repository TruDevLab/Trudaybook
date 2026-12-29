import Foundation
import TrudaybookCore

/// Письмо в кэше: сырые заголовки и флаги. Тело — отдельно и по запросу.
public struct CachedMessage: Sendable, Equatable {
    public var mailbox: String
    public var uid: UInt32
    public var internalDate: Date
    public var flags: [String]
    public var header: Data
    public var size: Int

    public init(mailbox: String, uid: UInt32, internalDate: Date, flags: [String], header: Data, size: Int) {
        self.mailbox = mailbox
        self.uid = uid
        self.internalDate = internalDate
        self.flags = flags
        self.header = header
        self.size = size
    }
}

/// Кэш почты в SQLite: `~/Library/Application Support/Trudaybook/mail.sqlite`.
///
/// Таймлайн открывается из кэша мгновенно, а сервер спрашивается только
/// о новом. Письма хранятся сырыми: разбирает их MIME-разборщик, и если он
/// станет умнее, перекачивать ничего не придётся.
///
/// Заголовки и тела на диске зашифрованы (`DataSealer`, ключ в Связке
/// ключей): скопированный файл без ключа почту не отдаст. Удалённое
/// затирается (`secure_delete`), а не остаётся в свободных страницах.
public final class MailCache: @unchecked Sendable {
    private let db: SQLiteDatabase
    private let lock = NSLock()
    private let sealer: DataSealer?

    public static func open(sealer: DataSealer? = nil) throws -> MailCache {
        try MailCache(path: SQLiteDatabase.applicationSupportURL("mail.sqlite").path, sealer: sealer)
    }

    public static func inMemory(sealer: DataSealer? = nil) throws -> MailCache {
        try MailCache(path: ":memory:", sealer: sealer)
    }

    private init(path: String, sealer: DataSealer?) throws {
        self.sealer = sealer
        db = try SQLiteDatabase(path: path)
        try db.execute("PRAGMA secure_delete = ON")
        try db.execute("""
            CREATE TABLE IF NOT EXISTS messages (
                account TEXT NOT NULL,
                mailbox TEXT NOT NULL,
                uid INTEGER NOT NULL,
                internal_date REAL NOT NULL,
                flags TEXT NOT NULL,
                header BLOB NOT NULL,
                size INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (account, mailbox, uid)
            );
            CREATE INDEX IF NOT EXISTS messages_by_date ON messages (account, mailbox, internal_date);
            CREATE TABLE IF NOT EXISTS bodies (
                account TEXT NOT NULL,
                mailbox TEXT NOT NULL,
                uid INTEGER NOT NULL,
                raw BLOB NOT NULL,
                fetched_at REAL NOT NULL,
                PRIMARY KEY (account, mailbox, uid)
            );
            CREATE TABLE IF NOT EXISTS mailbox_state (
                account TEXT NOT NULL,
                mailbox TEXT NOT NULL,
                uidvalidity INTEGER NOT NULL,
                PRIMARY KEY (account, mailbox)
            );
            CREATE TABLE IF NOT EXISTS remote_ids (
                account TEXT NOT NULL,
                uid INTEGER NOT NULL,
                remote_id TEXT NOT NULL,
                PRIMARY KEY (account, uid)
            );
            CREATE UNIQUE INDEX IF NOT EXISTS remote_ids_by_id ON remote_ids (account, remote_id);
            CREATE TABLE IF NOT EXISTS uid_sequence (
                account TEXT PRIMARY KEY,
                last INTEGER NOT NULL
            );
            """)
        try migrate()
        try sealExisting()
    }

    // MARK: - Шифрование

    private func seal(_ data: Data) throws -> Data {
        try sealer?.seal(data) ?? data
    }

    /// Расшифровать; `nil` — запись зашифрована другим ключом (ключ пропал
    /// из Связки): такое письмо скачается заново.
    private func unseal(_ data: Data?) -> Data? {
        guard let data else { return nil }
        guard let sealer else { return DataSealer.isSealed(data) ? nil : data }
        return sealer.open(data)
    }

    /// Записи открытым текстом (до шифрования) — зашифровать и вычистить
    /// файл (`VACUUM`), чтобы прежний текст не остался в свободных страницах.
    /// Раз — при первом запуске с ключом.
    private func sealExisting() throws {
        guard let sealer else { return }
        let marker = [SQLiteDatabase.Value.blob(DataSealer.marker)]
        // Зашифровано другим ключом (прежний пропал из Связки) — кэш не
        // прочесть. Сбросить целиком: иначе номера писем остались бы, а
        // сами письма — нет, и синхронизация сочла бы их скачанными.
        var sample: Data?
        db.query("SELECT header FROM messages WHERE substr(header, 1, 4) = ?1 LIMIT 1", marker) { row in sample = row.blob(0) }
        if let sample, sealer.open(sample) == nil {
            try db.transaction {
                for table in ["messages", "bodies", "mailbox_state"] { try db.run("DELETE FROM \(table)") }
            }
            try db.execute("VACUUM")
        }
        var plain = 0
        db.query("SELECT (SELECT COUNT(*) FROM messages WHERE substr(header, 1, 4) <> ?1) + (SELECT COUNT(*) FROM bodies WHERE substr(raw, 1, 4) <> ?1)",
                 marker) { row in plain = Int(row.integer(0) ?? 0) }
        guard plain > 0 else { return }
        try db.transaction {
            var headers: [(String, String, Int64, Data)] = []
            db.query("SELECT account, mailbox, uid, header FROM messages WHERE substr(header, 1, 4) <> ?1", marker) { row in
                if let account = row.text(0), let mailbox = row.text(1), let uid = row.integer(2), let header = row.blob(3) {
                    headers.append((account, mailbox, uid, header))
                }
            }
            for (account, mailbox, uid, header) in headers {
                try db.run("UPDATE messages SET header = ? WHERE account = ? AND mailbox = ? AND uid = ?",
                           [.blob(try sealer.seal(header)), .text(account), .text(mailbox), .integer(uid)])
            }
            var bodies: [(String, String, Int64, Data)] = []
            db.query("SELECT account, mailbox, uid, raw FROM bodies WHERE substr(raw, 1, 4) <> ?1", marker) { row in
                if let account = row.text(0), let mailbox = row.text(1), let uid = row.integer(2), let raw = row.blob(3) {
                    bodies.append((account, mailbox, uid, raw))
                }
            }
            for (account, mailbox, uid, raw) in bodies {
                try db.run("UPDATE bodies SET raw = ? WHERE account = ? AND mailbox = ? AND uid = ?",
                           [.blob(try sealer.seal(raw)), .text(account), .text(mailbox), .integer(uid)])
            }
        }
        try db.execute("VACUUM")
        try? db.execute("PRAGMA wal_checkpoint(TRUNCATE)")
    }

    private func migrate() throws {
        var version: Int64 = 0
        db.query("PRAGMA user_version") { row in version = row.integer(0) ?? 0 }
        if version < 1 {
            // Раньше номер письма Exchange выдавался как «наибольший + 1», и
            // номер ушедшего письма (архив, ответ на приглашение) доставался
            // новому — под старым письмом открывалось чужое тело. Номера
            // теперь только растут. Счёт начинаем с запасом: номера, уже
            // забытые выше нынешнего наибольшего, тоже не должны вернуться
            // (по ним в приложении хранятся «в архиве», приоритеты). Тела —
            // кэш, их проще скачать заново, чем искать подменённые.
            try db.transaction {
                try db.run("""
                    INSERT OR REPLACE INTO uid_sequence (account, last)
                    SELECT account, MAX(uid) + 10000 FROM remote_ids GROUP BY account
                    """)
                try db.run("DELETE FROM bodies")
                try db.run("PRAGMA user_version = 1")
            }
        }
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    // MARK: - Заголовки

    public func upsert(_ messages: [CachedMessage], account: String) throws {
        try locked {
            try db.transaction {
                for message in messages {
                    try db.run("""
                        INSERT INTO messages (account, mailbox, uid, internal_date, flags, header, size)
                        VALUES (?, ?, ?, ?, ?, ?, ?)
                        ON CONFLICT(account, mailbox, uid) DO UPDATE SET
                            internal_date = excluded.internal_date, flags = excluded.flags,
                            header = excluded.header, size = excluded.size
                        """, [.text(account), .text(message.mailbox), .integer(Int64(message.uid)),
                              .date(message.internalDate), .text(message.flags.joined(separator: " ")),
                              .blob(try seal(message.header)), .integer(Int64(message.size))])
                }
            }
        }
    }

    public func updateFlags(_ flags: [UInt32: [String]], mailbox: String, account: String) throws {
        try locked {
            try db.transaction {
                for (uid, list) in flags {
                    try db.run("UPDATE messages SET flags = ? WHERE account = ? AND mailbox = ? AND uid = ?",
                               [.text(list.joined(separator: " ")), .text(account), .text(mailbox), .integer(Int64(uid))])
                }
            }
        }
    }

    func markFolderRead(_ mailbox: String, account: String) throws {
        try locked {
            try db.run("""
                UPDATE messages SET flags = trim(flags || ' ' || ?)
                WHERE account = ? AND mailbox = ?
                  AND instr(' ' || lower(flags) || ' ', ?) = 0
                  AND instr(' ' || flags || ' ', ?) = 0
                """, [.text("\\Seen"), .text(account), .text(mailbox), .text(" \\seen "), .text(" \(Self.movedFlag) ")])
        }
    }

    public func delete(_ uids: [UInt32], mailbox: String, account: String) throws {
        try locked {
            try db.transaction {
                for uid in uids {
                    let key: [SQLiteDatabase.Value] = [.text(account), .text(mailbox), .integer(Int64(uid))]
                    try db.run("DELETE FROM messages WHERE account = ? AND mailbox = ? AND uid = ?", key)
                    try db.run("DELETE FROM bodies WHERE account = ? AND mailbox = ? AND uid = ?", key)
                }
            }
        }
    }

    public func messages(mailbox: String, account: String, from: Date, to: Date) -> [CachedMessage] {
        locked {
            read("""
                SELECT mailbox, uid, internal_date, flags, header, size FROM messages
                WHERE account = ? AND mailbox = ? AND internal_date >= ? AND internal_date < ?
                ORDER BY internal_date
                """, [.text(account), .text(mailbox), .date(from), .date(to)])
        }
    }

    /// Папка как на сервере: без писем, которые мы из неё уже убрали.
    public func latest(mailbox: String, account: String, limit: Int) -> [CachedMessage] {
        locked {
            read("""
                SELECT mailbox, uid, internal_date, flags, header, size FROM messages
                WHERE account = ? AND mailbox = ? AND instr(flags, ?) = 0
                ORDER BY internal_date DESC LIMIT ?
                """, [.text(account), .text(mailbox), .text(Self.movedFlag), .integer(Int64(limit))])
        }
    }

    /// Снимок для ⌘O живёт только до закрытия палитры. Лимит одного ящика
    /// распределяем между папками, чтобы большой архив не вытеснил остальные.
    /// Разбор MIME идёт вне блокировки базы и вне актора синхронизации.
    func localMessages(account: String, headers: [String: ParsedMessage], repliedMessageIDs: Set<String> = [],
                       limit: Int = 10_000) async -> [TimelineItem] {
        guard !Task.isCancelled, limit > 0 else { return [] }
        var folders: [(name: String, count: Int)] = []
        var previews = Set<String>()
        locked {
            db.query("""
                SELECT mailbox, count(*) FROM messages
                WHERE account = ? AND instr(flags, ?) = 0
                GROUP BY mailbox ORDER BY count(*), mailbox
                """, [.text(account), .text(Self.movedFlag)]) { row in
                if let name = row.text(0), let count = row.integer(1) { folders.append((name, Int(count))) }
            }
            // Полное тело может включать мегабайты вложений. Для поиска берём
            // только недавние небольшие письма, не создавая открытого индекса на диске.
            db.query("""
                SELECT mailbox, uid FROM bodies WHERE account = ? AND length(raw) <= 65536
                ORDER BY fetched_at DESC LIMIT 100
                """, [.text(account)]) { row in
                if let name = row.text(0), let uid = row.integer(1) { previews.insert("\(name)\u{1}\(uid)") }
            }
        }
        var result: [TimelineItem] = []
        for (index, folder) in folders.enumerated() {
            let quota = min(folder.count, (limit - result.count) / (folders.count - index))
            // Указатель по индексу messages_by_date не перечитывает предыдущие
            // страницы. При поступлении свежих писем граница не сдвигается.
            var before = Double.greatestFiniteMagnitude
            var rowID = Int64.max
            for offset in stride(from: 0, to: quota, by: 128) {
                guard !Task.isCancelled else { return [] }
                let page = locked {
                    read("""
                        SELECT mailbox, uid, internal_date, flags, header, size, rowid FROM messages
                        WHERE account = ? AND mailbox = ? AND instr(flags, ?) = 0
                            AND (internal_date, rowid) < (?, ?)
                        ORDER BY internal_date DESC, rowid DESC LIMIT ?
                        """, [.text(account), .text(folder.name), .text(Self.movedFlag),
                              .real(before), .integer(rowID), .integer(Int64(min(128, quota - offset)))]) { row in
                        if let date = row.real(2), let id = row.integer(6) { before = date; rowID = id }
                    }
                }
                for message in page {
                    guard !Task.isCancelled else { return [] }
                    let key = "\(folder.name)\u{1}\(message.uid)"
                    let header = headers[key] ?? ParsedMessage(headerData: message.header)
                    var item = CachedItem.make(message, header: header, accountID: account, repliedMessageIDs: repliedMessageIDs)
                    guard case .mail(var info) = item.detail, !info.movedAway else { continue }
                    if previews.contains(key), let raw = body(uid: message.uid, mailbox: folder.name, account: account),
                       raw.count <= 65_536 {
                        info.snippet = CachedItem.snippet(raw)
                        item.detail = .mail(info)
                    }
                    result.append(item)
                }
                await Task.yield()
            }
        }
        return result
    }

    // MARK: - Ушедшие письма

    /// Отметка письма, которое мы сами убрали из папки (в архив, ответом на
    /// приглашение). Строка остаётся: таймлайн дня показывает его разобранным,
    /// а тело открывается из кэша. Сверка с сервером таких не видит.
    public static let movedFlag = "$TrudaybookMoved"

    /// После переноса и IMAP, и Exchange выдают новый номер. Копируем
    /// зашифрованные данные внутри SQLite, чтобы не раскрывать заново
    /// большие вложения. Пока номера нет, оставляем читаемую копию для чата.
    func relocate(_ source: CachedMessage, to mailbox: String, uid: UInt32?,
                  keepTimeline: Bool, account: String) throws -> CachedMessage? {
        guard source.mailbox != mailbox else { throw MoveError.unsupported }
        let key: [SQLiteDatabase.Value] = [.text(account), .text(source.mailbox), .integer(Int64(source.uid))]
        try locked {
            try db.transaction {
                if let uid {
                    let values = key + [.text(mailbox), .integer(Int64(uid))]
                    try db.run("""
                        INSERT OR REPLACE INTO messages (account, mailbox, uid, internal_date, flags, header, size)
                        SELECT account, ?4, ?5, internal_date, flags, header, size FROM messages
                        WHERE account = ?1 AND mailbox = ?2 AND uid = ?3
                        """, values)
                    try db.run("""
                        INSERT OR REPLACE INTO bodies (account, mailbox, uid, raw, fetched_at)
                        SELECT account, ?4, ?5, raw, fetched_at FROM bodies
                        WHERE account = ?1 AND mailbox = ?2 AND uid = ?3
                        """, values)
                }
                if keepTimeline || uid == nil {
                    try markMovedInTransaction(source.uid, mailbox: source.mailbox, account: account)
                } else {
                    try db.run("DELETE FROM messages WHERE account = ? AND mailbox = ? AND uid = ?", key)
                    try db.run("DELETE FROM bodies WHERE account = ? AND mailbox = ? AND uid = ?", key)
                }
            }
        }
        if let messageID = ParsedMessage(headerData: source.header).messageID {
            try deleteMoved(messageID: messageID, mailbox: mailbox, account: account)
        }
        return uid.flatMap { message(uid: $0, mailbox: mailbox, account: account) }
    }

    private func markMovedInTransaction(_ uid: UInt32, mailbox: String, account: String) throws {
        try db.run("""
            UPDATE messages SET flags = TRIM(flags || ' ' || ?1)
            WHERE account = ?2 AND mailbox = ?3 AND uid = ?4 AND instr(flags, ?1) = 0
            """, [.text(Self.movedFlag), .text(account), .text(mailbox), .integer(Int64(uid))])
    }

    public func markMoved(_ uids: [UInt32], mailbox: String, account: String) throws {
        try locked {
            try db.transaction {
                for uid in uids { try markMovedInTransaction(uid, mailbox: mailbox, account: account) }
            }
        }
    }

    /// Забыть копию, которую мы сами унесли из папки: письмо с этим
    /// `Message-ID` вернулось в неё под новым номером. Заголовки в базе
    /// зашифрованы — сверка после чтения, а не в запросе.
    public func deleteMoved(messageID: String, mailbox: String, account: String) throws {
        let moved = locked {
            read("""
                SELECT mailbox, uid, internal_date, flags, header, size FROM messages
                WHERE account = ? AND mailbox = ? AND instr(flags, ?) > 0
                """, [.text(account), .text(mailbox), .text(Self.movedFlag)])
        }
        // В References соседних ответов тоже есть этот идентификатор.
        let uids = moved.filter { ParsedMessage(headerData: $0.header).messageID == messageID }.map(\.uid)
        guard !uids.isEmpty else { return }
        try delete(uids, mailbox: mailbox, account: account)
    }

    /// Ушедшие письма старше даты — забыть совсем, вместе с телами.
    public func pruneMoved(before date: Date, account: String) throws {
        try locked {
            try db.transaction {
                let values: [SQLiteDatabase.Value] = [.text(account), .text(Self.movedFlag), .date(date)]
                try db.run("""
                    DELETE FROM bodies WHERE account = ?1 AND (mailbox, uid) IN (
                        SELECT mailbox, uid FROM messages WHERE account = ?1 AND instr(flags, ?2) > 0 AND internal_date < ?3)
                    """, values)
                try db.run("DELETE FROM messages WHERE account = ?1 AND instr(flags, ?2) > 0 AND internal_date < ?3", values)
            }
        }
    }

    public func message(uid: UInt32, mailbox: String, account: String) -> CachedMessage? {
        locked {
            read("SELECT mailbox, uid, internal_date, flags, header, size FROM messages WHERE account = ? AND mailbox = ? AND uid = ?",
                 [.text(account), .text(mailbox), .integer(Int64(uid))]).first
        }
    }

    public func uids(mailbox: String, account: String, since: Date) -> [UInt32] {
        locked {
            var result: [UInt32] = []
            // Ушедшие нами — не в счёт: на сервере их в этой папке уже нет.
            db.query("SELECT uid FROM messages WHERE account = ? AND mailbox = ? AND internal_date >= ? AND instr(flags, ?) = 0",
                     [.text(account), .text(mailbox), .date(since), .text(Self.movedFlag)]) { row in
                if let uid = row.integer(0) { result.append(UInt32(truncatingIfNeeded: uid)) }
            }
            return result
        }
    }

    private func read(_ sql: String, _ values: [SQLiteDatabase.Value],
                      visit: (SQLiteDatabase.Row) -> Void = { _ in }) -> [CachedMessage] {
        var result: [CachedMessage] = []
        db.query(sql, values) { row in
            visit(row)
            guard let mailbox = row.text(0), let uid = row.integer(1), let date = row.date(2),
                  let header = unseal(row.blob(4)) else { return }
            result.append(CachedMessage(
                mailbox: mailbox,
                uid: UInt32(truncatingIfNeeded: uid),
                internalDate: date,
                flags: (row.text(3) ?? "").split(separator: " ").map(String.init),
                header: header,
                size: Int(row.integer(5) ?? 0)
            ))
        }
        return result
    }

    // MARK: - Тела

    /// Ограничиваем саму выборку из SQLite. Распаковывать большие вложения
    /// ради нескольких слов в редакторе слишком дорого.
    func excerpt(of itemID: String, account: String) async -> String? {
        guard !Task.isCancelled, MailItemID.account(of: itemID) == account,
              let (mailbox, uid) = CachedItem.parse(itemID) else { return nil }
        let raw: Data? = locked {
            var value: Data?
            db.query("SELECT raw FROM bodies WHERE account = ? AND mailbox = ? AND uid = ? AND length(raw) <= 1048576",
                     [.text(account), .text(mailbox), .integer(Int64(uid))]) { row in value = row.blob(0) }
            return unseal(value)
        }
        guard let raw, !Task.isCancelled else { return nil }
        return CachedItem.snippet(raw)
    }

    public func body(uid: UInt32, mailbox: String, account: String) -> Data? {
        locked {
            var raw: Data?
            db.query("SELECT raw FROM bodies WHERE account = ? AND mailbox = ? AND uid = ?",
                     [.text(account), .text(mailbox), .integer(Int64(uid))]) { row in raw = row.blob(0) }
            return unseal(raw)
        }
    }

    public func storeBody(_ raw: Data, uid: UInt32, mailbox: String, account: String) throws {
        try locked {
            try db.run("""
                INSERT OR REPLACE INTO bodies (account, mailbox, uid, raw, fetched_at) VALUES (?, ?, ?, ?, ?)
                """, [.text(account), .text(mailbox), .integer(Int64(uid)), .blob(try seal(raw)), .date(Date())])
        }
    }

    /// Тела, которые давно не открывали, — выбросить: их всегда можно
    /// скачать снова, а место на диске не бесконечно.
    public func pruneBodies(olderThan date: Date) throws {
        try locked { try db.run("DELETE FROM bodies WHERE fetched_at < ?", [.date(date)]) }
    }

    // MARK: - Состояние папок

    public func uidValidity(mailbox: String, account: String) -> UInt32? {
        locked {
            var value: UInt32?
            db.query("SELECT uidvalidity FROM mailbox_state WHERE account = ? AND mailbox = ?",
                     [.text(account), .text(mailbox)]) { row in value = row.integer(0).map { UInt32(truncatingIfNeeded: $0) } }
            return value
        }
    }

    /// Новая UIDVALIDITY значит, что старые UID ничего не стоят:
    /// кэш папки сбрасывается целиком.
    public func resetIfNeeded(uidValidity: UInt32, mailbox: String, account: String) throws {
        guard self.uidValidity(mailbox: mailbox, account: account) != uidValidity else { return }
        try locked {
            try db.transaction {
                let key: [SQLiteDatabase.Value] = [.text(account), .text(mailbox)]
                try db.run("DELETE FROM messages WHERE account = ? AND mailbox = ?", key)
                try db.run("DELETE FROM bodies WHERE account = ? AND mailbox = ?", key)
                try db.run("INSERT OR REPLACE INTO mailbox_state (account, mailbox, uidvalidity) VALUES (?, ?, ?)",
                           key + [.integer(Int64(uidValidity))])
            }
        }
    }

    // MARK: - Номера писем Exchange

    /// Короткий номер для длинного Id письма Exchange. Номер нужен, чтобы
    /// письма Exchange лежали в кэше так же, как письма IMAP (по UID),
    /// и не меняется, пока у письма тот же Id.
    public func localUID(for remoteID: String, account: String) throws -> UInt32 {
        try locked {
            var found: Int64?
            db.query("SELECT uid FROM remote_ids WHERE account = ? AND remote_id = ?",
                     [.text(account), .text(remoteID)]) { row in found = row.integer(0) }
            if let found { return UInt32(truncatingIfNeeded: found) }
            // Номер никогда не выдаётся второй раз: по нему живут тело в кэше,
            // выделение, «в архиве» и приоритет в приложении.
            var last: Int64 = 0
            db.query("""
                SELECT MAX(COALESCE((SELECT MAX(uid) FROM remote_ids WHERE account = ?1), 0),
                           COALESCE((SELECT last FROM uid_sequence WHERE account = ?1), 0))
                """, [.text(account)]) { row in last = row.integer(0) ?? 0 }
            let uid = last + 1
            try db.transaction {
                try db.run("INSERT INTO remote_ids (account, uid, remote_id) VALUES (?, ?, ?)",
                           [.text(account), .integer(uid), .text(remoteID)])
                try db.run("INSERT OR REPLACE INTO uid_sequence (account, last) VALUES (?, ?)",
                           [.text(account), .integer(uid)])
            }
            return UInt32(truncatingIfNeeded: uid)
        }
    }

    public func remoteID(uid: UInt32, account: String) -> String? {
        locked {
            var found: String?
            db.query("SELECT remote_id FROM remote_ids WHERE account = ? AND uid = ?",
                     [.text(account), .integer(Int64(uid))]) { row in found = row.text(0) }
            return found
        }
    }

    public func forgetRemoteIDs(_ uids: [UInt32], account: String) throws {
        try locked {
            try db.transaction {
                for uid in uids {
                    try db.run("DELETE FROM remote_ids WHERE account = ? AND uid = ?", [.text(account), .integer(Int64(uid))])
                }
            }
        }
    }

    /// Забыть ящик целиком — когда его удаляют из настроек.
    public func forget(account: String) throws {
        try locked {
            try db.transaction {
                for table in ["messages", "bodies", "mailbox_state", "remote_ids", "uid_sequence"] {
                    try db.run("DELETE FROM \(table) WHERE account = ?", [.text(account)])
                }
            }
            // Удалённое затёрто (`secure_delete`); журнал WAL — тоже сбросить.
            try? db.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        }
    }
}
