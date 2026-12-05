#!/bin/bash
# Merge the released add-on zip with a Mosey module you obtained yourself.
#
#   bash module/assemble.sh <base-module-folder> <addon.zip> [output.zip]
#
# The add-on (from the GitHub release) holds only this project's files: scripts, the patched
# Wi-Fi driver, the bridge. <base-module-folder> supplies Google's and your vendor's files
# (system/, sepolicy.rule, META-INF). The result is a flashable Magisk module. Do not publish it.
set -euo pipefail
BASE=${1:?usage: bash module/assemble.sh <base-module-folder> <addon.zip> [output.zip]}
ADDON=${2:?usage: bash module/assemble.sh <base-module-folder> <addon.zip> [output.zip]}
OUT=${3:-mosey-edge30-v5.0.zip}
for f in system/vendor/bin/mosey_server system/product/priv-app/MoseyApp/base.apk; do
  [ -f "$BASE/$f" ] || { echo "missing in base module: $f"; exit 1; }
done
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cp -R "$BASE/system" "$T/"
[ -d "$BASE/META-INF" ] && cp -R "$BASE/META-INF" "$T/"
[ -f "$BASE/LICENSE" ] && cp "$BASE/LICENSE" "$T/"
[ -f "$BASE/sepolicy.rule" ] && cp "$BASE/sepolicy.rule" "$T/"
unzip -q -o "$ADDON" -d "$T"
mkdir -p "$T/system/vendor/lib/modules"
mv "$T/wonder_mosey.ko" "$T/system/vendor/lib/modules/wonder_mosey.ko"
[ -f "$T/sepolicy.rule" ] || cp module/sepolicy.rule "$T/"
OUT_ABS=$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")
rm -f "$OUT_ABS"
(cd "$T" && zip -qr "$OUT_ABS" .)
echo "built $OUT. It contains third-party binaries: install it, do not publish it."
