import Foundation
import IOKit

public struct BatterySnapshotProvider: Sendable {
    public init() {}

    public func readSnapshot(now: Date = .now) throws -> BatterySnapshot {
        try readSnapshot(now: now, registry: readRegistry, fallback: SystemBattery.read,
                         adapter: { SMCPowerReader().readAdapterInputPowerWatts() })
    }

    func readSnapshot(now: Date, registry: () throws -> [String: Any],
                      fallback: () -> [String: Any]?, adapter: () -> Double?) throws -> BatterySnapshot {
        let properties: [String: Any]
        do {
            var raw = try registry()
            guard let percent = SystemBattery.percentage(current: RegistryValueReader.int(raw["CurrentCapacity"]),
                                                         maximum: RegistryValueReader.int(raw["MaxCapacity"])),
                  RegistryValueReader.bool(raw["ExternalConnected"]) != nil
            else { throw BatterySnapshotProviderError.missingState }
            raw["CurrentCapacity"] = percent
            properties = raw
        } catch {
            guard let recovered = fallback() else { throw error }
            properties = recovered
        }
        let input = RegistryValueReader.bool(properties["ExternalConnected"]) == true ? adapter() : nil
        return BatterySnapshot(capturedAt: now, properties: properties, liveAdapterInputPowerWatts: input)
    }

    private func readRegistry() throws -> [String: Any] {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))

        guard service != 0 else {
            throw BatterySnapshotProviderError.batteryServiceUnavailable
        }

        defer {
            IOObjectRelease(service)
        }

        var unmanagedProperties: Unmanaged<CFMutableDictionary>?
        let result = IORegistryEntryCreateCFProperties(service, &unmanagedProperties, kCFAllocatorDefault, 0)

        guard
            result == KERN_SUCCESS,
            let rawProperties = unmanagedProperties?.takeRetainedValue(),
            let properties = rawProperties as? [String: Any]
        else {
            throw BatterySnapshotProviderError.failedToReadProperties(result)
        }

        return properties
    }
}

public enum BatterySnapshotProviderError: LocalizedError {
    case missingState
    case batteryServiceUnavailable
    case failedToReadProperties(kern_return_t)

    public var errorDescription: String? {
        switch self {
        case .missingState:
            return "电量或供电状态缺失，正在等待下一次读取。"
        case .batteryServiceUnavailable:
            return "未检测到内置电池，可继续查看历史记录。"
        case let .failedToReadProperties(code):
            return "暂时读不到电池状态（IOKit \(code)）。"
        }
    }
}
