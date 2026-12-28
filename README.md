<p align="center">
  <img src="docs/previews/icon.png" width="100" height="100" alt="功率监视器图标">
</p>

<h1 align="center">Mac Power Monitor · 功率监视器</h1>

<p align="center">
  接电时看适配器输入，拔电后看电池放电。点一下菜单栏，就能回看最近的功率变化。
</p>

<p align="center">
  <strong>macOS 14+</strong> · Apple 芯片与 Intel · SwiftUI · 本地存储<br>
  简体中文 · <a href="README.en.md">English guide</a>
</p>

![实时概览，显示适配器输入、电池电量、功率曲线和电池参数](docs/previews/overview.png)

上图中，充电器与 Mac 协商的上限是 **67 W**，此刻实际输入 **28.5 W**，其中 **23.2 W** 正在给电池充电。充入功率已包含在输入读数里，两者不能相加。

所有截图都由应用的原生界面配合固定的模拟数据生成。仓库不包含个人使用记录。

## 这台 Mac 能用吗？

| 设备 | 可用功能 | 验证情况 |
| --- | --- | --- |
| Apple 芯片 MacBook Air / Pro | 实时功率、菜单栏、电池详情和历史记录。具体读数取决于传感器 | 已在 M4 MacBook Air 实测接电读取、菜单栏和历史写入。放电与部分异常状态使用模拟数据测试 |
| 可运行 macOS 14 或更新系统的 Intel MacBook | 同一套界面和记录功能，读数取决于系统提供的电池与功率信息 | x86_64 编译和签名检查通过，尚未在 Intel 实机验证 |
| Mac mini、iMac、Mac Studio、Mac Pro 等无内置电池的 Mac | 可查看、导出和备份已有记录。实时采样暂停，不提供整机功耗 | 已模拟无内置电池的情况，见[界面示例](docs/previews/no-battery.png) |

当前版本是 **macOS 原生应用**，界面为简体中文。没有 iPhone、iPad 或 Apple Watch 客户端。外置 UPS 的电量不会当作 Mac 的电量。

## 从源码运行

本仓库提供源码。运行构建脚本需要 Git、Swift 6.3 或兼容工具链、macOS SDK，以及 Xcode 或 Command Line Tools。构建脚本会检查至少 **50 GiB 可用磁盘空间**，临时构建文件会在结束时清理。运行已构建的应用无需开发工具。

在终端执行以下命令。缺少开发工具时，先运行 `xcode-select --install`，安装后用 `swift --version` 检查版本。

```sh
git clone https://github.com/crackbomb/mac-power-monitor.git
cd mac-power-monitor
./run-monitor.sh
```

首次执行会为当前 Mac 编译并打开应用。以后可双击 `dist/MacPowerMonitor.app`。应用运行时不需要登录账号、联网或管理员权限。

<details>
<summary><strong>构建同时包含 Apple 芯片和 Intel 的通用应用，或更新已有安装</strong></summary>

在项目目录中执行。若要替换默认应用，先在菜单栏面板点击退出，或打开应用后按 ⌘Q。

```sh
./build-app.sh --universal
lipo -archs dist/MacPowerMonitor.app/Contents/MacOS/MacPowerMonitor
./run-monitor.sh
```

检查结果应同时包含 `arm64` 和 `x86_64`。通用构建需要工具链和 SDK 都支持两种架构。只给当前 Mac 构建时，运行 `./build-app.sh` 即可。

- 需要单独生成新包时，可用 `./build-app.sh --universal --output /tmp/MacPowerMonitor.app`。目标必须尚不存在，父目录需已存在。
- 已有安装不会随源码自动更新。拉取更新后需重新构建。默认替换前会校验旧版并把它备份到 `~/Library/Application Support/MacPowerMonitor Backups/`。
- 脚本使用本地临时签名。仓库当前没有经过 Apple 公证的预编译安装包。

</details>

## 日常使用

### 菜单栏与电池供电

<table>
  <tr>
    <td width="35%" align="center"><img src="docs/previews/menu.png" alt="菜单栏弹窗，包含实时瓦数、电量、小型趋势图和常用操作"></td>
    <td width="65%" align="center"><img src="docs/previews/battery.png" alt="电池供电时的深色概览，琥珀色曲线表示电池放电功率"></td>
  </tr>
</table>

- **瞄一眼当前功率**。菜单栏常驻瓦数，点开可看电量、短期曲线、电压和电流。瓦数不可用时，若能读取电量，菜单栏会显示百分比。
- **比较一段时间的负载**。在实时概览切换近 5 分钟、1 小时或 24 小时。移动指针查看具体时间和原始采样值。绿色表示适配器输入，琥珀色表示电池放电。
- **只留菜单栏**。关闭窗口后继续监测。点击瓦数再选“打开主窗口”即可返回。需要完全停止时，使用面板右下角的电源按钮或按 ⌘Q。

### 回看历史

![历史记录页，包含日期导航、指标选择、功率曲线、样本明细和当天导出按钮](docs/previews/history.png)

