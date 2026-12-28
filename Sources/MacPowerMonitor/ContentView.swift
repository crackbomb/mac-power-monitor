import SwiftUI
import PowerMonitorCore

struct ContentView: View {
    @Bindable var model: BatteryMonitorModel
    @Environment(\.colorScheme) private var scheme
    @State private var showInfo = false
    @State private var previous: Screen = .live

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 26).padding(.top, 7).padding(.bottom, 16)
            if model.recordingError != nil || model.exportError != nil || model.notice != nil || model.exporting {
                Alerts(model: model).padding(.horizontal, 26).padding(.bottom, 12)
            }
            switch model.screen {
            case .live:
                if model.noInternalBattery {
                    ContentUnavailableView {
                        Label("未检测到内置电池", systemImage: "desktopcomputer")
                    } description: {
                        Text("实时功率需要 Mac 内置电池和相应的传感器。台式 Mac 可查看已有记录和导出数据。")
                            .frame(maxWidth: 400)
                    } actions: {
                        Button("查看历史记录") { model.screen = .history }
                        Button("重新检测") { model.refresh() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    LiveView(model: model)
                }
            case .history: ArchiveView(model: model)
            case .settings: SettingsView(model: model)
            }
            Divider()
            footer.padding(.vertical, 12).padding(.horizontal, 26)
        }
        .frame(minWidth: 740, minHeight: 580)
        .background(scheme == .dark ? Color(white: 0.115) : Color(red: 0.97, green: 0.976, blue: 0.975))
        .tint(Ink.accent(scheme))
        .onChange(of: model.screen) { old, screen in
            if screen == .settings && old != .settings { previous = old }
        }
    }

    private var header: some View {
        ZStack {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.signal)
                    .frame(width: 32, height: 32).background(Ink.panel, in: RoundedRectangle(cornerRadius: 9))
                Text("功率监视器").font(.system(size: 20, weight: .semibold))
                Spacer()
                Button { model.refresh() } label: { ToolbarGlyph(icon: "arrow.clockwise") }
                    .help("立即刷新  ⌘R").accessibilityLabel("立即刷新")
                Menu {
                    Button("所有记录 · 导出 CSV") { model.export() }
                    Button("备份数据库…") { model.export(backup: true) }
                    Divider()
                    Button("在访达中显示历史目录") { model.showFolder() }
                } label: { ToolbarGlyph(icon: "square.and.arrow.up") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .disabled(model.exporting).help("导出与备份").accessibilityLabel("导出与备份")
                Button { model.screen = model.screen == .settings ? previous : .settings } label: {
                    ToolbarGlyph(icon: model.screen == .settings ? "xmark" : "gearshape")
                }
                .help(model.screen == .settings ? "关闭设置" : "设置  ⌘,")
                .accessibilityLabel(model.screen == .settings ? "关闭设置" : "设置")
            }
            .buttonStyle(.plain)
            if model.screen == .settings {
                Text("设置").font(.headline)
            } else {
                HStack(spacing: 3) {
                    tab(.live, "实时概览", "bolt.fill")
                    tab(.history, "历史记录", "clock.arrow.circlepath")
                }
                .padding(3)
                .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .frame(height: 38)
    }

    private func tab(_ screen: Screen, _ title: String, _ icon: String) -> some View {
        let chosen = model.screen == screen
        return Button { model.screen = screen } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .medium))
                Text(title)
            }
            .font(.system(size: 13, weight: chosen ? .semibold : .regular))
            .foregroundStyle(chosen ? Ink.accent(scheme) : Color.secondary)
            .frame(width: 106, height: 29)
            .background {
                if chosen {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(scheme == .dark ? Color(white: 0.26) : Color.white)
                        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var footer: some View {
        HStack(spacing: 9) {
            Button { showInfo.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: model.noInternalBattery ? "desktopcomputer" : "laptopcomputer")
                    Text(model.systemProfile.machineName)
                    if model.systemProfile.chipText != "—" { Text("·  " + model.systemProfile.chipText) }
                    Image(systemName: "info.circle")
                }
            }
            .buttonStyle(.plain).help("设备详情")
            .popover(isPresented: $showInfo, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("设备详情").font(.headline)
                    data("芯片", model.systemProfile.chipText)
                    data("内存", model.systemProfile.memoryText)
                    data("磁盘已用", model.systemProfile.diskText)
                    data("上次断开电源", unplugTime(model.lastChargeDate))
                    data("最近读取", model.lastSuccess.map { Display.time($0) } ?? "—")
                }
                .padding(20).frame(width: 330)
            }
            Spacer()
            if let error = model.recordingError {
                Label("记录异常", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(error)
            } else if model.ready {
                Image(systemName: "internaldrive")
                Text("已保存 \(model.summary.count.formatted()) 条")
                Text("·")
                if model.noInternalBattery {
                    Text("已暂停采样")
                } else {
                    Button("每 " + AppSettings.title(model.settings.interval) + " 记录") { model.screen = .settings }
                        .buttonStyle(.plain).help("更改采样间隔")
                }
            } else {
                Text("正在核对历史记录…")
            }
        }
        .lineLimit(1).font(.system(size: 12)).foregroundStyle(.secondary)
    }

    private func data(_ name: String, _ value: String) -> some View {
        HStack { Text(name).foregroundStyle(.secondary); Spacer(); Text(value) }
    }
}

