set -e
cd /w/src
cp /proj/device/Module.symvers /w/out/Module.symvers
M="make O=/w/out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- LLVM=1 LLVM_IAS=1"
$M -j8 M=drivers/staging/qcacld-3.0 KCFLAGS="-Wno-error -Wno-implicit-enum-enum-cast" modules >/w/wlan.log 2>&1 || { grep -m15 -iE "error|No such|No rule" /w/wlan.log; tail -15 /w/wlan.log; exit 1; }
grep -c "WARNING" /w/wlan.log || true; grep -m8 WARNING /w/wlan.log || true
KO=$(find /w/out /w/src/drivers/staging/qcacld-3.0 -name wlan.ko | head -1); echo $KO
mkdir -p /proj/driver/wlan_tx/out; cp $KO /proj/driver/wlan_tx/out/${1:-wlan}.unstripped.ko
llvm-strip --strip-debug -o /proj/driver/wlan_tx/out/${1:-wlan}.ko $KO
ls -l /proj/driver/wlan_tx/out; modinfo -F vermagic /proj/driver/wlan_tx/out/${1:-wlan}.ko
