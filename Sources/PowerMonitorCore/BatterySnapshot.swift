import Foundation

public struct BatterySnapshot: Sendable, Equatable {
    public let capturedAt: Date
    public let chargePercent: Int
    public let isCharging: Bool
    public let isExternalPowerConnected: Bool
    public let isFullyCharged: Bool
    public let timeRemainingMinutes: Int?
    public let voltageVolts: Double?
    public let currentAmps: Double?
    public let batteryPowerWatts: Double?
    public let chargingPowerWatts: Double?
    public let dischargePowerWatts: Double?
    public let adapterInputPowerWatts: Double?
    public let adapterInputPowerSource: AdapterInputPowerSource?
    public let adapterMaxPowerWatts: Double?
    public let cycleCount: Int?

    init(capturedAt: Date, properties: [String: Any], liveAdapterInputPowerWatts: Double? = nil) {
        let chargePercent = RegistryValueReader.int(properties["CurrentCapacity"]) ?? 0
        let isExternalPowerConnected = RegistryValueReader.bool(properties["ExternalConnected"]) ?? false
        let isCharging = isExternalPowerConnected && RegistryValueReader.bool(properties["IsCharging"]) == true
        let isFullyCharged = isExternalPowerConnected && RegistryValueReader.bool(properties["FullyCharged"]) == true
        let timeRemainingMinutes = Self.resolveTimeRemaining(
            properties: properties,
            isCharging: isCharging,
            isExternalPowerConnected: isExternalPowerConnected
        )

        let voltageMillivolts = RegistryValueReader.int(properties["Voltage"])
        let amperageMilliamps = RegistryValueReader.int(properties["Amperage"])
        let voltageVolts = voltageMillivolts.map { Double($0) / 1_000 }
        let currentAmps = amperageMilliamps.map { Double($0) / 1_000 }
        let absoluteBatteryPowerWatts = Self.resolveBatteryPowerWatts(
            voltageMillivolts: voltageMillivolts,
            amperageMilliamps: amperageMilliamps
        )

        let adapterDetails = RegistryValueReader.dictionary(properties["AdapterDetails"])
        let telemetry = RegistryValueReader.dictionary(properties["PowerTelemetryData"])
        let telemetryBatteryPowerWatts = Self.resolveTelemetryBatteryPowerWatts(telemetry: telemetry)
        let validLiveInputPowerWatts = liveAdapterInputPowerWatts.flatMap {
            $0.isFinite && $0 >= 0 ? $0 : nil
        }
        let adapterInputPowerWatts = validLiveInputPowerWatts
            ?? Self.resolveAdapterInputPowerWatts(telemetry: telemetry)
        let adapterMaxPowerWatts = RegistryValueReader.int(adapterDetails["Watts"]).map(Double.init)
        let cycleCount = RegistryValueReader.int(properties["CycleCount"])
        let resolvedDischargePowerWatts = Self.resolveDischargePowerWatts(
            isExternalPowerConnected: isExternalPowerConnected,
            isCharging: isCharging,
            batteryPowerWatts: absoluteBatteryPowerWatts,
            telemetryBatteryPowerWatts: telemetryBatteryPowerWatts
        )

        self.capturedAt = capturedAt
        self.chargePercent = chargePercent
        self.isCharging = isCharging
        self.isExternalPowerConnected = isExternalPowerConnected
        self.isFullyCharged = isFullyCharged
        self.timeRemainingMinutes = timeRemainingMinutes
        self.voltageVolts = voltageVolts
        self.currentAmps = currentAmps
        self.batteryPowerWatts = absoluteBatteryPowerWatts
        self.chargingPowerWatts = isCharging ? absoluteBatteryPowerWatts : nil
        self.dischargePowerWatts = resolvedDischargePowerWatts
        self.adapterInputPowerWatts = isExternalPowerConnected ? adapterInputPowerWatts : nil
        if isExternalPowerConnected, adapterInputPowerWatts != nil {
            self.adapterInputPowerSource = validLiveInputPowerWatts != nil ? .smc : .systemTelemetry
        } else {
            self.adapterInputPowerSource = nil
        }
        self.adapterMaxPowerWatts = isExternalPowerConnected ? adapterMaxPowerWatts : nil
        self.cycleCount = cycleCount
    }

    public var powerSourceLabel: String {
        if isCharging {
            return "Charging"
        }

        if isExternalPowerConnected {
            return isFullyCharged ? "AC Power" : "External Power"
        }

        return "Battery"
    }