struct ToolbarGlyph: View {
    let icon: String
    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 15, weight: .medium))
            .frame(width: 28, height: 30)
            .contentShape(Rectangle())
    }
}

private struct Alerts: View {
    let model: BatteryMonitorModel
    var body: some View {
        VStack(spacing: 6) {
            if let error = model.recordingError {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(error).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if model.pendingCount > 0 { Text("\(model.pendingCount) 条待写入") }
                    Button("查看目录") { model.showFolder() }
                    Button("重试") { Task { await model.retrySaving() } }
                }
            }
            if model.exporting {
                HStack { ProgressView().controlSize(.small); Text("正在保存文件…"); Spacer() }
            } else if let text = model.exportError ?? model.notice {
                HStack {
                    Image(systemName: model.exportError != nil ? "exclamationmark.triangle" : "checkmark.circle")
                    Text(text)
                    Spacer()
                    Button("关闭") { model.exportError = nil; model.notice = nil }
                }
            }
        }
        .font(.system(size: 12)).controlSize(.small)
        .padding(10)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
    }
}

func unplugTime(_ date: Date?) -> String {
    guard let date else { return "尚无记录" }
    return Display.date(date) + "  " + Display.time(date, seconds: false)
}

struct ChargeGauge: View {
    let charge: Int?
    var compact = false
    private var color: Color { (charge ?? 100) <= 20 ? Ink.contrast : Ink.signal }
    var body: some View {
        HStack(spacing: 2) {
            HStack(spacing: compact ? 1.6 : 2.1) {
                ForEach(0..<20, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(i * 5 < (charge ?? 0) ? color : .white.opacity(0.14))
                }
            }
            .padding(4)
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(.white.opacity(0.32), lineWidth: 1))
            Capsule().fill(.white.opacity(0.36)).frame(width: 3, height: 10)
        }
        .frame(width: compact ? 82 : 124, height: compact ? 18 : 23)
        .accessibilityHidden(true)
    }
}

private struct LiveView: View {
    let model: BatteryMonitorModel
    @State private var span = Span.short
    @State private var cached: Trend?
    @State private var queryError: String?
    @Environment(\.colorScheme) private var scheme
    private var metric: Metric {
        let ext = model.snapshot?.isExternalPowerConnected ?? model.live.last?.external ?? true
        return ext ? .input : .discharge
    }
    private var accent: Color { metric == .input ? Ink.signal : Ink.contrast }
    private var queryKey: String {
        "\(span.rawValue)|\(metric.rawValue)|\(model.summary.count)|\(Int((model.lastSuccess ?? .now).timeIntervalSince1970 / 30))"
    }

