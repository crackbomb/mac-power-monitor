#!/bin/zsh
set -euo pipefail
previous=""
output=""
if (( $# )); then
  if [[ $# == 2 && $1 == --previous-backup && -d "$2" ]]; then
    previous="${2:a}"
  elif [[ $# == 2 && $1 == --output && "$2" == *.app && ! -e "$2" && ! -L "$2" && -d "${2:h}" ]]; then
    output="${2:a}"
  else
    print -u2 "用法：./build-app.sh [--previous-backup 已备份的旧版应用路径 | --output 新应用路径.app]"
    exit 2
  fi
fi
cd "$(dirname "$0")"
source scripts/swift-environment.zsh

name="MacPowerMonitor"
identifier="local.macpowermonitor.app"
target="$PWD/dist/$name.app"
candidate="$scratch/$name.app"
contents="$candidate/Contents"
function ensureStopped() {
  if [[ -z "$output" ]] && /usr/bin/pgrep -x "$name" >/dev/null; then
    print -u2 "功率监视器正在运行，请用 ⌘Q 退出后再升级。"
    exit 1
  fi
}
ensureStopped
swift build "${swift_options[@]}" -c release --product "$name"
bin="$(swift build "${swift_options[@]}" -c release --show-bin-path)"
mkdir -p "$contents/MacOS" "$contents/Resources"
install -m 755 "$bin/$name" "$contents/MacOS/$name"
swift scripts/generate-app-icon.swift "$scratch/AppIcon.iconset"
iconutil -c icns "$scratch/AppIcon.iconset" -o "$contents/Resources/AppIcon.icns"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>MacPowerMonitor</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>local.macpowermonitor.app</string>
  <key>CFBundleDisplayName</key><string>功率监视器</string>
  <key>CFBundleName</key><string>MacPowerMonitor</string>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.0.1</string>
  <key>CFBundleVersion</key><string>201</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticTermination</key><false/>
  <key>NSSupportsSuddenTermination</key><false/>
</dict>
</plist>
PLIST
plutil -lint "$contents/Info.plist"
chmod 755 "$candidate" "$contents" "$contents/MacOS" "$contents/Resources"
chmod 644 "$contents/Info.plist" "$contents/Resources/AppIcon.icns"
codesign --force --sign - --timestamp=none "$candidate"
codesign --verify --deep --strict "$candidate"
swiftc scripts/install-app.swift -o "$scratch/install-app"

if [[ -n "$output" ]]; then
  [[ ! -e "$output" && ! -L "$output" ]] || exit 1
  "$scratch/install-app" "$candidate" "$output" --new-only
  codesign --verify --deep --strict "$output"
  print "已生成独立安装包 $output"
  exit 0
fi
[[ ! -L "$PWD/dist" && ! -L "$target" ]] || { print -u2 "拒绝安装到符号链接。"; exit 1; }
mkdir -p "$PWD/dist"
if [[ -e "$target" ]]; then
  found="$(plutil -extract CFBundleIdentifier raw -o - "$target/Contents/Info.plist")"
  [[ "$found" == "$identifier" ]] || { print -u2 "目标不是功率监视器，已停止。"; exit 1; }
  codesign --verify --deep --strict "$target"
  if [[ -z "$previous" ]]; then
    archive="$HOME/Library/Application Support/MacPowerMonitor Backups"
    mkdir -p "$archive"
    previous="$(mktemp -d "$archive/$(date +%Y%m%d-%H%M%S).XXXXXXXX")/$name.app"
    ditto "$target" "$previous"
  fi
  if [[ "$target" -ef "$previous" || -L "$previous" ]]; then
    print -u2 "旧版备份必须是独立的应用副本。"
    exit 1
  fi
  codesign --verify --deep --strict "$previous"
  diff -qr "$target" "$previous"
  print "已核对旧版应用备份 $previous"
fi
ensureStopped
"$scratch/install-app" "$candidate" "$target"
if ! codesign --verify --deep --strict "$target"; then
  if [[ -d "$candidate" ]]; then "$scratch/install-app" "$candidate" "$target"; fi
  print -u2 "新版签名验证失败。"
  exit 1
fi
print "构建完成 $target"
