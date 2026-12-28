import IOKit

struct SMCPowerReader: Sendable {
    func readAdapterInputPowerWatts() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else {
            return nil
        }
        defer { IOObjectRelease(service) }

        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else {
            return nil
        }
        defer { IOServiceClose(connection) }

        // PDTR measures total DC input, including power used to charge the battery.
        let key: UInt32 = 0x50445452
        guard let info = read(connection: connection, key: key, command: 9) else {
            return nil
        }

        let dataSize = info[28..<32].enumerated().reduce(UInt32(0)) {
            $0 | UInt32($1.element) << (8 * $1.offset)
        }
        guard
            dataSize == 2 || dataSize == 4,
            let dataType = String(bytes: info[32..<36].reversed(), encoding: .ascii),
            let value = read(connection: connection, key: key, command: 5, dataSize: dataSize)
        else {
            return nil
        }

        return Self.decodePowerWatts(dataType: dataType, bytes: Array(value[48..<(48 + Int(dataSize))]))
    }

    static func decodePowerWatts(dataType: String, bytes: [UInt8]) -> Double? {
        let watts: Double
        switch (dataType, bytes.count) {
        case ("flt ", 4):
            let bits = bytes.enumerated().reduce(UInt32(0)) {
                $0 | UInt32($1.element) << (8 * $1.offset)
            }
            watts = Double(Float(bitPattern: bits))
        case ("sp78", 2), ("sp87", 2), ("sp96", 2):
            let rawValue = Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
            let divisor: Double = dataType == "sp78" ? 256 : dataType == "sp87" ? 128 : 64
            watts = Double(rawValue) / divisor
        default:
            return nil
        }

        return watts.isFinite && watts >= 0 ? watts : nil
    }

    private func read(
        connection: io_connect_t,
        key: UInt32,
        command: UInt8,
        dataSize: UInt32 = 0
    ) -> [UInt8]? {
        // AppleSMC's key request has a fixed 80-byte C ABI. Explicit offsets avoid
        // Swift nested-struct padding changing the result, command, or payload fields.
        var input = [UInt8](repeating: 0, count: 80)
        var output = [UInt8](repeating: 0, count: 80)
        for index in 0..<4 {
            input[index] = UInt8(truncatingIfNeeded: key >> (8 * index))
            input[28 + index] = UInt8(truncatingIfNeeded: dataSize >> (8 * index))
        }
        input[42] = command

        var outputSize = output.count
        let result = input.withUnsafeBytes { inputBuffer in
            output.withUnsafeMutableBytes { outputBuffer in
                IOConnectCallStructMethod(
                    connection,
                    2,
                    inputBuffer.baseAddress,
                    inputBuffer.count,
                    outputBuffer.baseAddress,
                    &outputSize
                )
            }
        }

        guard result == KERN_SUCCESS, outputSize == 80, output[40] == 0 else {
            return nil
        }

        return output
    }
}
