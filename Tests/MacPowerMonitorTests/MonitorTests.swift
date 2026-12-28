import Foundation
import Testing
@testable import MacPowerMonitor
@testable import PowerMonitorCore

struct MonitorTests {
    @Test func statusChoosesInputNotNegotiatedLimitOrChargingPower() {
        let ac = PowerReading(sample(11))
        #expect(ac.watts == 11.25)
        #expect(ac.title == "适配器输入")
        #expect(PowerReading(sample(12, input: nil)).watts == nil)
        let unplugged = PowerReading(sample(13, ac: false))
        #expect(unplugged.title == "电池放电")
        #expect(unplugged.watts == 7.2)
    }

    @Test func staleAndFutureReadingsAreSuppressed() {
        let t = Date(timeIntervalSince1970: 100)
        #expect(PowerReading.isFresh(t, now: t.addingTimeInterval(2)))
        #expect(!PowerReading.isFresh(t, now: t.addingTimeInterval(16)))
        #expect(!PowerReading.isFresh(t, now: t.addingTimeInterval(-15)))
    }

    @Test func samplingHandlesIntervalChangesAndClockJumps() {
        var clock = RecordingClock()
        let date = Date(timeIntervalSince1970: 230)
        let values = [(0.0, 30), (4.9, 5), (5.0, 5), (5.1, 5), (4.0, 5), (-300.0, 5)].map {
            clock.shouldRecord(date.addingTimeInterval($0.0), every: $0.1)
        }
        #expect(values == [true, false, true, false, false, true])
    }

    @MainActor @Test func intervalAndStylePersist() {
        let name = UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let first = AppSettings(defaults: defaults)
        #expect(first.interval == 5)
        first.interval = 60
        first.appearance = .dark
        let again = AppSettings(defaults: defaults)
        #expect(again.interval == 60)
        #expect(again.appearance == .dark)
    }

    @MainActor @Test func diskErrorSurvivesGoodReadingAndRecoversExactlyOnce() async throws {
        let files = try Workspace()
        defer { files.cleanup() }
        let bad = Data("incomplete".utf8)
        try bad.write(to: files.legacy)
        let store = PowerHistoryStore(directory: files.dir)
        let name = UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let model = BatteryMonitorModel(settings: AppSettings(defaults: defaults), store: store)
        await model.prepareHistory()
        await model.ingest(sample(100))
        await model.ingest(sample(101))
        #expect(model.recordingError != nil)
        #expect(model.snapshot != nil)
        #expect(model.pendingCount == 1)
        #expect(try Data(contentsOf: files.legacy) == bad)
        try encoded([entry(80)]).write(to: files.legacy)
        await model.retrySaving()
        await model.retrySaving()
        #expect(model.recordingError == nil)
        #expect(model.pendingCount == 0)
        #expect(model.summary.count == 2)
    }

    @MainActor @Test func unplugTransitionPreservesExistingPreference() async throws {
        let files = try Workspace()
        defer { files.cleanup() }
        let name = UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let old = Date(timeIntervalSince1970: 100)
        defaults.set(old, forKey: "lastChargeDate")
        let model = BatteryMonitorModel(settings: AppSettings(defaults: defaults),
                                        store: PowerHistoryStore(directory: files.dir))
        #expect(model.lastChargeDate == old)
        await model.ingest(sample(1000))
        await model.ingest(sample(1001, ac: false))
        #expect(model.lastChargeDate == sample(1001).capturedAt)
        #expect(defaults.object(forKey: "lastChargeDate") as? Date == sample(1001).capturedAt)
    }
}

extension MonitorTests {
    @Test @MainActor func configuringMenuOnlyDoesNotStartCollectionBeforeHistoryPreparation() async throws {
        let files = try Workspace()
        defer { files.cleanup() }
        let name = UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let model = BatteryMonitorModel(settings: AppSettings(defaults: defaults),
                                        store: PowerHistoryStore(directory: files.dir))
        model.setVisible(false)
        try await Task.sleep(for: .milliseconds(180))
        #expect(!model.ready && model.snapshot == nil && model.sensorError == nil)
        #expect(!FileManager.default.fileExists(atPath: files.db.path))
        _ = await model.finish()
    }
}