1. 按 ⌘2 进入历史记录。日期两侧的箭头会跳过没有记录的日子，最左侧按钮跳到第一天。
2. “自动”会挑选当天有读数的指标。也可手动选择适配器输入、电池放电、充入、电池功率、协商上限、电量、电压或电流。
3. 选择“导出当天”获取当天的 CSV。按 ⌘E 可导出所有日期，保留完整精度请使用“备份数据库”。

### 设置与快捷键

<details>
<summary>查看设置页截图</summary>

![深色模式设置页，包含菜单栏、采样间隔、数据库备份和诊断选项](docs/previews/settings.png)

</details>

| 快捷键 | 操作 | 快捷键 | 操作 |
| --- | --- | --- | --- |
| ⌘1 | 实时概览 | ⌘2 | 历史记录 |
| ⌘R | 立即刷新 | ⌘E | 导出全部 CSV |
| ⌘, | 设置 | ⌘W | 关闭窗口，保留菜单栏 |
| ⌘M | 最小化 | ⌘Q | 完全退出 |

设置中可以跟随系统或固定浅色、深色外观，开启菜单栏电量百分比，或选择下次启动时只显示菜单栏。应用不会自动添加登录项。

## 读数与采样

| 读数 | 怎么看 |
| --- | --- |
| 适配器输入 | 进入 Mac 的直流功率，包含电池充入部分。插座端还包含充电器自身损耗。优先读 SMC 的 `PDTR`，缺失时尝试系统遥测或输入电压乘电流。遥测可能延迟 |
| 电池充入与放电 | 由电池电压乘电流的绝对值计算。放电时若没有电压或电流，会尝试电池遥测。表格中的电流保留正负号 |
| 协商上限 | 当前连接可用的输入功率上限。即使显示 67 W，实际输入也可能只有几瓦 |
| `—` 与 `0.0 W` | 前者表示没有可用值，后者表示读数为零或按显示精度舍入为零 |

内置电池接口暂不可用时，应用会尝试 macOS 系统电源接口。不同机型能提供的字段可能不同。应用不会用充电器额定功率、模拟数据或外置 UPS 来补出缺失的瓦数。

- 窗口或菜单面板展开时约每秒刷新，收起后约每 5 秒刷新。屏幕休眠时暂停。
- 历史写入默认为每 5 秒一次，可调整至最长 2 小时。近 5 分钟使用即时样本，较长时段与历史页使用已保存样本。
- 均值按有效样本计算。图表按时间绘制，在数据中断处留空。没有采样间隔标记的记录会根据相邻时间推断间隔。

## 数据与隐私

在“设置 → 打开数据目录”查看 `~/Library/Application Support/MacPowerMonitor/`。应用只在本机保存记录。公开反馈问题前，请先遮盖截图中的设备和使用信息，不要附上原始记录、数据库、日志或备份。

| 文件 | 用途 |
| --- | --- |
| `power-history-v2.sqlite3` | 当前 SQLite 历史库。运行时可能同时存在 `-wal` 和 `-shm` 文件 |
| `power-history.json` | 旧版历史。首次导入会按原顺序复核八个字段，保留重复时间戳，原件保持不变 |
| `Logs/diagnostic-v2.log` | 可选诊断日志，新安装默认关闭，旧设置沿用。每分钟最多写一次，上限 10 MiB。旧版 `Logs/diagnostic.log` 不会被修改 |

**备份用应用内的“备份数据库”。** 它会生成一致的 SQLite 快照。运行时只复制主数据库文件可能遗漏尚在 WAL 中的记录。CSV 适合分析，时间使用 UTC，测量值保留三位小数。日期选择按本机时区划分。

<details>
<summary><strong>恢复快照与处理写入失败</strong></summary>

1. 按 ⌘Q 完全退出，先完整复制当前数据目录并单独保留。
2. 将现有数据库和同名 `-wal`、`-shm` 文件一起移到保留目录。不要混用不同时间点的文件。
3. 将核验过的快照复制为 `power-history-v2.sqlite3`，启动后检查历史范围和条数。快照之后采集的数据仍保存在移出的数据库中。

旧 JSON 无法解码时会停止导入并显示提示。数据库主文件达到 512 MiB 或磁盘写入失败时，旧记录不会自动淘汰。程序约每 30 秒重试，也可点“重试”。最多在内存中暂存 720 条，队列满后暂停加入新样本。强制退出可能丢失尚未写入的样本。

</details>

## 开发验证

```sh
./test.sh
./test.sh --render /tmp/mac-power-previews --smoke
```

第一个命令运行自动化测试。第二个命令还会用模拟数据生成预览，并短暂显示测试窗口和菜单栏，检查读取、历史写入及退出保存。请指定尚不存在的预览目录。测试使用隔离的历史库。

技术参考 · [Apple 通用 macOS 二进制文件指南](https://developer.apple.com/documentation/apple-silicon/building-a-universal-macos-binary) · [IOKit 电源信息](https://developer.apple.com/documentation/iokit/kiopscurrentcapacitykey)
