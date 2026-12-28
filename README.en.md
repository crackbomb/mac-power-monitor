<p align="center">
  <img src="docs/previews/icon.png" width="100" height="100" alt="Mac Power Monitor icon">
</p>

<h1 align="center">Mac Power Monitor</h1>

<p align="center">
  See how much power flows into your Mac when plugged in and how much it draws from the battery when unplugged.
</p>

<p align="center">
  <strong>macOS 14+</strong> · Apple silicon and Intel · SwiftUI · Local storage<br>
  <a href="README.md">简体中文</a> · English
</p>

![Live overview with input power, charge level, trend chart and battery details](docs/previews/overview.png)

The charger in this example negotiated a **67 W** ceiling. At this instant the Mac is receiving **28.5 W**, including **23.2 W** going into the battery. Adding those numbers would count the charging power twice.

All screenshots show native app views with fixed, simulated readings. The app interface is in Simplified Chinese.

## Compatibility

| Mac | What to expect | Verification |
| --- | --- | --- |
| MacBook Air or Pro with Apple silicon | Live watts, menu bar, battery details and history, subject to available sensors | AC readings, menu bar and persistence tested on an M4 MacBook Air. Discharge and error states tested with fixtures |
| Intel MacBook running macOS 14 or later | The same app, with readings dependent on the hardware and macOS | x86_64 build and signature verified. No physical Intel Mac tested |
| Mac mini, iMac, Mac Studio, Mac Pro or another Mac without an internal battery | Browse, back up and export existing records. Live sampling pauses. Whole-machine power is unavailable | [Simulated no-battery view](docs/previews/no-battery.png) |

The current app runs on macOS only. A connected UPS is excluded from the internal battery readings.

## Run from source

Build prerequisites include Git, a Swift 6.3-compatible toolchain, the macOS SDK and either Xcode or Command Line Tools. The scripts check for **50 GiB of free disk space** before building and remove their temporary files afterward. The built app runs without developer tools.

If needed, install the command line tools with `xcode-select --install`, then check `swift --version`. In Terminal, run the following commands.

```sh
git clone https://github.com/crackbomb/mac-power-monitor.git
cd mac-power-monitor
./run-monitor.sh
```

The first run builds for your Mac and opens the app. Later, double-click `dist/MacPowerMonitor.app`. The app needs no account, internet connection or administrator privileges to monitor power.

<details>
<summary><strong>Build a universal app or update an existing build</strong></summary>

Quit the running app with ⌘Q before replacing the default bundle. In the project directory, run the commands below.

```sh
./build-app.sh --universal
lipo -archs dist/MacPowerMonitor.app/Contents/MacOS/MacPowerMonitor
./run-monitor.sh
```

The executable should contain both `arm64` and `x86_64`. Universal builds require a toolchain and SDK that support both. Run `./build-app.sh` alone for a native build.

- To build alongside a running copy, use `./build-app.sh --universal --output /tmp/MacPowerMonitor.app` with a new destination in an existing directory.
- Rebuild after pulling source updates. Before replacing the default app, the build script verifies and backs up the old bundle under `~/Library/Application Support/MacPowerMonitor Backups/`.
- Builds use local ad hoc signing. This repository currently distributes source only, with no notarized installer.

</details>

## Daily use

<table>
  <tr>
    <td width="35%" align="center"><img src="docs/previews/menu.png" alt="Menu bar panel with current watts, battery percentage and a mini chart"></td>
    <td width="65%" align="center"><img src="docs/previews/battery.png" alt="Dark appearance with an amber battery discharge chart"></td>
  </tr>
</table>

- Click the menu bar reading for a quick chart, battery level, voltage and current. If watts are unavailable, the menu bar can still show battery percentage.
- In the overview (`实时概览`), switch between 5 minutes, 1 hour and 24 hours. Move the pointer over the chart to inspect a sample. Green shows adapter input. Amber shows battery discharge.
- Closing the window keeps monitoring active. Click the menu bar reading and choose `打开主窗口` to reopen the window. Use the power button at the bottom right of the panel or press ⌘Q to quit.

### Explore a day

![History showing day navigation, metric selection, the chart and individual rows](docs/previews/history.png)

