import SwiftUI

struct ArchiveView: View {
    let model: BatteryMonitorModel
    @State private var selection: Date?
    @State private var day: HistoryDay?
    @State private var trend: Trend?
    @State private var metric: Metric?
    @State private var page = 0
    @State private var problem: String?
    @State private var refreshID = 0
    @Environment(\.colorScheme) private var scheme
    private let pageSize = 50

    private var selected: Date { selection ?? model.summary.last ?? .now }
    private var start: Date { Calendar.current.startOfDay(for: selected) }
    private var title: String { Display.date(selected) }
    private var query: String {
        let relevant = Calendar.current.isDate(selected, inSameDayAs: model.summary.last ?? .now)
        return "\(title)-\(metric?.rawValue ?? "auto")-\(relevant ? model.summary.count : 0)-\(refreshID)"
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 13) {
                toolbar
                if let problem {
                    ContentUnavailableView {
                        Label("历史记录暂不可用", systemImage: "exclamationmark.triangle")
                    } description: { Text(problem) } actions: {
                        Button("重试") { refreshID += 1 }
                    }
                } else if !model.ready {
                    Spacer()
                    if model.recordingError == nil { ProgressView("正在核对历史记录…") }
                    else { Text("请先检查历史库，再重试。").foregroundStyle(.secondary) }
                    Spacer()
                } else if let day, day.entries.isEmpty {
                    ContentUnavailableView {
                        Label("当天没有记录", systemImage: "calendar")
                    } description: {
                        Text("用日期两侧的箭头跳到有数据的一天。")
                    }
                } else if let day, let trend {
                    VStack(spacing: 12) {
                        HStack(spacing: 10) {
                            Text(trend.metric.rawValue + "趋势").font(.system(size: 14, weight: .semibold))
                            Text(trend.metric.unit).foregroundStyle(Ink.muted)
                            Spacer()
                            Text("当天共 \(day.entries.count.formatted()) 条")
                                .foregroundStyle(Ink.muted).font(.system(size: 12))
                        }
                        TrendGraph(trend: trend, accent: trend.metric == .discharge ? Ink.contrast : Ink.signal)
                            .frame(height: min(218, max(86, proxy.size.height * 0.26)))
                        PlotStats(trend: trend)
                    }
                    .padding(.horizontal, 22).padding(.vertical, 16)
                    .modifier(InstrumentPanel())
                    table(day.entries)
                } else {
                    Spacer()
                    ProgressView().controlSize(.small)
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 26).padding(.bottom, 12)
        }
        .task(id: query) {
            guard model.ready else { return }
            let d = selected
            do {
                let (newDay, chart) = try await model.store.archive(at: d, metric: metric)
                guard !Task.isCancelled else { return }
                day = newDay
                trend = chart
                problem = nil
                page = min(page, max(0, (newDay.entries.count - 1) / pageSize))
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
        .onChange(of: model.ready) { refreshID += 1 }
        .onChange(of: start) { page = 0; day = nil; trend = nil }
    }

    private var toolbar: some View {
        HStack(spacing: 9) {
            Button { if let first = model.summary.first { selection = first } } label: {
                Image(systemName: "backward.end.fill")
            }
            .help("最早一天").accessibilityLabel("最早一天")
            .disabled(model.summary.first.map { Calendar.current.isDate(selected, inSameDayAs: $0) } ?? true)
            Button { selection = day?.previous } label: { Image(systemName: "chevron.left") }
                .disabled(day?.previous == nil).help("上一个有记录的日期").accessibilityLabel("上一个有记录的日期")
            DatePicker("日期", selection: Binding(get: { selected }, set: { selection = $0 }),
                       displayedComponents: .date)
                .labelsHidden().datePickerStyle(.compact).fixedSize().environment(\.locale, Locale(identifier: "zh_CN"))
            Button { selection = day?.next } label: { Image(systemName: "chevron.right") }
                .disabled(day?.next == nil).help("下一个有记录的日期").accessibilityLabel("下一个有记录的日期")
            Button("最新") { selection = nil; page = 0 }
            Spacer(minLength: 6)
            Picker("指标", selection: $metric) {
                Text("自动").tag(Metric?.none)
                ForEach(Metric.allCases, id: \.self) { m in Text(m.rawValue).tag(Optional(m)) }
            }
            .labelsHidden().frame(width: 128)
            Button { model.export(day: selected) } label: {
                Label("导出当天", systemImage: "square.and.arrow.up")
            }
            .disabled(model.exporting || day?.entries.isEmpty != false)
        }
        .controlSize(.regular).padding(.top, 3)
    }

    private func table(_ records: [PowerHistoryEntry]) -> some View {
        let pages = max(1, (records.count + pageSize - 1) / pageSize)
        let end = max(0, records.count - page * pageSize)
        let lower = max(end - pageSize, 0)
        return VStack(spacing: 0) {
            tableRow(["时间", "供电状态", "电量", "输入 W", "电池 W", "上限 W", "电压 V", "电流 A"], header: true)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 6))
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach((lower..<end).reversed(), id: \.self) { i in
                        let r = records[i]
                        tableRow([Display.time(r.recordedAt), r.sourceTitle, "\(r.chargePercent)%",
                                  Display.number(r.adapterInputPowerWatts), Display.number(r.batteryPowerWatts),
                                  Display.number(r.adapterMaxPowerWatts), Display.number(r.voltageVolts, digits: 2),
                                  Display.number(r.currentAmps, digits: 2)], header: false)
                        Divider().opacity(0.72)
                    }
                }
            }
            .id("\(title)-\(page)").textSelection(.enabled)
            HStack(spacing: 12) {
                Text("电池功率按充入或放电的绝对值显示。").foregroundStyle(.secondary)
                Spacer()
                Button("上一页") { page = max(0, page - 1) }.disabled(page == 0)
                Text("\(page + 1) / \(pages)").monospacedDigit()
                Button("下一页") { page += 1 }.disabled(page + 1 >= pages)
            }
            .controlSize(.small).font(.system(size: 12)).padding(.top, 9)
        }
    }

    private func tableRow(_ values: [String], header: Bool) -> some View {
        HStack(spacing: 5) {
            ForEach(values.indices, id: \.self) { index in
                Text(values[index])
                    .foregroundStyle(header ? .secondary : index == 1 ? Ink.accent(scheme) : Color.primary)
                    .frame(maxWidth: .infinity, alignment: index <= 1 ? .leading : .trailing)
                    .lineLimit(1).minimumScaleFactor(0.82)
            }
        }
        .monospacedDigit()
        .font(.system(size: header ? 12 : 13, weight: header ? .medium : .regular))
        .padding(.horizontal, 12).frame(height: header ? 30 : 35)
    }
}

extension PowerHistoryStore {
    func archive(at date: Date, metric: Metric?) throws -> (HistoryDay, Trend) {
        let day = try day(at: date)
        let last = day.entries.last?.recordedAt.timeIntervalSince1970 ?? date.timeIntervalSince1970
        let first = min(day.entries.first?.recordedAt.timeIntervalSince1970 ?? last, last - 30)
        let preferred: [Metric] = [.input, .discharge, .charging, .charge]
        let active = metric ?? preferred.first { candidate in
            day.entries.contains { candidate.value($0) != nil }
        } ?? .input
        return (day, Trend(records: day.entries, metric: active, range: first...last))
    }
}
