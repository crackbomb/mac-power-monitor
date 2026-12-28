#!/bin/zsh
set -euo pipefail
previous=""
output=""
universal=0
function showUsage() {
  print "用法：./build-app.sh [--universal] [--previous-backup 已备份的旧版应用路径 | --output 新应用路径.app]"
}
while (( $# )); do
  case "$1" in
    --universal) universal=1; shift ;;
    --previous-backup)
      [[ $# -ge 2 && -z "$output$previous" && -d "$2" ]] || { showUsage >&2; exit 2; }
      previous="${2:a}"; shift 2 ;;
    --output)
      [[ $# -ge 2 && -z "$output$previous" && "$2" == *.app && ! -e "$2" && ! -L "$2" && -d "${2:h}" ]] ||
        { showUsage >&2; exit 2; }
      output="${2:a}"; shift 2 ;;
    --help|-h) showUsage; exit 0 ;;
    *) showUsage >&2; exit 2 ;;
  esac
done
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
mkdir -p "$contents/MacOS" "$contents/Resources"
executable="$contents/MacOS/$name"
architectures=("$(uname -m)")
if (( universal )); then architectures=(arm64 x86_64); fi
slices=()
for cpu in "${architectures[@]}"; do
  swift build "${swift_options[@]}" --arch "$cpu" -c release --product "$name"
  bin="$(swift build "${swift_options[@]}" --arch "$cpu" -c release --show-bin-path)"
  xcrun lipo "$bin/$name" -verify_arch "$cpu"
  slices+=("$bin/$name")
done
if (( universal )); then
  xcrun lipo -create "${slices[@]}" -output "$executable"
  chmod 755 "$executable"
else
  install -m 755 "$slices[1]" "$executable"
fi
# A Release link can leave absolute source/object paths in the Mach-O
# debug map. Strip them on this new executable before signing the bundle.
xcrun strip -S -no_code_signature_warning "$executable"
xcrun lipo "$executable" -verify_arch "${architectures[@]}"
print "架构 $(xcrun lipo -archs "$executable")"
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
  <key>CFBundleShortVersionString</key><string>2.1.0</string>
  <key>CFBundleVersion</key><string>210</string>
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
codesign --verify --deep --strict --all-architectures "$candidate"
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
