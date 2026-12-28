import Foundation
import IOKit.ps

/// IOPowerSources can report a UPS alongside the internal battery. Never use an
/// accessory's capacity, current or adapter state as a measurement of the Mac.
enum SystemBattery {
    static func read() -> [String: Any]? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        let sources = list.compactMap { source -> [String: Any]? in
            IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
        }
        guard var data = properties(from: sources) else { return nil }
        if data["ExternalConnected"] as? Bool == true,
           let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any],
           let watts = RegistryValueReader.int(adapter[kIOPSPowerAdapterWattsKey]), watts > 0 {
            data["AdapterDetails"] = ["Watts": watts]
        }
        return data
    }

    static func percentage(current: Int?, maximum: Int?) -> Int? {
        guard let current, current >= 0 else { return nil }
        let maxValue = maximum ?? 100
        guard maxValue > 0, current <= maxValue else { return nil }
        return Int((100.0 * Double(current) / Double(maxValue)).rounded())
    }

    static func properties(from sources: [[String: Any]]) -> [String: Any]? {
        for row in sources {
            guard row[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  RegistryValueReader.bool(row[kIOPSIsPresentKey]) != false,
                  let state = row[kIOPSPowerSourceStateKey] as? String,
                  state == kIOPSACPowerValue || state == kIOPSBatteryPowerValue,
                  let percent = percentage(current: RegistryValueReader.int(row[kIOPSCurrentCapacityKey]),
                                           maximum: RegistryValueReader.int(row[kIOPSMaxCapacityKey])) else { continue }
            var out: [String: Any] = [
                "CurrentCapacity": percent, "MaxCapacity": 100,
                "ExternalConnected": state == kIOPSACPowerValue,
                "IsCharging": RegistryValueReader.bool(row[kIOPSIsChargingKey]) ?? false,
                "FullyCharged": RegistryValueReader.bool(row[kIOPSIsChargedKey]) ?? false
            ]
            // IOPS reports mV, signed mA, and times in minutes.
            if let mv = RegistryValueReader.int(row[kIOPSVoltageKey]), mv > 0 { out["Voltage"] = mv }
            out["Amperage"] = RegistryValueReader.int(row[kIOPSCurrentKey])
            out["AvgTimeToFull"] = RegistryValueReader.int(row[kIOPSTimeToFullChargeKey])
            out["AvgTimeToEmpty"] = RegistryValueReader.int(row[kIOPSTimeToEmptyKey])
            return out
        }
        return nil
    }
}
