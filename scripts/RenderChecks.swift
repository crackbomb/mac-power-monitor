// Compile against the debug product via ./test.sh --render DIRECTORY.
// Only synthetic samples and a temporary preferences suite are used.
import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
@testable import MacPowerMonitor
@testable import PowerMonitorCore

@main @MainActor
enum RenderChecks {
    static func main() async throws {
        let base = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let name = "monitor.render." + UUID().uuidString
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        defer {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: root)
        }
        let settings = AppSettings(defaults: defaults)
        let history = PowerHistoryStore(directory: root)
        let model = BatteryMonitorModel(settings: settings, store: history)
        await model.prepareHistory()
        // Make published previews reproducible and independent of local usage times.
        let fixture = DateComponents(year: 2025, month: 1, day: 15, hour: 10, minute: 30)
        let end = Int(Calendar(identifier: .gregorian).date(from: fixture)!.timeIntervalSince1970)
        for i in 0...300 {
            let f = Double(i)
            let watts = 30 + 2.7*sin(f / 10) + 1.3*sin(f / 4.3) + 0.75*sin(f / 1.7)
                + (i > 75 && i < 130 ? 6.2 : 0) + (i > 192 && i < 235 ? 3.1 : 0)
            let s = BatterySnapshot(capturedAt: Date(timeIntervalSince1970: Double(end - 300 + i)),
                                    properties: ["CurrentCapacity": 68, "Voltage": 12450,
                                                 "Amperage": 1860, "IsCharging": true,
                                                 "ExternalConnected": true, "CycleCount": 72,
                                                 "AvgTimeToFull": 52, "AdapterDetails": ["Watts": 67]],
                                    liveAdapterInputPowerWatts: watts)
            await model.ingest(s)
        }
        await model.retrySaving()
        precondition(model.summary.count == 61)
        try await draw(ContentView(model: model), 932, 680, "overview", .aqua, base)
        try await draw(MenuPanel(model: model, open: { _ in }, quit: {}), 346, 355, "menu", .aqua, base, fit: true)
        model.screen = .history
        try await draw(ContentView(model: model), 932, 680, "history", .aqua, base)
        try await draw(ContentView(model: model), 740, 580, "history-small", .darkAqua, base)
        model.screen = .settings
        try await draw(ContentView(model: model), 932, 680, "settings", .darkAqua, base)
        model.screen = .live
        for i in 1...90 {
            let s = BatterySnapshot(capturedAt: Date(timeIntervalSince1970: Double(end + i)),
                                    properties: ["CurrentCapacity": 67, "Voltage": 12300, "CycleCount": 72,
                                                 "Amperage": -610 - Int(107 * sin(Double(i) / 4.0)),
                                                 "TimeRemaining": 482, "ExternalConnected": false])
            await model.ingest(s)
        }
        await model.retrySaving()
        try await draw(ContentView(model: model), 740, 580, "battery", .darkAqua, base)
        let fresh = BatteryMonitorModel(settings: settings, store: history)
        try await draw(ContentView(model: fresh), 1150, 760, "empty", .aqua, base)
        await fresh.prepareHistory()
        await fresh.handleReadFailure(BatterySnapshotProviderError.batteryServiceUnavailable)
        try await draw(ContentView(model: fresh), 740, 580, "no-battery", .aqua, base)
        try await draw(MenuPanel(model: fresh, open: { _ in }, quit: {}), 346, 185, "no-battery-menu", .aqua, base, fit: true)
        let failure = root.appendingPathComponent("blocked")
        try FileManager.default.createDirectory(at: failure, withIntermediateDirectories: false)
        try Data("[".utf8).write(to: failure.appendingPathComponent("power-history.json"))
        let broken = BatteryMonitorModel(settings: settings, store: PowerHistoryStore(directory: failure))
        await broken.prepareHistory()
        try await draw(ContentView(model: broken), 740, 580, "blocked", .darkAqua, base)
    }

    static func draw<V: View>(_ content: V, _ width: Int, _ height: Int, _ file: String,
                              _ appearance: NSAppearance.Name, _ base: URL, fit: Bool = false) async throws {
        let view = NSHostingView(rootView: content)
        let size = NSSize(width: width, height: fit ? Int(ceil(view.fittingSize.height)) : height)
        let frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.orderOut(nil) }
        window.appearance = NSAppearance(named: appearance)
        window.contentView = view
        window.setContentSize(size)
        window.alphaValue = 0
        window.orderBack(nil)
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(290))
        view.layoutSubtreeIfNeeded()
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width),
                    pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { throw StorageFailure("无法创建测试图像") }
        view.cacheDisplay(in: frame, to: bitmap)
        // Only encode the synthetic view's pixels, with a standard color space
        // and no imported capture metadata or hardware-specific color profile.
        let data = NSMutableData()
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = bitmap.cgImage?.copy(colorSpace: space),
              let output = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw StorageFailure("无法编码预览图") }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw StorageFailure("无法生成预览图") }
        let png = try previewBytes(data as Data)
        try png.write(to: base.appendingPathComponent(file + ".png"), options: .withoutOverwriting)
        print(file, size, png.count)
    }

    // ImageIO can insert eXIf even for newly rendered images. Keep only the
    // original pixels and standard sRGB information, including each chunk's CRC.
    static func previewBytes(_ data: Data) throws -> Data {
        let invalid = StorageFailure("无法验证预览图格式")
        guard data.starts(with: [137,80,78,71,13,10,26,10]) else { throw invalid }
        var result = Data(data.prefix(8))
        var offset = 8
        while offset + 12 <= data.count {
            let length = data[offset..<(offset + 4)].reduce(0) { ($0 << 8) | Int($1) }
            let type = String(decoding: data[(offset + 4)..<(offset + 8)], as: UTF8.self)
            let next = offset + 12 + length
            guard next <= data.count else { throw invalid }
            if ["IHDR", "sRGB", "PLTE", "tRNS", "IDAT", "IEND"].contains(type) {
                result.append(data[offset..<next])
            }
            if type == "IEND" { return result }
            offset = next
        }
        throw invalid
    }
}
