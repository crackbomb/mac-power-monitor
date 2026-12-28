import SwiftUI

struct MenuPanel: View {
    let model: BatteryMonitorModel
    let open: (Screen) -> Void
    let quit: () -> Void

    var body: some View {
        let reading = model.reading
        let snapshot = model.snapshot
        let ext = snapshot?.isExternalPowerConnected ?? model.live.last?.external ?? true
        let color = ext ? Ink.signal : Ink.contrast
        let metric: Metric = ext ? .input : .discharge
        VStack(spacing: 12) {
            if model.noInternalBattery {
                VStack(alignment: .leading, spacing: 10) {
                    Label("未检测到内置电池", systemImage: "desktopcomputer")
                        .font(.headline).foregroundStyle(Ink.signal)
                    Text("实时采样已暂停。可继续查看和导出已有记录。")
                        .font(.callout).foregroundStyle(Ink.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if let problem = model.recordingError { Text(problem).foregroundStyle(Ink.contrast) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18).modifier(InstrumentPanel())
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: reading?.symbol ?? "bolt.slash").foregroundStyle(color)
                        Text(reading?.title ?? "当前功率").fontWeight(.medium)
                        Spacer()
                        Text(reading?.status ?? "正在读取").foregroundStyle(Ink.muted)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Display.number(reading?.watts))
                            .font(.system(size: 40, weight: .medium, design: .rounded)).monospacedDigit()
                        if reading?.watts != nil {
                            Text("W").font(.system(size: 18, weight: .medium)).foregroundStyle(color)
                        }
                        Spacer()
                        Text(snapshot.map { "\($0.chargePercent)%" } ?? "—")
                            .font(.system(size: 20, weight: .medium, design: .rounded))
                        ChargeGauge(charge: snapshot?.chargePercent, compact: true)
                            .alignmentGuide(.firstTextBaseline) { $0.height - 2 }
                    }
                    TrendGraph(trend: shortTrend(model.live, metric: metric), mini: true, accent: color)
                        .frame(height: 61)
                    HStack {
                        Text(reading?.source ?? "等待传感器")
                        Spacer()
                        Text("近 5 分钟")
                    }
                    .font(.system(size: 11)).foregroundStyle(Ink.muted)
                }
                .padding(15).modifier(InstrumentPanel())
                if let error = model.recordingError ?? model.sensorError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.orange).lineLimit(2).help(error)
                }
                VStack(spacing: 9) {
                    if ext {
                        row("电池充入", reading?.chargingText ?? "—")
                        row("协商上限", Display.quantity(snapshot?.adapterMaxPowerWatts, digits: 0))
                    } else {
                        row("预计续航", snapshot?.timeRemainingMinutes.map { "\($0) 分钟" } ?? "估算中")
                        row("循环次数", snapshot?.cycleCount.map { "\($0) 次" } ?? "—")
                    }
                    row("电压 / 电流", Display.quantity(snapshot?.voltageVolts, unit: "V", digits: 2)
                        + "   /   " + Display.quantity(snapshot?.currentAmps, unit: "A", digits: 2))
                }
                .padding(.horizontal, 7)
            }
            Divider()
            HStack(spacing: 8) {
                Button("打开主窗口") { open(.live) }
                Button("历史记录") { open(.history) }
                Spacer()
                Button { open(.settings) } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("设置").help("设置")
                Button(action: quit) { Image(systemName: "power") }
                    .accessibilityLabel("退出").help("退出功率监视器")
            }
            .padding(.horizontal, 3)
        }
        .padding(13)
        .frame(width: 346)
        .background(Color(nsColor: .windowBackgroundColor))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit().fontWeight(.medium)
        }
    }
}
