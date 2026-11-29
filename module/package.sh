#!/bin/bash
# Assemble the installable module. Run from the project root:
#
#   bash module/package.sh <base-module-folder> [output.zip]
#
# <base-module-folder> is a Mosey module you obtained yourself: it provides system/ (Google's
# files) and sepolicy.rule. Also needed:
#   driver/wlan_tx/out/wlan_montx.ko        your patched driver
#   driver/wonder_module/out/wonder_mosey.ko
#   device/proc_version.txt                 adb shell cat /proc/version > device/proc_version.txt
#   CC                                      Android NDK clang for aarch64
# The zip contains Google's and your vendor's binaries. Do not publish it.
set -euo pipefail
BASE=${1:?usage: bash module/package.sh <base-module-folder> [output.zip]}
OUT=${2:-module/mosey-edge30-v5.0.zip}
: "${CC:?set CC to the NDK aarch64 clang}"
M=module
for f in $BASE/system/vendor/bin/mosey_server driver/wlan_tx/out/wlan_montx.ko \
         driver/wonder_module/out/wonder_mosey.ko device/proc_version.txt bridge/run_bridge.sh; do
  [ -f "$f" ] || { echo "missing: $f"; exit 1; }
done

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cp -R "$BASE/system" "$T/"
[ -d "$BASE/META-INF" ] && cp -R "$BASE/META-INF" "$T/"
[ -f "$BASE/LICENSE" ] && cp "$BASE/LICENSE" "$T/"
cp $M/module.prop $M/customize.sh $M/service.sh $M/action.sh $M/uninstall.sh $M/sepolicy.rule "$T/"
cp driver/wonder_module/out/wonder_mosey.ko "$T/system/vendor/lib/modules/wonder_mosey.ko"
mkdir -p "$T/bridge"
cp bridge/run_bridge.sh bridge/wifi_state.sh bridge/qs.sh bridge/watcher.sh driver/wlan_tx/out/wlan_montx.ko "$T/bridge/"
cp device/proc_version.txt "$T/bridge/kernel.txt"
$CC -static -O2 -o "$T/bridge/mosey_bridge" bridge/mosey_bridge.c
$CC -static -O2 -o "$T/bridge/monif" tools/radio_test/monif.c

OUT_ABS=$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")
rm -f "$OUT_ABS"
(cd "$T" && zip -qr "$OUT_ABS" .)
echo "built $OUT"
