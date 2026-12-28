import AppKit
import Foundation
import Observation
import PowerMonitorCore
import UniformTypeIdentifiers

enum Screen: Hashable { case live, history, settings }

@MainActor @Observable
final class BatteryMonitorModel {
    let settings: AppSettings
    let store: PowerHistoryStore
    var screen = Screen.live
    private(set) var snapshot: BatterySnapshot?
    private(set) var sensorError: String?
    private(set) var noInternalBattery = false
    private(set) var recordingError: String?
    private(set) var summary = HistorySummary()
    private(set) var ready = false
    private(set) var pendingCount = 0
    private(set) var live: [PowerHistoryEntry] = []
    private(set) var systemProfile = SystemProfile.placeholder()
    private(set) var lastChargeDate: Date?
    private(set) var lastSuccess: Date?
    private(set) var exporting = false
    var notice: String?
    var exportError: String?
    var reading: PowerReading? { snapshot.map(PowerReading.init) }

    @ObservationIgnored var statusChanged: (() -> Void)?
    @ObservationIgnored private var tracker: LastChargeTracker
    @ObservationIgnored private var clock = RecordingClock()
    @ObservationIgnored private var waiting: [PowerHistoryEntry] = []
    @ObservationIgnored private var ticker: Task<Void,Never>?
    @ObservationIgnored private var readingTask: Task<Void,Never>?
    @ObservationIgnored private var saveTask: Task<Void,Never>?
    @ObservationIgnored private var nextAttempt = Date.distantPast
    @ObservationIgnored private var lastProfileRefresh = Date.distantPast
    @ObservationIgnored private var lastLog = Date.distantPast
    @ObservationIgnored private var started = false
    @ObservationIgnored private var preparedOnce = false
    @ObservationIgnored private var visible = true
    @ObservationIgnored private var sleeping = false
    @ObservationIgnored private var shuttingDown = false
    private let provider = BatterySnapshotProvider()

    init(settings: AppSettings, store: PowerHistoryStore = PowerHistoryStore()) {
        self.settings = settings
        self.store = store
        let previous = settings.defaults.object(forKey: "lastChargeDate") as? Date
        tracker = LastChargeTracker(lastChargeDate: previous)
        lastChargeDate = previous
    }

    func start() {
        guard !started else { return }
        started = true
        Task {
            await prepareHistory()
            preparedOnce = true
            statusChanged?()
            if !shuttingDown { reschedule() }
        }
    }

    func prepareHistory() async {
        do {
            summary = try await store.open()
            let now = Date()
            let recent = try await store.entries(from: now.addingTimeInterval(-300), until: now)
            if live.isEmpty { live = recent }
            if let last = summary.last, last <= now { clock = RecordingClock(last: last) }
            ready = true
            if waiting.isEmpty { recordingError = nil }
        } catch {
            recordingError = error.localizedDescription
            nextAttempt = .now.addingTimeInterval(30)
        }
    }

    func setVisible(_ value: Bool) {
        guard visible != value else { return }
        visible = value
        reschedule()
    }

    func setSleeping(_ value: Bool) {
        guard sleeping != value else { return }
        sleeping = value
        if value {
            snapshot = nil
            statusChanged?()
        }
        reschedule()
    }

    private var refreshPace: Int { noInternalBattery ? 30 : (visible ? 1 : 5) }

