import Foundation

/// Serializes all history I/O off the main actor. The v1 JSON is strictly read-only.
actor PowerHistoryStore {
    nonisolated static func applicationSupportDirectory(fileManager: FileManager = .default) -> URL {
        let root = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return root.appendingPathComponent("MacPowerMonitor", isDirectory: true)
    }

    nonisolated let directory: URL
    private var connection: HistoryDatabase?
    private var summary = HistorySummary()
    private static let file = "power-history-v2.sqlite3"
    private static let legacy = "power-history.json"
    private static let columns = "at,percent,battery,input,maximum,volts,amps,source"

    init(directory: URL = PowerHistoryStore.applicationSupportDirectory()) {
        self.directory = directory.resolvingSymlinksInPath()
    }

    private func prepare() throws -> HistoryDatabase {
        if let connection { return connection }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let db = try HistoryDatabase(url: directory.appendingPathComponent(Self.file))
        if try db.scalar("PRAGMA user_version") == 0 {
            try db.transaction { db in
                guard try db.scalar("PRAGMA user_version") == 0 else { return }
                let original = try readLegacy()
                try db.execute("""
                CREATE TABLE samples (
                    id INTEGER PRIMARY KEY, at REAL NOT NULL, percent INTEGER NOT NULL,
                    battery REAL, input REAL, maximum REAL, volts REAL, amps REAL,
                    source TEXT NOT NULL, legacy INTEGER NOT NULL DEFAULT 0
                );
                CREATE INDEX samples_time ON samples(at);
                CREATE UNIQUE INDEX live_time ON samples(at) WHERE legacy=0;
                CREATE TABLE migration (row_count INTEGER NOT NULL);
                """)
                let write = try db.statement("INSERT INTO samples(\(Self.columns),legacy) VALUES(?,?,?,?,?,?,?,?,1)")
                for value in original { _ = try write.insert(value) }
                // Compare each decoded field before marking the import as complete.
                let rows = try db.statement("SELECT \(Self.columns) FROM samples ORDER BY id")
                for item in original {
                    guard try rows.next(), try rows.read() == item else {
                        throw StorageFailure("旧记录校验失败，已撤销导入，原文件未改动。")
                    }
                }
                guard try !rows.next() else { throw StorageFailure("旧记录数量不匹配。") }
                try db.execute("INSERT INTO migration VALUES(\(original.count))")
                try db.execute("PRAGMA application_id=\(0x4D504D32)")
                try db.execute("PRAGMA user_version=1")
            }
        }
        let imported = try db.scalar("SELECT row_count FROM migration")
        let count = try db.scalar("SELECT count(*) FROM samples")
        let preserved = try db.scalar("SELECT count(*) FROM samples WHERE legacy=1")
        guard imported >= 0, preserved == imported, count >= preserved else {
            throw StorageFailure("旧记录数量与迁移时不一致。已停止写入，请检查备份。")
        }
        let dates = try db.statement("SELECT (SELECT min(at) FROM samples), (SELECT max(at) FROM samples)")
        _ = try dates.next()
        summary = HistorySummary(count: count, imported: imported,
                                 first: dates.number(0).map(Date.init(timeIntervalSince1970:)),
                                 last: dates.number(1).map(Date.init(timeIntervalSince1970:)))
        connection = db
        return db
    }

    private func readLegacy() throws -> [PowerHistoryEntry] {
        let url = directory.appendingPathComponent(Self.legacy)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        } catch {
            throw StorageFailure("旧记录无法读取。请检查权限，原文件未改动。")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode([PowerHistoryEntry].self, from: data)
        } catch {
            throw StorageFailure("旧记录格式异常。导入已暂停，原文件未改动。请检查备份后重试。")
        }
    }

    func open() throws -> HistorySummary {
        _ = try prepare()
        return summary
    }

    func append(_ entries: [PowerHistoryEntry]) throws -> HistorySummary {
        let db = try prepare()
        guard !entries.isEmpty else { return summary }
        var updated = summary
        try db.transaction { db in
            let write = try db.statement("""
                INSERT INTO samples(\(Self.columns)) VALUES(?,?,?,?,?,?,?,?)
                ON CONFLICT(at) WHERE legacy=0 DO NOTHING
                """)
            for entry in entries where try write.insert(entry) {
                updated.count += 1
                updated.first = min(updated.first ?? entry.recordedAt, entry.recordedAt)
                updated.last = max(updated.last ?? entry.recordedAt, entry.recordedAt)
            }
        }
        summary = updated
        return summary
    }

    func entries(from start: Date, until end: Date) throws -> [PowerHistoryEntry] {
        let db = try prepare()
        let rows = try db.statement("SELECT \(Self.columns) FROM samples WHERE at >= ? AND at < ? ORDER BY at,id")
        try rows.bind(1, start.timeIntervalSince1970)
        try rows.bind(2, end.timeIntervalSince1970)
        var result: [PowerHistoryEntry] = []
        while try rows.next() { result.append(try rows.read()) }
        return result
    }

    func day(at date: Date, calendar: Calendar = .current) throws -> HistoryDay {
        guard let range = calendar.dateInterval(of: .day, for: date) else {
            throw StorageFailure("日期无效。")
        }
        let db = try prepare()
        let bounds = try db.statement("""
            SELECT (SELECT max(at) FROM samples WHERE at < ?),
                   (SELECT min(at) FROM samples WHERE at >= ?)
            """)
        try bounds.bind(1, range.start.timeIntervalSince1970)
        try bounds.bind(2, range.end.timeIntervalSince1970)
        _ = try bounds.next()
        return HistoryDay(entries: try entries(from: range.start, until: range.end),
                          previous: bounds.number(0).map(Date.init(timeIntervalSince1970:)),
                          next: bounds.number(1).map(Date.init(timeIntervalSince1970:)))
    }

    /// Stage next to the destination, then rename on success. Never export over live files.
    private func deliver(to url: URL, write: (URL) throws -> Void) throws {
        let path = url.resolvingSymlinksInPath().standardizedFileURL
        let name = path.lastPathComponent.lowercased()
        let manager = FileManager.default
        let parent = path.deletingLastPathComponent()
        let liveDirectory = try directory.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        let targetDirectory = try parent.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        if name == Self.legacy || (name.hasPrefix(Self.file) && liveDirectory?.isEqual(targetDirectory) != false) {
            throw StorageFailure("请选择另一个文件名，不能覆盖历史文件。")
        }
        if manager.fileExists(atPath: url.path) {
            let info = try manager.attributesOfItem(atPath: url.path)
            guard info[.type] as? FileAttributeType == .typeRegular,
                  (info[.referenceCount] as? NSNumber)?.intValue == 1 else {
                throw StorageFailure("不能覆盖链接或文件夹，请选择一个新文件。")
            }
        }
        let staging = url.deletingLastPathComponent().appendingPathComponent(".power-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: staging) }
        try write(staging)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: staging.path)
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: staging, options: .usingNewMetadataOnly)
        } else {
            try FileManager.default.moveItem(at: staging, to: url)
        }
    }

    func backup(to url: URL) throws {
        let db = try prepare()
        try deliver(to: url) { staging in
            let command = try db.statement("VACUUM INTO ?")
            try command.bind(1, HistoryDatabase.physicalPath(staging))
            _ = try command.next()
        }
    }

    func exportCSV(to url: URL, interval: DateInterval? = nil) throws {
        let db = try prepare()
        let predicate = interval == nil ? "" : " WHERE at >= ? AND at < ?"
        let rows = try db.statement("SELECT \(Self.columns) FROM samples\(predicate) ORDER BY at,id")
        if let interval {
            try rows.bind(1, interval.start.timeIntervalSince1970)
            try rows.bind(2, interval.end.timeIntervalSince1970)
        }
        try deliver(to: url) { staging in
            let header = "timestamp,charge_percent,battery_power_watts,adapter_input_watts,adapter_max_watts,voltage_volts,current_amps,power_source\n"
            try Data(header.utf8).write(to: staging, options: .withoutOverwriting)
            let file = try FileHandle(forWritingTo: staging)
            defer { try? file.close() }
            try file.seekToEnd()
            var buffer = Data()
            while try rows.next() {
                let entry = try rows.read()
                let values = [entry.batteryPowerWatts, entry.adapterInputPowerWatts,
                              entry.adapterMaxPowerWatts, entry.voltageVolts, entry.currentAmps]
                let numbers = values.map { $0.map { String(format: "%.3f", $0) } ?? "" }
                let source = entry.powerSourceLabel.replacingOccurrences(of: "\"", with: "\"\"")
                let prefix = [entry.recordedAt.formatted(.iso8601), String(entry.chargePercent)]
                let line = (prefix + numbers + ["\"\(source)\""]).joined(separator: ",")
                buffer.append(contentsOf: (line + "\n").utf8)
                if buffer.count >= 64 * 1024 {
                    try file.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                }
            }
            try file.write(contentsOf: buffer)
            try file.synchronize()
        }
    }
}
