import Foundation
import Testing
@testable import MacPowerMonitor
@testable import PowerMonitorCore

struct Workspace {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var legacy: URL { dir.appendingPathComponent("power-history.json") }
    var db: URL { dir.appendingPathComponent("power-history-v2.sqlite3") }
    init() throws { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false) }
    func cleanup() { try? FileManager.default.removeItem(at: dir) }
}

func sample(_ second: Int, ac: Bool = true, input: Double? = 11.25) -> BatterySnapshot {
    BatterySnapshot(capturedAt: Date(timeIntervalSince1970: Double(second)),
                    properties: ["CurrentCapacity": 78, "IsCharging": ac, "ExternalConnected": ac,
                                 "Voltage": 12000, "Amperage": ac ? 750 : -600,
                                 "AdapterDetails": ["Watts": 65]], liveAdapterInputPowerWatts: input)
}

func entry(_ second: Int, ac: Bool = true) -> PowerHistoryEntry {
    let s = sample(second, ac: ac)
    return PowerHistoryEntry(snapshot: s, recordedAt: s.capturedAt)
}

func encoded(_ records: [PowerHistoryEntry]) throws -> Data {
    let coder = JSONEncoder()
    coder.dateEncodingStrategy = .iso8601
    return try coder.encode(records)
}

struct UpgradeTests {
    @Test func invalidHistoryIsNotAnEmptyHistory() async throws {
        let ws = try Workspace()
        defer { ws.cleanup() }
        let bad = Data("truncated [".utf8)
        try bad.write(to: ws.legacy)
        let store = PowerHistoryStore(directory: ws.dir)
        await #expect(throws: (any Error).self) { try await store.open() }
        await #expect(throws: (any Error).self) { try await store.append([entry(2)]) }
        #expect(try Data(contentsOf: ws.legacy) == bad)
        try encoded([entry(1)]).write(to: ws.legacy)
        let recovered = try await store.open()
        #expect(recovered.count == 1)
    }

    @Test func historyDoesNotOverwriteFullArrayAfterEverySample() async throws {
        let ws = try Workspace()
        defer { ws.cleanup() }
        let original = Data("[]".utf8)
        try original.write(to: ws.legacy)
        let store = PowerHistoryStore(directory: ws.dir)
        let summary = try await store.append([entry(100)])
        #expect(try Data(contentsOf: ws.legacy) == original)
        #expect(summary.count == 1)
        #expect(FileManager.default.fileExists(atPath: ws.db.path))
    }

    @Test func importIsLosslessAndIdempotentAtLegacyLimit() async throws {
        let ws = try Workspace()
        defer { ws.cleanup() }
        let old = (1...20000).map { entry($0 * 5, ac: $0.isMultiple(of: 2)) }
        let bytes = try encoded(old)
        try bytes.write(to: ws.legacy)
        let first = PowerHistoryStore(directory: ws.dir)
        let summary = try await first.open()
        #expect(summary.count == old.count)
        #expect(summary.imported == old.count)
        let imported = try await first.entries(from: .distantPast, until: .distantFuture)
        #expect(imported == old)
        _ = try await first.append([entry(100005)])
        let second = PowerHistoryStore(directory: ws.dir)
        let restarted = try await second.open()
        #expect(restarted.count == 20001)
        #expect(restarted.first == old.first?.recordedAt)
        #expect(restarted.last == entry(100005).recordedAt)
        #expect(try Data(contentsOf: ws.legacy) == bytes)
    }

    @Test func duplicateLegacyTimesSurviveAndLiveRetriesAreIdempotent() async throws {
        let ws = try Workspace()
        defer { ws.cleanup() }
        try encoded([entry(10), entry(10, ac: false)]).write(to: ws.legacy)
        let store = PowerHistoryStore(directory: ws.dir)
        _ = try await store.append([entry(20)])
        let state = try await store.append([entry(20), entry(30)])
        #expect(state.count == 4)
        let all = try await store.entries(from: .distantPast, until: .distantFuture)
        #expect(all == [entry(10), entry(10, ac: false), entry(20), entry(30)])
    }

    @Test func badDatabaseRemainsUntouched() async throws {
        let ws = try Workspace()
        defer { ws.cleanup() }
        let data = Data(repeating: 43, count: 8192)
        try data.write(to: ws.db)
        let store = PowerHistoryStore(directory: ws.dir)
        await #expect(throws: (any Error).self) { try await store.open() }
        #expect(try Data(contentsOf: ws.db) == data)
    }

    @Test func dayNavigationSkipsGapsAndUsesExclusiveEnd() async throws {
        let ws = try Workspace()
        defer { ws.cleanup() }
        let store = PowerHistoryStore(directory: ws.dir)
        _ = try await store.append([entry(10), entry(86400), entry(86401), entry(864000)])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = try await store.day(at: entry(86400).recordedAt, calendar: calendar)
        #expect(day.entries == [entry(86400), entry(86401)])
        #expect(day.previous == entry(10).recordedAt)
        #expect(day.next == entry(864000).recordedAt)
    }

