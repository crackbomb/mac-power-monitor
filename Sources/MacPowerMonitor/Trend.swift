import Foundation

enum Metric: String, CaseIterable, Sendable {
    case input = "适配器输入", discharge = "电池放电", charging = "电池充入"
    case battery = "电池功率", maximum = "协商上限", charge = "电量", voltage = "电压", current = "电流"

    var unit: String {
        switch self {
        case .voltage: "V"
        case .current: "A"
        case .charge: "%"
        default: "W"
        }
    }
    var digits: Int {
        switch self {
        case .voltage, .current: 2
        case .charge: 0
        default: 1
        }
    }
    func value(_ item: PowerHistoryEntry) -> Double? {
        switch self {
        case .input: item.adapterInputPowerWatts
        case .discharge: item.external ? nil : item.batteryPowerWatts
        case .charging: item.powerSourceLabel == "Charging" ? item.batteryPowerWatts : nil
        case .battery: item.batteryPowerWatts
        case .maximum: item.adapterMaxPowerWatts
        case .charge: Double(item.chargePercent)
        case .voltage: item.voltageVolts
        case .current: item.currentAmps
        }
    }
}

enum Span: Int, CaseIterable {
    case short = 300, hour = 3600, day = 86400
    var label: String {
        switch self {
        case .short: "5 分钟"
        case .hour: "1 小时"
        case .day: "24 小时"
        }
    }
}

struct Trend: Sendable {
    struct Point: Sendable {
        let time: Double
        let value: Double
        var startsLine: Bool
    }
    let metric: Metric
    let start: Double
    let end: Double
    let points: [Point]
    let low: Double?
    let high: Double?
    let mean: Double?
    let yLow: Double
    let yHigh: Double
    let count: Int
    private let raw: [Point]

    init(records: [PowerHistoryEntry], metric: Metric, range: ClosedRange<Double>? = nil) {
        self.metric = metric
        var samples: [Point] = []
        var sum = 0.0
        var minimum = Double.infinity
        var maximum = -Double.infinity
        var previous: PowerHistoryEntry?
        for (index, row) in records.enumerated() {
            let time = row.recordedAt.timeIntervalSince1970
            if let range, !range.contains(time) { continue }
            guard let value = metric.value(row), value.isFinite else {
                previous = nil
                continue
            }
            var newLine = true
            if let previous {
                let dt = row.recordedAt.timeIntervalSince(previous.recordedAt)
                let gap = dt > 12 && !Self.isRegularInterval(dt, at: index, in: records)
                newLine = gap || dt < 0 || (metric == .battery && previous.external != row.external)
            }
            samples.append(Point(time: time, value: value, startsLine: newLine))
            previous = row
            sum += value
            minimum = min(minimum, value)
            maximum = max(maximum, value)
        }
        count = samples.count
        raw = samples
        low = samples.isEmpty ? nil : minimum
        high = samples.isEmpty ? nil : maximum
        mean = samples.isEmpty ? nil : sum / Double(samples.count)
        end = range?.upperBound ?? records.last?.recordedAt.timeIntervalSince1970 ?? Date.now.timeIntervalSince1970
        start = min(range?.lowerBound ?? records.first?.recordedAt.timeIntervalSince1970 ?? end - 300, end - 1)
        if samples.isEmpty { minimum = 0; maximum = 1 }
        let floorSpan: Double = switch metric {
        case .charge: 4
        case .current, .voltage: 0.15
        default: 2
        }
        let padding = max(floorSpan / 2, (maximum - minimum) * 0.18)
        yLow = metric == .current ? minimum - padding : max(0, minimum - padding)
        yHigh = metric == .charge ? min(100, maximum + padding) : maximum + padding
        points = Self.compact(samples, start: start, end: end)
    }

    /// The legacy format has no sampling interval. Require a matching neighbor
    /// before connecting across a long interval; an isolated gap stays blank.
    private static func isRegularInterval(_ dt: Double, at index: Int, in rows: [PowerHistoryEntry]) -> Bool {
        for interval in AppSettings.intervals where interval > 12 {
            let seconds = Double(interval)
            let tolerance = max(5.0, seconds * 0.01)
            guard abs(dt - seconds) <= tolerance else { continue }
            func matches(_ i: Int) -> Bool {
                guard i > 0 && i < rows.count else { return false }
                let delta = rows[i].recordedAt.timeIntervalSince(rows[i-1].recordedAt)
                return abs(delta - seconds) <= tolerance
            }
            return matches(index - 1) || matches(index + 1)
        }
        return false
    }

    /// Keep extrema within each continuous segment and preserve both endpoints.
    private static func compact(_ input: [Point], start: Double, end: Double) -> [Point] {
        guard input.count > 1200 else { return input }
        var result = [Point]()
        var left = 0
        let scale = 560 / (end - start)
        while left < input.count {
            let bin = floor((input[left].time - start) * scale)
            var right = left + 1, minIndex = left, maxIndex = left
            while right < input.count && !input[right].startsLine &&
                    floor((input[right].time - start) * scale) == bin {
                if input[right].value < input[minIndex].value { minIndex = right }
                if input[right].value > input[maxIndex].value { maxIndex = right }
                right += 1
            }
            let a = min(minIndex, maxIndex), b = max(minIndex, maxIndex)
            if input[left].startsLine && a != left { result.append(input[left]) }
            result.append(input[a])
            if b != a { result.append(input[b]) }
            if right - 1 > b && (right == input.count || input[right].startsLine) {
                result.append(input[right - 1])
            }
            left = right
        }
        return result
    }

    func nearest(to time: Double) -> Point? {
        guard !raw.isEmpty else { return nil }
        var a = 0, b = raw.count
        while a < b {
            let m = (a + b) / 2
            if raw[m].time < time { a = m + 1 } else { b = m }
        }
        var i = min(a, raw.count - 1)
        if i > 0, abs(raw[i - 1].time - time) < abs(raw[i].time - time) { i -= 1 }
        return abs(raw[i].time - time) <= max(6, (end - start) / 100) ? raw[i] : nil
    }
}
