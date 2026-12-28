# Sourced by build-app.sh and test.sh after changing to the package root.
# Build products, module cache and test profiles are private to this invocation.
umask 077
for volume in "$PWD" /private/tmp; do
  available="$(df -Pk "$volume" | awk 'END {print $4}')"
  if (( available < 50 * 1024 * 1024 )); then
    print -u2 "可用空间不足 50 GiB，已停止构建。"
    exit 1
  fi
done
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
[[ -d "$SDKROOT" ]] || { print -u2 "找不到 macOS SDK。"; exit 1; }
readonly scratch="$(mktemp -d /private/tmp/MacPowerMonitor.XXXXXXXX)"
function disposeBuildScratch() {
  if [[ "$scratch" == /private/tmp/MacPowerMonitor.???????? && -d "$scratch" && ! -L "$scratch" && -O "$scratch" ]]; then
    /bin/rm -rf -- "$scratch"
  fi
}
trap disposeBuildScratch EXIT
export CLANG_MODULE_CACHE_PATH="$scratch/modules"
swift_options=(--scratch-path "$scratch/build" --cache-path "$scratch/cache"
               --config-path "$scratch/config" --security-path "$scratch/security"
               --manifest-cache local --sdk "$SDKROOT" -j 5)