    var body: some View {
        GeometryReader { frame in
            let compact = frame.size.height < 565
            let short = frame.size.height < 465
            ScrollView {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: short ? 8 : (compact ? 11 : 16)) {
                        liveHeader(compact: compact)
                        Rectangle().fill(.white.opacity(0.13)).frame(height: 1)
                        plotHeader
                        graph(short: short)
                    }
                    .padding(.horizontal, compact ? 23 : 28)
                    .padding(.vertical, short ? 11 : (compact ? 15 : 23))
                    .modifier(InstrumentPanel())
                    .frame(minHeight: short ? 282 : (compact ? 324 : 390))
                    electrical(compact: compact)
                }
                .padding(.horizontal, 26).padding(.bottom, compact ? 12 : 18)
                .frame(minHeight: frame.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .task(id: queryKey) {
            guard span != .short else { cached = nil; queryError = nil; return }
            let end = model.lastSuccess ?? .now
            let start = end.addingTimeInterval(-Double(span.rawValue))
            let metric = self.metric
            if cached?.metric != metric { cached = nil }
            do {
                let result = try await model.store.plot(metric: metric, from: start, through: end)
                guard !Task.isCancelled else { return }
                cached = result
                queryError = nil
            } catch {
                if !Task.isCancelled { queryError = error.localizedDescription }
            }
        }
    }

    @ViewBuilder private func graph(short: Bool) -> some View {
        let trend = span == .short ? shortTrend(model.live, metric: metric) : cached
        if let queryError {
            Text(queryError).foregroundStyle(Ink.contrast).frame(maxWidth: .infinity, minHeight: 150)
        } else if let trend {
            TrendGraph(trend: trend, accent: accent).frame(minHeight: short ? 89 : 111, maxHeight: .infinity)
            PlotStats(trend: trend)
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 160)
        }
    }