extension MonitorTests {
    @Test func newDiagnosticsLeaveAgedV1LogIntact() throws {
        let files = try Workspace()
        defer { files.cleanup() }
        let folder = files.dir.appendingPathComponent("Logs")
        let previous = folder.appendingPathComponent("diagnostic.log")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bytes = Data("old diagnostic record".utf8)
        try bytes.write(to: previous)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)],
                                             ofItemAtPath: previous.path)
        DiagnosticLogger(directory: files.dir).log("sample")
        #expect(try Data(contentsOf: previous) == bytes)
        let latest = folder.appendingPathComponent("diagnostic-v2.log")
        #expect(try String(contentsOf: latest, encoding: .utf8).contains("sample"))
    }
}

extension MonitorTests {
    @Test func pluggedInWithoutChargingIsDistinctFromAnUnknownReading() {
        let holding = BatterySnapshot(capturedAt: .now, properties: [
            "CurrentCapacity": 80, "ExternalConnected": true,
            "IsCharging": false, "Amperage": 0, "Voltage": 12000
        ], liveAdapterInputPowerWatts: 8.125)
        let missing = BatterySnapshot(capturedAt: .now, properties: [
            "CurrentCapacity": 80, "ExternalConnected": true, "IsCharging": true
        ])
        #expect(PowerReading(holding).chargingText == "未充电")
        #expect(PowerReading(missing).chargingText == "—")
        #expect(PowerReading(sample(1)).chargingText == "9.0 W")
        #expect(PowerReading(holding).watts == 8.125)
    }
}

extension MonitorTests {
    @Test @MainActor func savePanelSuppliesItsOwnExtension() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let single = BatteryMonitorModel.exportBasename(day: date)
        let all = BatteryMonitorModel.exportBasename(day: nil)
        #expect(single == "MacPowerMonitor-" + Display.date(date))
        #expect(all.hasSuffix("-all"))
        #expect(!single.contains(".") && !all.contains("."))
    }
}

extension MonitorTests {
    @Test @MainActor func noInternalBatteryPreservesHistoryAndRecoversWhenAvailable() async throws {
        let files = try Workspace()
        defer { files.cleanup() }
        let id = UUID().uuidString
        let defaults = UserDefaults(suiteName: id)!
        defer { defaults.removePersistentDomain(forName: id) }
        let db = PowerHistoryStore(directory: files.dir)
        _ = try await db.append([entry(20)])
        let model = BatteryMonitorModel(settings: AppSettings(defaults: defaults), store: db)
        await model.prepareHistory()
        await model.handleReadFailure(BatterySnapshotProviderError.batteryServiceUnavailable)
        #expect(model.noInternalBattery)
        #expect(model.reading == nil)
        #expect(model.ready && model.summary.count == 1)
        #expect(model.recordingError == nil)
        #expect(model.pendingCount == 0)
        await model.ingest(sample(30))
        await model.retrySaving()
        #expect(!model.noInternalBattery)
        #expect(model.sensorError == nil)
        #expect(model.summary.count == 2)
    }
}

extension MonitorTests {
    @Test func menuUsesChargeInsteadOfInventingPowerWhenWattsAreUnavailable() {
        let missing = PowerReading(sample(1, input: nil))
        #expect(missing.menuText(includeCharge: false) == "78%")
        #expect(missing.menuText(includeCharge: true) == "78%")
        let zero = PowerReading(sample(2, input: 0))
        #expect(zero.menuText(includeCharge: false) == "0.0 W")
        #expect(zero.menuText(includeCharge: true) == "0.0 W · 78%")
    }
}
