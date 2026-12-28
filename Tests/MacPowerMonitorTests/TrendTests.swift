import Testing
import Foundation
@testable import MacPowerMonitor

struct TrendTests {
    @Test func missingValuesAndSleepDoNotDrawFakeConnections() {
        let plot = Trend(records: [entry(0), entry(5), entry(10, ac: false), entry(15), entry(300)],
                         metric: .input)
        #expect(plot.count == 4)
        #expect(plot.points.map(\.startsLine) == [true,false,true,true])
        #expect(plot.nearest(to: 150) == nil)
        #expect(plot.nearest(to: 300)?.value == 11.25)
    }

    @Test func shortSpikesSurviveReductionAndMeanUsesRawSamples() throws {
        let rows = (0..<12000).map { n in
            PowerHistoryEntry(snapshot: sample(n, input: n == 300 ? 96 : 12),
                              recordedAt: Date(timeIntervalSince1970: Double(n)))
        }
        let plot = Trend(records: rows, metric: .input)
        #expect(plot.points.count < 1500)
        #expect(plot.points.contains { $0.value == 96 })
        #expect(plot.high == 96)
        #expect(plot.low == 12)
        let mean = try #require(plot.mean)
        #expect(abs(mean - 12.007) < 0.000001)
    }

    @Test func noReadingIsDifferentFromAZeroReading() {
        let noData = Trend(records: [entry(1, ac: false)], metric: .input)
        #expect(noData.mean == nil)
        let connected = sample(1, input: 0)
        let zero = Trend(records: [PowerHistoryEntry(snapshot: connected, recordedAt: connected.capturedAt)], metric: .input)
        #expect(zero.mean == 0)
        #expect(zero.yHigh > zero.yLow)
    }

    @Test func signedCurrentAndChargeAreNotDropped() {
        let values = [entry(0), entry(15, ac: false)]
        let current = Trend(records: values, metric: .current)
        #expect(current.low == -0.6)
        #expect(current.high == 0.75)
        #expect(Trend(records: values, metric: .charge).mean == 78)
    }
}

extension TrendTests {
    @Test func regularLongIntervalsConnectButBreaksDoNot() {
        let minutes = [0,60,121,180,241,900,960,1020]
        let trend = Trend(records: minutes.map { entry($0) }, metric: .input)
        #expect(trend.points.map(\.startsLine) == [true,false,false,false,false,true,false,false])
        let sparse = Trend(records: [entry(20),entry(7200)], metric: .input)
        #expect(sparse.points.map(\.startsLine) == [true,true])
    }

    @Test func downsamplingNeverJoinsSeparateSegments() {
        let first = Array(0..<2000)
        let second = Array(2030..<5000)
        let trend = Trend(records: (first + second).map { entry($0) }, metric: .input, range: 0...86400)
        #expect(trend.points.contains { $0.time >= 2030 && $0.startsLine })
        #expect(trend.points.last?.time == 4999)
    }
}

extension TrendTests {
    @Test func automaticHistoryUsesAnAvailableMeasurementAndHonorsExplicitSelection() async throws {
        let ws = try Workspace()
        defer { ws.cleanup() }
        let store = PowerHistoryStore(directory: ws.dir)
        let battery = entry(10, ac: false)
        _ = try await store.append([battery])
        let (_, initial) = try await store.archive(at: battery.recordedAt, metric: nil)
        #expect(initial.metric == .discharge)
        #expect(initial.count == 1)
        let (_, explicit) = try await store.archive(at: battery.recordedAt, metric: .input)
        #expect(explicit.metric == .input)
        #expect(explicit.count == 0)
    }
}
