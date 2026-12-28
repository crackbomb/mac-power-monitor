import AppKit
import Observation

enum Appearance: String, CaseIterable {
    case system = "跟随系统", light = "浅色", dark = "深色"

    var native: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor @Observable
final class AppSettings {
    nonisolated static let intervals = [5, 10, 30, 60, 300, 900, 1800, 3600, 7200]
    let defaults: UserDefaults
    var interval: Int { didSet { defaults.set(interval, forKey: "historyInterval") } }
    var appearance: Appearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: "appearance")
            NSApp?.appearance = appearance.native
        }
    }
    var diagnosticLoggingEnabled: Bool {
        didSet { defaults.set(diagnosticLoggingEnabled, forKey: "diagnosticLoggingEnabled") }
    }
    var menuIncludesCharge: Bool {
        didSet { defaults.set(menuIncludesCharge, forKey: "menuIncludesCharge") }
    }
    var menuOnly: Bool {
        didSet { defaults.set(menuOnly, forKey: "launchInMenuBar") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let seconds = defaults.integer(forKey: "historyInterval")
        interval = Self.intervals.contains(seconds) ? seconds : 5
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        diagnosticLoggingEnabled = defaults.bool(forKey: "diagnosticLoggingEnabled")
        menuIncludesCharge = defaults.bool(forKey: "menuIncludesCharge")
        menuOnly = defaults.bool(forKey: "launchInMenuBar")
    }

    static func title(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) 秒" }
        if seconds < 3600 { return "\(seconds / 60) 分钟" }
        return "\(seconds / 3600) 小时"
    }
}
