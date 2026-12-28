import Foundation
import Testing
@testable import PowerMonitorCore

struct CompatibilityTests {
    private func internalBattery() -> [String: Any] {
        ["Type": "InternalBattery", "Is Present": true, "Power Source State": "Battery Power",
         "Current Capacity": 3000, "Max Capacity": 5000, "Is Charging": false,
         "Voltage": 12500, "Current": -800, "Time to Empty": 211]
    }

    @Test func capacityInChargeUnitsIncludesTheLastFewPercent() throws {
        for (remaining, expected) in [(3500, 70), (50, 1), (0, 0), (4999, 100)] {
            let data = ["CurrentCapacity": remaining, "MaxCapacity": 5000, "ExternalConnected": false] as [String: Any]
            let snapshot = try BatterySnapshotProvider().readSnapshot(
                now: Date(), registry: { data }, fallback: { Issue.record("Unexpected fallback"); return nil },
                adapter: { Issue.record("No adapter on battery"); return nil })
            #expect(snapshot.chargePercent == expected)
        }
    }

    @Test func validPercentageKeepsTheLivePowerSource() throws {
        let data: [String: Any] = ["CurrentCapacity": 83, "MaxCapacity": 100, "ExternalConnected": true,
                                    "AdapterDetails": ["Watts": 96]]
        let value = try BatterySnapshotProvider().readSnapshot(now: .now, registry: { data },
                      fallback: { Issue.record("Valid primary state"); return nil }, adapter: { 27.5 })
        #expect(value.chargePercent == 83)
        #expect(value.adapterMaxPowerWatts == 96)
        #expect(value.adapterInputPowerWatts == 27.5)
    }

    @Test func missingPrimaryServiceUsesOnlyInternalBattery() throws {
        let row = internalBattery()
        var ups = row
        ups["Type"] = "UPS"
        ups["Current Capacity"] = 4200
        var absent = row
        absent["Is Present"] = false
        let sources = [ups, absent, row]
        let snapshot = try BatterySnapshotProvider().readSnapshot(
            now: .now, registry: { throw BatterySnapshotProviderError.batteryServiceUnavailable },
            fallback: { SystemBattery.properties(from: sources) }, adapter: { nil })
        #expect(snapshot.chargePercent == 60)
        #expect(snapshot.timeRemainingMinutes == 211)
        #expect(snapshot.dischargePowerWatts == 10)
        #expect(snapshot.currentAmps == -0.8)
        #expect(snapshot.adapterInputPowerWatts == nil)
        #expect(SystemBattery.properties(from: [ups, absent]) == nil)
    }

    @Test func unavailableBatteryNeverInventsAReading() {
        #expect(throws: BatterySnapshotProviderError.self) {
            try BatterySnapshotProvider().readSnapshot(
                now: .now, registry: { throw BatterySnapshotProviderError.batteryServiceUnavailable },
                fallback: { nil }, adapter: { Issue.record("No battery"); return 65.0 })
        }
    }

    @Test func invalidPrimaryCapacityCanRecoverUsingTheSystemSource() throws {
        var ac = internalBattery()
        ac["Power Source State"] = "AC Power"
        ac["Time to Full Charge"] = 33
        ac["Is Charging"] = true
        ac["Current"] = 1000
        let value = try BatterySnapshotProvider().readSnapshot(
            now: .now, registry: { ["CurrentCapacity": 101, "MaxCapacity": 100, "ExternalConnected": false] },
            fallback: { SystemBattery.properties(from: [ac]) }, adapter: { nil })
        #expect(value.chargePercent == 60)
        #expect(value.isCharging)
        #expect(value.timeRemainingMinutes == 33)
        #expect(value.chargingPowerWatts == 12.5)
        #expect(value.adapterInputPowerWatts == nil)
    }

    @Test func badOrUnknownSourcesAreIgnored() {
        for (key, item) in [("Current Capacity", -2 as Any), ("Max Capacity", 0 as Any),
                            ("Current Capacity", 6400 as Any), ("Power Source State", "Off Line" as Any),
                            ("Type", "Other" as Any)] {
            var source = internalBattery()
            source[key] = item
            #expect(SystemBattery.properties(from: [source]) == nil)
        }
        var noPower = internalBattery()
        noPower["Voltage"] = nil
        noPower["Current"] = nil
        noPower["Time to Empty"] = -1
        let props = SystemBattery.properties(from: [noPower])
        #expect(props != nil)
        if let props {
            let s = BatterySnapshot(capturedAt: .now, properties: props)
            #expect(s.dischargePowerWatts == nil)
            #expect(s.timeRemainingMinutes == nil)
        }
    }
}