    public var batteryPowerLabel: String {
        isCharging ? "Battery Charge Power" : "Battery Drain"
    }

    public var emphasisPowerWatts: Double? {
        if isCharging {
            return chargingPowerWatts
        }

        return dischargePowerWatts
    }

    public var timeRemainingLabel: String {
        guard let timeRemainingMinutes else {
            return "Estimating"
        }

        let hours = timeRemainingMinutes / 60
        let minutes = timeRemainingMinutes % 60

        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }

        return "\(minutes)m"
    }

    private static func resolveTimeRemaining(
        properties: [String: Any],
        isCharging: Bool,
        isExternalPowerConnected: Bool
    ) -> Int? {
        if isCharging {
            return normalizedMinutes(RegistryValueReader.int(properties["AvgTimeToFull"]))
                ?? normalizedMinutes(RegistryValueReader.int(properties["TimeRemaining"]))
        }

        if !isExternalPowerConnected {
            return normalizedMinutes(RegistryValueReader.int(properties["TimeRemaining"]))
                ?? normalizedMinutes(RegistryValueReader.int(properties["AvgTimeToEmpty"]))
        }

        return nil
    }

    private static func normalizedMinutes(_ rawMinutes: Int?) -> Int? {
        guard let rawMinutes, rawMinutes >= 0, rawMinutes < 65_535 else {
            return nil
        }

        return rawMinutes
    }

    private static func resolveBatteryPowerWatts(
        voltageMillivolts: Int?,
        amperageMilliamps: Int?
    ) -> Double? {
        guard let voltageMillivolts, let amperageMilliamps else {
            return nil
        }

        let absoluteMilliwatts = abs(Double(voltageMillivolts) * Double(amperageMilliamps))
        return absoluteMilliwatts / 1_000_000
    }

    private static func resolveAdapterInputPowerWatts(telemetry: [String: Any]) -> Double? {
        if let directMilliwatts = RegistryValueReader.int(telemetry["SystemPowerIn"]), directMilliwatts > 0 {
            return Double(directMilliwatts) / 1_000
        }

        guard
            let currentMilliamps = RegistryValueReader.int(telemetry["SystemCurrentIn"]),
            let voltageMillivolts = RegistryValueReader.int(telemetry["SystemVoltageIn"]),
            currentMilliamps > 0,
            voltageMillivolts > 0
        else {
            return nil
        }

        let milliwatts = Double(currentMilliamps) * Double(voltageMillivolts)
        return milliwatts / 1_000_000
    }

    private static func resolveTelemetryBatteryPowerWatts(telemetry: [String: Any]) -> Double? {
        guard let rawMilliwatts = RegistryValueReader.int64(telemetry["BatteryPower"]) else {
            return nil
        }

        let watts = abs(Double(rawMilliwatts)) / 1_000
        return watts > 0.05 ? watts : nil
    }

    private static func resolveDischargePowerWatts(
        isExternalPowerConnected: Bool,
        isCharging: Bool,
        batteryPowerWatts: Double?,
        telemetryBatteryPowerWatts: Double?
    ) -> Double? {
        guard !isExternalPowerConnected && !isCharging else {
            return nil
        }

        // The system telemetry snapshot can predate unplugging by several seconds.
        return batteryPowerWatts ?? telemetryBatteryPowerWatts
    }
}

public enum AdapterInputPowerSource: Sendable {
    case smc
    case systemTelemetry
}

enum RegistryValueReader {
    static func int(_ value: Any?) -> Int? {
        switch value {
        case let value as NSNumber:
            return value.intValue
        case let value as Int:
            return value
        case let value as String:
            return Int(value)
        default:
            return nil
        }
    }

    static func bool(_ value: Any?) -> Bool? {
        switch value {
        case let value as Bool:
            return value
        case let value as NSNumber:
            return value.boolValue
        default:
            return nil
        }
    }

    static func dictionary(_ value: Any?) -> [String: Any] {
        switch value {
        case let value as [String: Any]:
            return value
        case let value as NSDictionary:
            return value as? [String: Any] ?? [:]
        default:
            return [:]
        }
    }

    static func int64(_ value: Any?) -> Int64? {
        switch value {
        case let value as NSNumber:
            return value.int64Value
        case let value as Int64:
            return value
        case let value as Int:
            return Int64(value)
        case let value as String:
            return Int64(value)
        default:
            return nil
        }
    }
}
