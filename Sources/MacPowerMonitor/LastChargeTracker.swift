import Foundation
import PowerMonitorCore

struct LastChargeTracker: Sendable {
    private(set) var lastChargeDate: Date?
    private(set) var previousExternalPowerState: Bool?

    init(lastChargeDate: Date? = nil, previousExternalPowerState: Bool? = nil) {
        self.lastChargeDate = lastChargeDate
        self.previousExternalPowerState = previousExternalPowerState
    }

    mutating func ingest(_ snapshot: BatterySnapshot) {
        defer {
            previousExternalPowerState = snapshot.isExternalPowerConnected
        }

        guard
            previousExternalPowerState == true,
            snapshot.isExternalPowerConnected == false
        else {
            return
        }

        lastChargeDate = snapshot.capturedAt
    }

    func daysSinceLastCharge(referenceDate: Date, calendar: Calendar = .current) -> Int? {
        guard let lastChargeDate else {
            return nil
        }

        let start = calendar.startOfDay(for: lastChargeDate)
        let end = calendar.startOfDay(for: referenceDate)
        return calendar.dateComponents([.day], from: start, to: end).day
    }
}