    private func liveHeader(compact: Bool) -> some View {
        let reading = model.reading
        let battery = model.snapshot?.chargePercent
        return HStack(alignment: .center, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: reading?.symbol ?? "bolt.slash.fill").foregroundStyle(accent)
                    Text(reading?.title ?? "当前功率")
                    if reading?.snapshot.adapterInputPowerSource == .systemTelemetry {
                        Text("可能延迟").foregroundStyle(Ink.contrast).font(.caption)
                    }
                }
                .font(.system(size: 15, weight: .medium))
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text(Display.number(reading?.watts))
                        .font(.system(size: compact ? 56 : 67, weight: .medium, design: .rounded))
                        .tracking(-1.6).monospacedDigit()
                    if reading?.watts != nil {
                        Text("W").font(.system(size: compact ? 24 : 29, weight: .medium)).foregroundStyle(accent)
                    }
                }
                Text(model.sensorError ?? sourceDetail(reading))
                    .foregroundStyle(model.sensorError == nil ? Ink.muted : Ink.contrast)
                    .font(.system(size: 13)).lineLimit(2)
            }
            Spacer(minLength: 5)
            VStack(alignment: .trailing, spacing: 10) {
                HStack(spacing: 7) {
                    Circle().fill(reading != nil ? accent : Ink.contrast).frame(width: 7, height: 7)
                    Text(reading?.status ?? "等待读数")
                }
                .font(.system(size: 14, weight: .medium))
                HStack(spacing: 14) {
                    ChargeGauge(charge: battery)
                    Text(battery.map { "\($0)%" } ?? "—")
                        .font(.system(size: compact ? 29 : 34, weight: .medium, design: .rounded)).monospacedDigit()
                }
                Text(batteryDetail(reading))
                    .foregroundStyle(Ink.muted).font(.system(size: 13)).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func sourceDetail(_ reading: PowerReading?) -> String {
        guard let reading else { return "正在读取电池数据…" }
        if reading.external && reading.watts != nil && reading.snapshot.isCharging {
            return reading.source + " · 含电池充入功率"
        }
        return reading.source
    }

    private func batteryDetail(_ reading: PowerReading?) -> String {
        guard let reading else { return "请检查电源状态" }
        if reading.snapshot.isCharging || !reading.external { return reading.timeLabel }
        return reading.snapshot.isFullyCharged ? "电池电量已满" : "当前由适配器供电"
    }

    private var plotHeader: some View {
        HStack(spacing: 12) {
            Text(metric.rawValue + "趋势").font(.system(size: 15, weight: .semibold))
            Text("W").font(.system(size: 12)).foregroundStyle(Ink.muted)
            if let last = model.lastSuccess {
                Text("·  " + Display.time(last) + " 更新")
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.muted)
            }
            Spacer()
            HStack(spacing: 2) {
                ForEach(Span.allCases, id: \.self) { duration in
                    Button {
                        if duration != span { cached = nil; span = duration }
                    } label: {
                        Text(duration.label)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(span == duration ? Color.white : Ink.muted)
                            .frame(width: 64, height: 25)
                            .background(.white.opacity(span == duration ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(span == duration ? .isSelected : [])
                }
            }
            .padding(3).background(.black.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func electrical(compact: Bool) -> some View {
        let s = model.snapshot
        let attached = s?.isExternalPowerConnected ?? true
        return VStack(alignment: .leading, spacing: compact ? 11 : 15) {
            HStack {
                Text("电池与供电").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("上次断开电源  " + unplugTime(model.lastChargeDate))
                    .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack(spacing: 0) {
                if attached {
                    detail("电池充入", "battery.100.bolt", model.reading?.chargingText ?? "—",
                           "仅在电池充电时显示，适配器输入包含此项。")
                    detail("协商上限", "cable.connector", Display.quantity(s?.adapterMaxPowerWatts, digits: 0),
                           "电脑与适配器协商的输入上限，实际功率看上方。")
                } else {
                    detail("剩余续航", "clock", s?.timeRemainingMinutes.map { "\($0) 分" } ?? "估算中", "由系统根据当前使用情况估算。")
                    detail("供电来源", "battery.75", "内置电池", "当前没有外接电源。")
                }
                detail("电池电压", "bolt", Display.quantity(s?.voltageVolts, unit: "V", digits: 2), "电池母线电压。")
                detail("电池电流", "waveform.path", Display.quantity(s?.currentAmps, unit: "A", digits: 2), "负值表示电池流出电流。")
                detail("循环次数", "arrow.triangle.2.circlepath", s?.cycleCount.map { "\($0) 次" } ?? "—",
                       "系统报告的电池循环次数。", last: true)
            }
            .padding(.vertical, compact ? 12 : 16)
            .background(Color.primary.opacity(scheme == .dark ? 0.045 : 0.032), in: RoundedRectangle(cornerRadius: 13))
        }
        .padding(.top, compact ? 16 : 22)
    }

    private func detail(_ title: String, _ symbol: String, _ value: String, _ hint: String, last: Bool = false) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).foregroundStyle(Ink.accent(scheme))
                    Text(title).foregroundStyle(.secondary)
                }
                .font(.system(size: 12))
                Text(value).font(.system(size: 19, weight: .medium, design: .rounded)).monospacedDigit()
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 15).frame(maxWidth: .infinity, alignment: .leading)
            if !last { Divider().frame(height: 38) }
        }
        .help(hint)
    }
}

func shortTrend(_ records: [PowerHistoryEntry], metric: Metric) -> Trend {
    let latest = records.last?.recordedAt.timeIntervalSince1970 ?? Date.now.timeIntervalSince1970
    let first = records.first?.recordedAt.timeIntervalSince1970 ?? latest
    let start = max(latest - 300, min(latest - 30, first))
    return Trend(records: records, metric: metric, range: start...latest)
}

extension PowerHistoryStore {
    func plot(metric: Metric, from: Date, through: Date) throws -> Trend {
        let records = try entries(from: from, until: through.addingTimeInterval(0.001))
        return Trend(records: records, metric: metric, range: from.timeIntervalSince1970...through.timeIntervalSince1970)
    }
}
