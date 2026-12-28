import Foundation
import PowerMonitorCore

struct PowerReading {
    let snapshot: BatterySnapshot

    init(_ snapshot: BatterySnapshot) { self.snapshot = snapshot }
    var external: Bool { snapshot.isExternalPowerConnected }
    var watts: Double? { external ? snapshot.adapterInputPowerWatts : snapshot.dischargePowerWatts }
    var title: String { external ? "适配器输入" : "电池放电" }
    var symbol: String { external ? "powerplug.fill" : "battery.75" }
    var status: String {
        if !external { return "电池供电" }
        if snapshot.isCharging { return "正在充电" }
        return snapshot.isFullyCharged ? "已充满" : "已接电，未充电"
    }
    func menuText(includeCharge: Bool) -> String {
        let charge = "\(snapshot.chargePercent)%"
        guard let watts else { return charge }
        return Display.quantity(watts) + (includeCharge ? " · " + charge : "")
    }

    var chargingText: String {
        guard external else { return "—" }
        if snapshot.isCharging { return Display.quantity(snapshot.chargingPowerWatts) }
        return snapshot.isFullyCharged ? "已充满" : "未充电"
    }
    var timeLabel: String {
        guard snapshot.isCharging || !external else { return status }
        guard let minutes = snapshot.timeRemainingMinutes, minutes > 0 else {
            return snapshot.isCharging ? "正在估算充满时间" : "正在估算剩余续航"
        }
        let hours = minutes / 60
        let rest = minutes % 60
        let duration = (hours > 0 ? "\(hours) 小时 " : "") + (rest > 0 ? "\(rest) 分" : "")
        return (snapshot.isCharging ? "距充满约 " : "预计可用 ") + duration
    }
    var source: String {
        guard watts != nil else { return "暂时没有功率读数" }
        if !external {
            return snapshot.batteryPowerWatts != nil ? "电池电压 × 电流" : "系统遥测，可能有延迟"
        }
        return snapshot.adapterInputPowerSource == .smc ? "SMC 实时输入" : "系统遥测，可能有延迟"
    }
    static func isFresh(_ date: Date, now: Date = .now) -> Bool {
        (-5...15).contains(now.timeIntervalSince(date))
    }
}

struct RecordingClock {
    private(set) var last: Date?
    init(last: Date? = nil) { self.last = last }
    mutating func shouldRecord(_ date: Date, every interval: Int) -> Bool {
        if let last {
            let delta = date.timeIntervalSince(last)
            guard delta >= Double(interval) || delta < -15 else { return false }
        }
        last = date
        return true
    }
}

enum Display {
    static func number(_ value: Double?, digits: Int = 1) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%.*f", digits, value)
    }
    static func quantity(_ value: Double?, unit: String = "W", digits: Int = 1) -> String {
        guard let value, value.isFinite else { return "—" }
        return number(value, digits: digits) + " " + unit
    }
    static func time(_ date: Date, seconds: Bool = true) -> String {
        let parts = Calendar.current.dateComponents([.hour,.minute,.second], from: date)
        let short = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        return seconds ? short + String(format: ":%02d", parts.second ?? 0) : short
    }
    static func date(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year,.month,.day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