    private func reschedule() {
        ticker?.cancel()
        guard preparedOnce, !sleeping, !shuttingDown else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard let pace = self?.refreshPace else { return }
                self?.refresh()
                do { try await Task.sleep(for: .seconds(pace), tolerance: .milliseconds(80)) }
                catch { return }
            }
        }
    }

    func refresh() {
        guard preparedOnce, !sleeping, !shuttingDown else { return }
        if let snapshot, !PowerReading.isFresh(snapshot.capturedAt) {
            self.snapshot = nil
            sensorError = "读数已过期，正在重新采集。"
            statusChanged?()
        }
        guard readingTask == nil else { return }
        if visible && Date.now.timeIntervalSince(lastProfileRefresh) >= 60 {
            updateProfile()
        }
        let provider = self.provider
        readingTask = Task {
            defer { readingTask = nil }
            do {
                let sample = try await Task.detached(priority: .utility) {
                    try provider.readSnapshot()
                }.value
                guard !sleeping, !shuttingDown else { return }
                guard PowerReading.isFresh(sample.capturedAt) else {
                    throw StorageFailure("读数已过期，正在重新采集。")
                }
                await ingest(sample)
            } catch {
                guard !sleeping, !shuttingDown else { return }
                await handleReadFailure(error)
            }
        }
    }

    func handleReadFailure(_ error: Error) async {
        snapshot = nil
        if let providerError = error as? BatterySnapshotProviderError,
           case .batteryServiceUnavailable = providerError {
            noInternalBattery = true
        } else {
            noInternalBattery = false
        }
        sensorError = error.localizedDescription
        statusChanged?()
        logIfNeeded("读取失败：\(error.localizedDescription)")
        if recordingError != nil && Date() >= nextAttempt { await retrySaving() }
    }

    func ingest(_ sample: BatterySnapshot) async {
        if noInternalBattery {
            noInternalBattery = false
            reschedule()
        }
        snapshot = sample
        lastSuccess = sample.capturedAt
        sensorError = nil
        tracker.ingest(sample)
        if tracker.lastChargeDate != lastChargeDate {
            lastChargeDate = tracker.lastChargeDate
            settings.defaults.set(lastChargeDate, forKey: "lastChargeDate")
        }
        let second = Date(timeIntervalSince1970: floor(sample.capturedAt.timeIntervalSince1970))
        let item = PowerHistoryEntry(snapshot: sample, recordedAt: second)
        if let end = live.last, end.recordedAt > second { live.removeAll(keepingCapacity: true) }
        if live.last?.recordedAt == second { live.removeLast() }
        live.append(item)
        live.removeAll { second.timeIntervalSince($0.recordedAt) > 300 }
        statusChanged?()
        logIfNeeded("读取成功，外接电源=\(sample.isExternalPowerConnected)")
        if clock.shouldRecord(second, every: settings.interval) {
            if waiting.count < 720 {
                waiting.append(item)
                pendingCount = waiting.count
            } else {
                recordingError = "待写入队列已满，已暂停新记录。请检查存储后重试。"
            }
        }
        guard !waiting.isEmpty, Date() >= nextAttempt, saveTask == nil else { return }
        // A slow export or a busy disk must never stall live sensing.
        scheduleSave()
    }

    private func scheduleSave() {
        guard saveTask == nil else { return }
        saveTask = Task {
            defer { saveTask = nil; statusChanged?() }
            do {
                if !ready {
                    summary = try await store.open()
                    ready = true
                }
                while !waiting.isEmpty {
                    let batch = waiting
                    summary = try await store.append(batch)
                    waiting.removeFirst(batch.count)
                    pendingCount = waiting.count
                }
                recordingError = nil
                nextAttempt = .distantPast
            } catch {
                recordingError = error.localizedDescription
                nextAttempt = .now.addingTimeInterval(30)
            }
        }
    }

    func retrySaving() async {
        await saveTask?.value
        guard !waiting.isEmpty || !ready || recordingError != nil else { return }
        scheduleSave()
        await saveTask?.value
    }

    func finish() async -> Bool {
        shuttingDown = true
        ticker?.cancel()
        await readingTask?.value
        await retrySaving()
        return waiting.isEmpty && !exporting
    }

    func continueMonitoring() {
        shuttingDown = false
        reschedule()
    }

    private func updateProfile() {
        lastProfileRefresh = .now
        let current = systemProfile
        Task {
            let refreshed = await Task.detached(priority: .utility) {
                var result = current.refreshingDiskUsage()
                if current.chipText == "—", let hardware = SystemReader.hardwareInfo() {
                    result = result.applying(hardware)
                }
                return result
            }.value
            if !shuttingDown { systemProfile = refreshed }
        }
    }

    private func logIfNeeded(_ message: String) {
        guard settings.diagnosticLoggingEnabled, Date.now.timeIntervalSince(lastLog) >= 60 else { return }
        lastLog = .now
        let folder = store.directory
        Task.detached(priority: .background) { DiagnosticLogger(directory: folder).log(message) }
    }

    func showFolder() {
        NSWorkspace.shared.open(store.directory)
    }

    // NSSavePanel adds the type's preferred extension. Supplying it twice
    // gives dynamic UTTypes names such as ".sqlite3.sqlite3" on macOS.
    static func exportBasename(day: Date?) -> String {
        "MacPowerMonitor-\(Display.date(day ?? .now))\(day == nil ? "-all" : "")"
    }

    func export(backup: Bool = false, day: Date? = nil) {
        guard !exporting else { return }
        let panel = NSSavePanel()
        let ext = backup ? "sqlite3" : "csv"
        panel.title = backup ? "备份数据库" : "导出 CSV"
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .data]
        panel.nameFieldStringValue = Self.exportBasename(day: day)
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let interval = day.flatMap { Calendar.current.dateInterval(of: .day, for: $0) }
        exporting = true
        exportError = nil
        notice = nil
        Task {
            defer { exporting = false }
            do {
                await retrySaving()
                if backup { try await store.backup(to: url) }
                else { try await store.exportCSV(to: url, interval: interval) }
                notice = "已保存 \(url.lastPathComponent)" + (pendingCount == 0 ? "" : "，未含待写入记录")
            } catch {
                exportError = error.localizedDescription
            }
        }
    }
}
