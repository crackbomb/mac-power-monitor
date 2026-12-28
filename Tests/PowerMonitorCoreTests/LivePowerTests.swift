import Foundation
import Testing
@testable import PowerMonitorCore

struct LivePowerTests {
    @Test func prefersLiveBatteryCurrentOverCachedTelemetry() {
        let value = BatterySnapshot(capturedAt: .now, properties: [
            "ExternalConnected": false, "Voltage": 12_000, "Amperage": -1000,
            "PowerTelemetryData": ["BatteryPower": -31000],
        ])
        #expect(value.dischargePowerWatts == 12)
    }

    @Test func usesFallbackIfAmperageIsMissing() {
        let value = BatterySnapshot(capturedAt: .now, properties: [
            "ExternalConnected": false, "PowerTelemetryData": ["BatteryPower": -3100],
        ])
        #expect(value.dischargePowerWatts == 3.1)
    }

    @Test func disconnectedBatteryDoesNotShowStaleChargeFlag() {
        let value = BatterySnapshot(capturedAt: .now, properties: [
            "ExternalConnected": false, "IsCharging": true, "Amperage": -250, "Voltage": 12_000,
        ], liveAdapterInputPowerWatts: 65)
        #expect(!value.isCharging)
        #expect(value.dischargePowerWatts == 3)
    }

    @Test func unknownTimeCandidateFallsThroughToValidMinutes() {
        let value = BatterySnapshot(capturedAt: .now, properties: [
            "ExternalConnected": false, "TimeRemaining": 65535, "AvgTimeToEmpty": 42,
        ])
        #expect(value.timeRemainingMinutes == 42)
    }
}
