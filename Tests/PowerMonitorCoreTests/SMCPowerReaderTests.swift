import Testing
@testable import PowerMonitorCore

struct SMCPowerReaderTests {
    @Test(arguments: [
        ("flt ", [UInt8(0), 0, 0x48, 0x41]),
        ("sp78", [UInt8(0x0C), 0x80]),
        ("sp87", [UInt8(0x06), 0x40]),
        ("sp96", [UInt8(0x03), 0x20]),
    ])
    func decodesSupportedPowerFormats(dataType: String, bytes: [UInt8]) {
        #expect(SMCPowerReader.decodePowerWatts(dataType: dataType, bytes: bytes) == 12.5)
    }

    @Test(arguments: [
        ("flt ", [UInt8(0), 0, 0x80, 0xBF]),
        ("flt ", [UInt8(0), 0, 0xC0, 0x7F]),
        ("flt ", [UInt8(0), 0, 0x80, 0x7F]),
        ("flt ", [UInt8(0), 0]),
        ("flt ", [UInt8(0), 0, 0, 0, 0]),
        ("sp78", [UInt8(0xFF), 0]),
        ("sp78", [UInt8(0)]),
        ("ui32", [UInt8(0), 0, 0, 0]),
    ])
    func rejectsInvalidReadings(dataType: String, bytes: [UInt8]) {
        #expect(SMCPowerReader.decodePowerWatts(dataType: dataType, bytes: bytes) == nil)
    }

    @Test func preservesZeroPower() {
        #expect(SMCPowerReader.decodePowerWatts(dataType: "flt ", bytes: [0, 0, 0, 0]) == 0)
    }
}
