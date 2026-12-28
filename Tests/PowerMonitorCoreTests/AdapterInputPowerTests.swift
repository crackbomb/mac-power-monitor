import Foundation
import Testing
@testable import PowerMonitorCore

struct AdapterInputPowerTests {
    @Test func liveInputChangesWhileRegistryTelemetryStaysCached() {
        let properties = connectedProperties()
        let first = BatterySnapshot(
            capturedAt: .now,
            properties: properties,
            liveAdapterInputPowerWatts: 12.5
        )
        let second = BatterySnapshot(
            capturedAt: .now.addingTimeInterval(1),
            properties: properties,
            liveAdapterInputPowerWatts: 24.5
        )

        #expect(first.adapterInputPowerWatts == 12.5)
        #expect(second.adapterInputPowerWatts == 24.5)
        #expect(second.adapterInputPowerSource == .smc)
        #expect(second.adapterMaxPowerWatts == 15)
    }

    @Test func unavailableSensorFallsBackToRegistryTelemetry() {
        let snapshot = BatterySnapshot(capturedAt: .now, properties: connectedProperties())

        #expect(snapshot.adapterInputPowerWatts == 13.969)
        #expect(snapshot.adapterInputPowerSource == .systemTelemetry)
    }

    @Test(arguments: [-1.0, Double.nan, Double.infinity, -Double.infinity])
    func invalidSensorValuesFallBackToRegistryTelemetry(watts: Double) {
        let snapshot = BatterySnapshot(
            capturedAt: .now,
            properties: connectedProperties(),
            liveAdapterInputPowerWatts: watts
        )

        #expect(snapshot.adapterInputPowerWatts == 13.969)
        #expect(snapshot.adapterInputPowerSource == .systemTelemetry)
    }

    @Test func zeroIsAValidLiveReading() {
        let snapshot = BatterySnapshot(
            capturedAt: .now,
            properties: connectedProperties(),
            liveAdapterInputPowerWatts: 0
        )

        #expect(snapshot.adapterInputPowerWatts == 0)
        #expect(snapshot.adapterInputPowerSource == .smc)
    }

    @Test func disconnectedAdapterDoesNotDisplayResidualSensorPower() {
        var properties = connectedProperties()
        properties["ExternalConnected"] = false
        let snapshot = BatterySnapshot(
            capturedAt: .now,
            properties: properties,
            liveAdapterInputPowerWatts: 12.5
        )

        #expect(snapshot.adapterInputPowerWatts == nil)
        #expect(snapshot.adapterInputPowerSource == nil)
        #expect(snapshot.adapterMaxPowerWatts == nil)
    }

    @Test func voltageAndCurrentFallbackStillWorksWithoutDirectTelemetryPower() {
        var properties = connectedProperties()
        properties["PowerTelemetryData"] = ["SystemVoltageIn": 5_000, "SystemCurrentIn": 2_000]
        let snapshot = BatterySnapshot(capturedAt: .now, properties: properties)

        #expect(snapshot.adapterInputPowerWatts == 10)
        #expect(snapshot.adapterInputPowerSource == .systemTelemetry)
    }

    @Test func missingSensorAndTelemetryHaveNoInputPowerSource() {
        var properties = connectedProperties()
        properties["PowerTelemetryData"] = [:] as [String: Any]
        let snapshot = BatterySnapshot(capturedAt: .now, properties: properties)

        #expect(snapshot.adapterInputPowerWatts == nil)
        #expect(snapshot.adapterInputPowerSource == nil)
    }

    private func connectedProperties() -> [String: Any] {
        [
            "ExternalConnected": true,
            "IsCharging": false,
            "Voltage": 12_447,
            "Amperage": -986,
            "AdapterDetails": ["Watts": 15],
            "PowerTelemetryData": ["SystemPowerIn": 13_969],
        ]
    }
}
