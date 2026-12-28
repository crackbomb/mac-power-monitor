// Opt-in native smoke test. It briefly displays a window and menu bar item,
// reads this Mac's sensor, and writes only to a fresh temporary history store.
import AppKit
import SwiftUI
@testable import MacPowerMonitor
@testable import PowerMonitorCore

@main @MainActor
enum LifecycleChecks {
    static func main() {
        setbuf(stdout, nil)
        let app = NSApplication.shared
        let name = "monitor.lifecycle." + UUID().uuidString
        let pendingExit = CommandLine.arguments.contains("--pending-exit")
        let root = pendingExit ? URL(fileURLWithPath: CommandLine.arguments.last!, isDirectory: true)
                               : FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        let settings = AppSettings(defaults: defaults)
        settings.menuOnly = true
        let model = BatteryMonitorModel(settings: settings, store: PowerHistoryStore(directory: root))
        let delegate = AppDelegate(model: model)
        app.delegate = delegate
        Task { @MainActor in
            do {
                if pendingExit {
                    try await wait(1300)
                    try check(model.ready && model.pendingCount == 0, "prepared to test pending exit")
                    let sample = BatterySnapshot(capturedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                                 properties: ["CurrentCapacity": 81, "ExternalConnected": false,
                                                              "Amperage": -750, "Voltage": 12000])
                    await model.ingest(sample)
                    try check(model.pendingCount == 1, "quit request with an in-flight sample")
                    defaults.removePersistentDomain(forName: name)
                    app.terminate(nil)
                    return
                }
                try await exercise(delegate, model)
                print("Lifecycle OK")
                defaults.removePersistentDomain(forName: name)
                _ = await model.finish()
                try? FileManager.default.removeItem(at: root)
                app.terminate(nil)
            } catch {
                print("Lifecycle check failed:", error.localizedDescription)
                defaults.removePersistentDomain(forName: name)
                if !pendingExit { try? FileManager.default.removeItem(at: root) }
                exit(1)
            }
        }
        withExtendedLifetime(delegate) { app.run() }
    }

    static func check(_ condition: Bool, _ name: String) throws {
        guard condition else { throw StorageFailure(name) }
        print("PASS",name)
    }
    static func wait(_ ms: Int = 360) async throws {
        try await Task.sleep(for: .milliseconds(ms))
    }

    static func exercise(_ agent: AppDelegate, _ model: BatteryMonitorModel) async throws {
        try await wait(2000)
        try check(agent.window == nil && agent.statusItem?.button != nil, "menu-only launch")
        guard let button = agent.statusItem?.button else { throw StorageFailure("status item missing") }
        if model.noInternalBattery {
            try check(model.ready && model.snapshot == nil && model.summary.count == 0,
                      "no samples invented on a Mac without a battery")
            try check(button.title.contains("无内置电池"), "menu explains missing battery")
            button.performClick(nil)
            try await wait()
            try check(agent.popover.isShown, "status panel opens without a battery")
            agent.showWindow(.history)
            try await wait()
            try check(model.screen == .history && agent.window?.isVisible == true,
                      "history works without a battery")
            agent.showWindow(.settings)
            try await wait()
            try check(model.screen == .settings && model.recordingError == nil,
                      "settings reachable without a battery")
            return
        }
        try check(model.ready && model.sensorError == nil && model.snapshot != nil, "native reading")
        print("source", model.reading?.source ?? "—", "has watts", model.reading?.watts != nil)
        try check(model.summary.count >= 1 && model.recordingError == nil, "initial sample in SQLite")
        let before = model.snapshot?.capturedAt
        button.performClick(nil)
        try await wait(1300)
        try check(agent.popover.isShown, "popover opens from native status button")
        try check(model.snapshot?.capturedAt != before, "live readings refresh")
        try check(agent.popover.contentSize.width >= 320 && agent.popover.contentSize.height > 300, "popover dimensions")
        if CommandLine.arguments.count > 1, let v = agent.popover.contentViewController?.view {
            let b = v.bounds
            let bitmap = v.bitmapImageRepForCachingDisplay(in: b)!
            v.cacheDisplay(in: b, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        }
        agent.showWindow(.live)
        try await wait()
        try check(agent.window?.isVisible == true && !agent.popover.isShown, "opens main window")
        agent.showWindow(.history)
        try await wait()
        try check(model.screen == .history, "history reachable")
        agent.showWindow(.settings)
        try await wait()
        try check(model.screen == .settings, "settings reachable")
        model.settings.menuIncludesCharge = true
        model.statusChanged?()
        try check(button.title.contains("%"), "charge option updates status")
        agent.window?.performClose(nil)
        try await wait()
        try check(agent.window?.isVisible == false && agent.statusItem?.button != nil, "closing window retains menu")
        let old = model.snapshot?.capturedAt
        try await wait(5500)
        try check(model.snapshot?.capturedAt != old && model.summary.count >= 2, "background collection")
        model.setSleeping(true)
        try await wait()
        try check(model.snapshot == nil, "sleep clears live reading")
        model.setSleeping(false)
        try await wait(650)
        try check(model.snapshot != nil, "wake refresh")
        agent.showWindow(.live)
        try await wait()
        try check(agent.window?.isVisible == true, "same window reopens")
        try check(await model.finish(), "pending samples flushed")
    }
}
