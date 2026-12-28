import Foundation
import SQLite3

struct StorageFailure: LocalizedError {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { reason }
}

/// This connection and its statements never leave the store actor.
final class HistoryDatabase {
    private let handle: OpaquePointer

    static func physicalPath(_ url: URL) throws -> String {
        // Foundation can abbreviate /private/var back to the /var symlink.
        // Resolve only the parent so SQLite still rejects symlinked database files.
        guard let dir = realpath(url.deletingLastPathComponent().path, nil) else {
            throw StorageFailure("无法定位历史目录。")
        }
        defer { free(dir) }
        return String(cString: dir) + "/" + url.lastPathComponent
    }

    init(url: URL) throws {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW
        let path = try Self.physicalPath(url)
        let isNew = !FileManager.default.fileExists(atPath: path)
        let rc = sqlite3_open_v2(path, &db, flags, nil)
        guard rc == SQLITE_OK, let db else {
            sqlite3_close_v2(db)
            throw StorageFailure("无法打开历史库（SQLite \(rc)），请检查空间和文件权限。")
        }
        self.handle = db
        if isNew {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        }
        sqlite3_busy_timeout(db, 1500)
        // Do not alter a foreign database, a damaged file, or a newer schema.
        let version = try scalar("PRAGMA user_version")
        let tables = try scalar("SELECT count(*) FROM sqlite_master WHERE type='table'")
        let identifier = try scalar("PRAGMA application_id")
        guard (version == 0 && tables == 0) ||
              (version == 1 && identifier == 0x4D504D32) else {
            throw StorageFailure("历史库格式无法识别，已停止写入。请检查原文件。")
        }
        try execute("PRAGMA journal_mode=WAL")
        try execute("PRAGMA synchronous=FULL")
        try execute("PRAGMA wal_autocheckpoint=256")
        // Provide a hard upper bound without ever trimming imported or newer data.
        let bytes = max(try scalar("PRAGMA page_size"), 1)
        try execute("PRAGMA max_page_count=\(512 * 1024 * 1024 / bytes)")
    }

    deinit { sqlite3_close_v2(handle) }

    func execute(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw failure() }
    }

    func scalar(_ sql: String) throws -> Int {
        let statement = try statement(sql)
        guard try statement.next() else { throw StorageFailure("历史库缺少版本信息。") }
        return statement.integer(0)
    }

    func transaction<T>(_ action: (HistoryDatabase) throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let value = try action(self)
            try execute("COMMIT")
            return value
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func statement(_ sql: String) throws -> Statement {
        try Statement(self, sql: sql)
    }

    private func failure() -> StorageFailure {
        switch sqlite3_errcode(handle) {
        case SQLITE_FULL: StorageFailure("磁盘或历史库空间不足，原记录已保留。请备份并检查空间。")
        case SQLITE_BUSY, SQLITE_LOCKED: StorageFailure("历史库正忙，将自动重试。")
        case SQLITE_NOTADB, SQLITE_CORRUPT: StorageFailure("历史库可能已损坏，已停止写入。请保留原文件并检查备份。")
        default: StorageFailure("历史库操作失败（SQLite \(sqlite3_errcode(handle))）。")
        }
    }

    final class Statement {
        private let owner: HistoryDatabase
        private let raw: OpaquePointer

        fileprivate init(_ db: HistoryDatabase, sql: String) throws {
            owner = db
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db.handle, sql, -1, &stmt, nil) == SQLITE_OK,
                  let stmt else { throw db.failure() }
            raw = stmt
        }
        deinit { sqlite3_finalize(raw) }

        func bind(_ index: Int32, _ number: Double?) throws {
            let rc = number.map { sqlite3_bind_double(raw, index, $0) } ?? sqlite3_bind_null(raw, index)
            guard rc == SQLITE_OK else { throw owner.failure() }
        }
        func bind(_ index: Int32, _ string: String) throws {
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            guard sqlite3_bind_text(raw, index, string, -1, transient) == SQLITE_OK else { throw owner.failure() }
        }
        func next() throws -> Bool {
            switch sqlite3_step(raw) {
            case SQLITE_ROW: return true
            case SQLITE_DONE: return false
            default: throw owner.failure()
            }
        }
        func number(_ column: Int32) -> Double? {
            sqlite3_column_type(raw, column) == SQLITE_NULL ? nil : sqlite3_column_double(raw, column)
        }
        func integer(_ column: Int32) -> Int { Int(sqlite3_column_int64(raw, column)) }
        func text(_ column: Int32) -> String {
            guard let bytes = sqlite3_column_text(raw, column) else { return "" }
            return String(cString: bytes)
        }
        func read() throws -> PowerHistoryEntry {
            guard let date = number(0) else { throw StorageFailure("记录时间无效。") }
            return PowerHistoryEntry(recordedAt: Date(timeIntervalSince1970: date),
                                     chargePercent: integer(1), batteryPowerWatts: number(2),
                                     adapterInputPowerWatts: number(3), adapterMaxPowerWatts: number(4),
                                     voltageVolts: number(5), currentAmps: number(6), powerSourceLabel: text(7))
        }
        func insert(_ item: PowerHistoryEntry) throws -> Bool {
            defer { sqlite3_reset(raw) }
            try bind(1, item.recordedAt.timeIntervalSince1970)
            try bind(2, Double(item.chargePercent))
            try bind(3, item.batteryPowerWatts)
            try bind(4, item.adapterInputPowerWatts)
            try bind(5, item.adapterMaxPowerWatts)
            try bind(6, item.voltageVolts)
            try bind(7, item.currentAmps)
            try bind(8, item.powerSourceLabel)
            _ = try next()
            return sqlite3_changes(owner.handle) == 1
        }
    }
}
