#!/bin/zsh
set -euo pipefail
render=""
smoke=0
while (( $# )); do
  case "$1" in
    --render)
      if (( $# < 2 )) || [[ -z "$2" ]]; then print -u2 "请提供新的预览文件夹。"; exit 2; fi
      render="${2:a}"
      if [[ -e "$render" || -L "$render" ]]; then print -u2 "预览文件夹已存在，请选择新目录。"; exit 2; fi
      shift 2 ;;
    --smoke) smoke=1; shift ;;
    *) print -u2 "用法：./test.sh [--render 新目录] [--smoke]"; exit 2 ;;
  esac
done
cd "$(dirname "$0")"
source scripts/swift-environment.zsh

# CLT packages Swift Testing outside the macOS SDK, unlike full Xcode.
frameworks="$(xcode-select -p)/Library/Developer"
testing_options=(--disable-xctest)
if [[ -d "$frameworks/Frameworks/Testing.framework" ]]; then
  export DYLD_LIBRARY_PATH="$frameworks/usr/lib${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}"
  testing_options+=(-Xswiftc "-F$frameworks/Frameworks" -Xlinker "-F$frameworks/Frameworks"
                    -Xlinker -rpath -Xlinker "$frameworks/Frameworks"
                    -Xlinker -rpath -Xlinker "$frameworks/usr/lib")
fi
swift test "${swift_options[@]}" "${testing_options[@]}"
if [[ -z "$render" && "$smoke" == 0 ]]; then exit 0; fi

bin="$(swift build "${swift_options[@]}" --show-bin-path)"
mkdir -p "$scratch/home" "$scratch/pending"
function compileCheck() {
  swiftc -parse-as-library -swift-version 6 -target "$(uname -m)-apple-macosx14.0" \
    -I "$bin/Modules" "$bin"/{MacPowerMonitor,PowerMonitorCore}.build/*.swift.o \
    "scripts/$1.swift" -o "$scratch/$1"
}
function isolatedCheck() {
  CFFIXED_USER_HOME="$scratch/home" HOME="$scratch/home" "$@"
}
if [[ -n "$render" ]]; then
  compileCheck RenderChecks
  isolatedCheck "$scratch/RenderChecks" "$render"
fi
if (( smoke )); then
  compileCheck LifecycleChecks
  isolatedCheck "$scratch/LifecycleChecks"
  isolatedCheck "$scratch/LifecycleChecks" --pending-exit "$scratch/pending"
  rows="$(sqlite3 -readonly "$scratch/pending/power-history-v2.sqlite3" \
    'SELECT count(*) FROM samples WHERE at=1800000000 AND percent=81')"
  [[ "$rows" == 1 ]] || { print -u2 "退出前未能写入最后一条样本。"; exit 1; }
  print "PASS pending sample on disk"
fi
