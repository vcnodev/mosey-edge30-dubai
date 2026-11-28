set -e
git config --global --add safe.directory '*'
[ -d /w/src ] || git clone -q --no-local /repo /w/src 2>&1 || git clone -q /repo /w/src
cd /w/src; git status --short | head -5; git log --oneline -1
mkdir -p /w/out; cp /proj/device/device.config /w/out/.config
M="make O=/w/out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- LLVM=1 LLVM_IAS=1"
$M olddefconfig >/w/olddef.log 2>&1 || { tail -20 /w/olddef.log; exit 1; }
echo "--- config differences from device"
diff <(grep -E '^CONFIG_' /proj/device/device.config | sort) <(grep -E '^CONFIG_' /w/out/.config | sort) || true
$M -j10 modules_prepare >/w/prep.log 2>&1 || { tail -30 /w/prep.log; exit 1; }
$M -s kernelrelease