1. Press ⌘2 for history (`历史记录`). The arrows skip empty days. The first button jumps to the earliest recorded day.
2. The default `自动` setting chooses an available metric. The picker also offers adapter input, battery discharge, battery charging, battery power, negotiated limit, charge level, voltage and current.
3. Click `导出当天` for a single day of CSV data, or press ⌘E for all records. Choose `备份数据库` for a full-precision snapshot.

### Settings and shortcuts

<details>
<summary>Show the settings window</summary>

![Settings with appearance, menu bar, sampling, backup and diagnostics](docs/previews/settings.png)

</details>

| Shortcut | Action | Shortcut | Action |
| --- | --- | --- | --- |
| ⌘1 | Live view | ⌘2 | History |
| ⌘R | Refresh | ⌘E | Export all CSV |
| ⌘, | Settings | ⌘W | Close the window |
| ⌘M | Minimize | ⌘Q | Quit |

Settings (`设置`) include system, light and dark appearance, a charge percentage next to the watts and a menu-bar-only launch option. The app does not add a login item.

## How to read the numbers

- **Adapter input** measures DC power entering the Mac, including power used to charge the battery. Wall power also includes charger losses. The app tries the SMC `PDTR` reading first, then system telemetry or input voltage multiplied by current. Telemetry may lag.
- **Battery charging and discharge** use the magnitude of battery voltage times current. When discharging, battery telemetry is a fallback. The table preserves the sign of the current.
- **Negotiated limit** is the maximum power for the current connection. Actual input can be much lower.
- A dash means no usable reading. A display of `0.0 W` means the reading is zero at the displayed precision.

If the primary battery interface is unavailable, the app checks the macOS power sources interface. It uses only an internal battery and leaves missing watts blank.

The window and open panel refresh about once per second. The background interval is about five seconds. Sampling pauses during display sleep. Saved history defaults to one sample per five seconds and can be spaced up to two hours apart. The 5-minute view uses recent live samples. Longer views use stored records. Averages use valid samples. Charts preserve gaps and infer regular intervals from neighboring timestamps when necessary.

## Local data and recovery

Choose `设置 → 打开数据目录` for `~/Library/Application Support/MacPowerMonitor/`. History stays on the Mac. Remove identifying details before sharing screenshots, and keep databases, exports, backups and logs out of public issues.

| File | Contents |
| --- | --- |
| `power-history-v2.sqlite3` | Active SQLite history. Companion `-wal` and `-shm` files may be present while the app runs |
| `power-history.json` | Read-only legacy data. The initial import verifies all eight fields in order and preserves duplicate timestamps |
| `Logs/diagnostic-v2.log` | Optional local log, off by default for new installs, at most one entry per minute, capped at 10 MiB. The prior diagnostic log is untouched |

**Use the built-in database backup** for a consistent snapshot. Copying the database alone while the app runs may miss recent records in the WAL. CSV exports use UTC timestamps and three decimal places for measurements. Daily selection follows the Mac’s local time zone.

<details>
<summary><strong>Restore a snapshot or troubleshoot a write failure</strong></summary>

1. Quit with ⌘Q and make a separate copy of the entire current data folder.
2. Move the existing database and its matching `-wal` and `-shm` files together to a safe location.
3. Copy the verified snapshot into the data folder as `power-history-v2.sqlite3`. Reopen the app and check the date range and record count. Newer records remain in the database you set aside.

An unreadable legacy file pauses import. When the main database reaches 512 MiB or a write fails, the app keeps existing records and retries about every 30 seconds. Click `重试` to retry manually. Up to 720 pending samples can wait in memory. Once full, the queue stops accepting new samples. Force-quitting can lose pending samples.

</details>

## Development checks

```sh
./test.sh
./test.sh --render /tmp/mac-power-previews --smoke
```

The second command adds native previews and a short menu bar, window and storage check using isolated history. Use a preview directory that does not already exist.

References · [Apple’s universal binary guide](https://developer.apple.com/documentation/apple-silicon/building-a-universal-macos-binary) · [IOKit power source capacity](https://developer.apple.com/documentation/iokit/kiopscurrentcapacitykey)
