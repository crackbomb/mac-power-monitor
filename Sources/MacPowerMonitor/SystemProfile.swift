import Foundation

struct SystemProfile: Sendable {
    let machineName: String
    let chipText: String
    let memoryText: String
    let diskText: String

    static func placeholder() -> SystemProfile {
        SystemProfile(
            machineName: "Mac",
            chipText: "—",
            memoryText: SystemReader.memoryText(),
            diskText: "—"
        )
    }

    func refreshingDiskUsage() -> SystemProfile {
        SystemProfile(
            machineName: machineName,
            chipText: chipText,
            memoryText: memoryText,
            diskText: SystemReader.diskUsageText()
        )
    }

    func applying(_ hardwareInfo: HardwareInfo) -> SystemProfile {
        SystemProfile(
            machineName: hardwareInfo.machineName,
            chipText: hardwareInfo.chipText,
            memoryText: hardwareInfo.memoryText,
            diskText: diskText
        )
    }
}

enum SystemReader {
    static func hardwareInfo() -> HardwareInfo? {
        readHardwareInfo()
    }

    static func diskUsageText() -> String {
        guard
            let attributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
            let total = attributes[.systemSize] as? NSNumber,
            let free = attributes[.systemFreeSize] as? NSNumber
        else {
            return "暂不可用"
        }

        let usedBytes = total.int64Value - free.int64Value
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file

        let usedText = formatter.string(fromByteCount: usedBytes)
        let totalText = formatter.string(fromByteCount: total.int64Value)
        let percent = total.doubleValue > 0 ? Int((Double(usedBytes) / total.doubleValue) * 100) : 0

        return "\(usedText) / \(totalText) (\(percent)%)"
    }

    private static func readHardwareInfo() -> HardwareInfo? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPHardwareDataType", "-json"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return nil
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            return nil
        }

        guard
            let root = try? JSONDecoder().decode(SystemProfilerResponse.self, from: data),
            let hardware = root.SPHardwareDataType.first
        else {
            return nil
        }

        return HardwareInfo(
            machineName: hardware.machineName ?? hardware.machineModel ?? "Mac",
            chipText: hardware.chipType ?? "—",
            memoryText: hardware.physicalMemory ?? memoryText()
        )
    }

    static func memoryText() -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        return formatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory))
    }
}

struct HardwareInfo: Sendable {
    let machineName: String
    let chipText: String
    let memoryText: String
}

private struct SystemProfilerResponse: Decodable {
    let SPHardwareDataType: [SystemProfilerHardware]
}

private struct SystemProfilerHardware: Decodable {
    let machineName: String?
    let machineModel: String?
    let chipType: String?
    let physicalMemory: String?

    private enum CodingKeys: String, CodingKey {
        case machineName = "machine_name"
        case machineModel = "machine_model"
        case chipType = "chip_type"
        case physicalMemory = "physical_memory"
    }
}
