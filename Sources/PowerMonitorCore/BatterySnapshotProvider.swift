import Foundation
import IOKit

public struct BatterySnapshotProvider: Sendable {
    public init() {}

    public func readSnapshot(now: Date = .now) throws -> BatterySnapshot {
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

        guard let percent = RegistryValueReader.int(properties["CurrentCapacity"]),
              (0...100).contains(percent), RegistryValueReader.bool(properties["ExternalConnected"]) != nil
        else { throw BatterySnapshotProviderError.missingState }

        let liveAdapterInputPowerWatts = RegistryValueReader.bool(properties["ExternalConnected"]) == true
            ? SMCPowerReader().readAdapterInputPowerWatts()
            : nil

        return BatterySnapshot(
            capturedAt: now,
            properties: properties,
            liveAdapterInputPowerWatts: liveAdapterInputPowerWatts
        )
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
