import SwiftUI

struct SettingsView: View {
    let model: BatteryMonitorModel
    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section("外观与菜单栏") {
                Picker("外观", selection: $settings.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { style in Text(style.rawValue).tag(style) }
                }
                .pickerStyle(.segmented).fixedSize()
                Toggle("菜单栏同时显示电量百分比", isOn: $settings.menuIncludesCharge)
                    .onChange(of: settings.menuIncludesCharge) { model.statusChanged?() }
                Toggle("下次启动时只显示菜单栏", isOn: $settings.menuOnly)
                Text("关闭主窗口后仍会监测。点菜单栏瓦数可返回，按 ⌘Q 完全退出。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("历史与备份") {
                Picker("采样间隔", selection: $settings.interval) {
                    ForEach(AppSettings.intervals, id: \.self) { value in
                        Text(AppSettings.title(value)).tag(value)
                    }
                }
                Text("窗口或菜单展开时每秒读取，收起后每 5 秒读取，屏幕休眠时暂停。上面的间隔仅控制历史写入频率。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let earliest = model.summary.first {
                    LabeledContent("最早记录", value: Display.date(earliest))
                }
                if model.summary.imported > 0 {
                    LabeledContent("保留的旧记录", value: "\(model.summary.imported.formatted()) 条")
                }
                HStack {
                    Button("导出 CSV…") { model.export() }
                    Button("备份数据库…") { model.export(backup: true) }
                    Spacer()
                    Button("打开数据目录") { model.showFolder() }
                }
                .disabled(model.exporting)
                Text("数据仅保存在这台 Mac。原 JSON 保持不变，历史库上限 512 MiB。达到上限会提示并暂停写入，不会自动删除旧记录。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("诊断") {
                Toggle("启用本机诊断日志", isOn: $settings.diagnosticLoggingEnabled)
                Text("默认关闭。启用后最多每分钟写一条诊断信息，日志上限 10 MB。")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity)
    }
}