    @Test func csvPreservesColumnsAndBackupReopens() async throws {
        let ws = try Workspace()
        defer { ws.cleanup() }
        let store = PowerHistoryStore(directory: ws.dir)
        let batch = [entry(10), entry(20, ac: false)]
        _ = try await store.append(batch)
        let csv = ws.dir.appendingPathComponent("result.csv")
        try await store.exportCSV(to: csv)
        let lines = try String(contentsOf: csv, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 3)
        #expect(lines.allSatisfy { $0.split(separator: ",", omittingEmptySubsequences: false).count == 8 })
        #expect(lines[1].contains("11.250"))
        await #expect(throws: (any Error).self) { try await store.exportCSV(to: ws.legacy) }
        await #expect(throws: (any Error).self) { try await store.backup(to: ws.db) }
        let backup = try Workspace()
        defer { backup.cleanup() }
        try await store.backup(to: backup.db)
        let copy = PowerHistoryStore(directory: backup.dir)
        let read = try await copy.entries(from: .distantPast, until: .distantFuture)
        #expect(read == batch)
    }
}

extension UpgradeTests {
    @Test func writeLockDoesNotAdvanceSummaryOrLosePendingBatch() async throws {
        let ws = try Workspace()
        defer { ws.cleanup() }
        let store = PowerHistoryStore(directory: ws.dir)
        _ = try await store.append([entry(1)])
        let lock = try HistoryDatabase(url: ws.db)
        try lock.execute("BEGIN IMMEDIATE")
        await #expect(throws: (any Error).self) { try await store.append([entry(2), entry(3)]) }
        try lock.execute("ROLLBACK")
        let before = try await store.open()
        #expect(before.count == 1)
        let after = try await store.append([entry(2), entry(3)])
        #expect(after.count == 3)
    }

    @Test func exportRejectsAliasesAndCanReplaceAnOrdinaryExport() async throws {
        let ws = try Workspace()
        defer { ws.cleanup() }
        let fm = FileManager.default
        let original = try encoded([entry(1)])
        try original.write(to: ws.legacy)
        let store = PowerHistoryStore(directory: ws.dir)
        _ = try await store.open()
        let link = ws.dir.appendingPathComponent("alias.csv")
        try fm.linkItem(at: ws.legacy, to: link)
        await #expect(throws: (any Error).self) { try await store.exportCSV(to: link) }
        #expect(try Data(contentsOf: ws.legacy) == original)
        let sym = ws.dir.appendingPathComponent("alias.sqlite3")
        try fm.createSymbolicLink(at: sym, withDestinationURL: ws.db)
        await #expect(throws: (any Error).self) { try await store.backup(to: sym) }
        let csv = ws.dir.appendingPathComponent("copy.csv")
        try await store.exportCSV(to: csv)
        _ = try await store.append([entry(2)])
        try await store.exportCSV(to: csv)
        let lines = try String(contentsOf: csv, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 3)
        let backup = ws.dir.appendingPathComponent("copy.sqlite3")
        try await store.backup(to: backup)
        _ = try await store.append([entry(3)])
        try await store.backup(to: backup)
        let reopened = try HistoryDatabase(url: backup)
        #expect(try reopened.scalar("SELECT count(*) FROM samples") == 3)
    }

    @Test func refusesSymlinkedOrUnrelatedDatabase() async throws {
        let ws = try Workspace()
        defer { ws.cleanup() }
        let other = try Workspace()
        defer { other.cleanup() }
        let fm = FileManager.default
        let foreign = try HistoryDatabase(url: other.db)
        try foreign.execute("CREATE TABLE other_data (v INTEGER); INSERT INTO other_data VALUES(14)")
        try fm.createSymbolicLink(at: ws.db, withDestinationURL: other.db)
        let alias = PowerHistoryStore(directory: ws.dir)
        await #expect(throws: (any Error).self) { try await alias.open() }
        let store = PowerHistoryStore(directory: other.dir)
        await #expect(throws: (any Error).self) { try await store.open() }
        #expect(try foreign.scalar("SELECT v FROM other_data") == 14)
        #expect(try foreign.scalar("PRAGMA user_version") == 0)
    }

    @Test func validatesLegacyCountEvenIfLiveSamplesMaskMissingData() async throws {
        let ws = try Workspace()
        defer { ws.cleanup() }
        try encoded([entry(1),entry(2)]).write(to: ws.legacy)
        let store = PowerHistoryStore(directory: ws.dir)
        _ = try await store.append([entry(3)])
        let connection = try HistoryDatabase(url: ws.db)
        try connection.execute("DELETE FROM samples WHERE legacy = 1 AND at = 1")
        let reopened = PowerHistoryStore(directory: ws.dir)
        await #expect(throws: (any Error).self) { try await reopened.open() }
        #expect(try connection.scalar("SELECT count(*) FROM samples") == 2)
    }
}
