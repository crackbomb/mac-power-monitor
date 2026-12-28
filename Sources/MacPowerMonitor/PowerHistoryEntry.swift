import Foundation
import PowerMonitorCore

/// Field names and units match the v1 JSON. Multiple old rows may share a timestamp.
struct PowerHistoryEntry: Codable, Equatable, Sendable {
    let recordedAt: Date
    let chargePercent: Int
    let batteryPowerWatts: Double?
    let adapterInputPowerWatts: Double?
    let adapterMaxPowerWatts: Double?
    let voltageVolts: Double?
    let currentAmps: Double?
    let powerSourceLabel: String

    var external: Bool { powerSourceLabel != "Battery" }

    var sourceTitle: String {
        switch powerSourceLabel {
        case "Charging": "充电中"
        case "AC Power": "已充满"
        case "External Power": "外接电源"
        case "Battery": "电池供电"
        default: "未知"
        }
    }
}

extension PowerHistoryEntry {
    init(snapshot: BatterySnapshot, recordedAt: Date) {
        self.init(recordedAt: recordedAt, chargePercent: snapshot.chargePercent,
                  batteryPowerWatts: snapshot.emphasisPowerWatts,
                  adapterInputPowerWatts: snapshot.adapterInputPowerWatts,
                  adapterMaxPowerWatts: snapshot.adapterMaxPowerWatts,
                  voltageVolts: snapshot.voltageVolts, currentAmps: snapshot.currentAmps,
                  powerSourceLabel: snapshot.powerSourceLabel)
    }
}

struct HistorySummary: Equatable, Sendable {
    var count: Int = 0
    var imported: Int = 0
    var first: Date?
    var last: Date?
}

struct HistoryDay: Sendable {
    let entries: [PowerHistoryEntry]
    let previous: Date?
    let next: Date?
}
