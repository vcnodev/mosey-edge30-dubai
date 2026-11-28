#!/system/bin/sh
D=/data/local/tmp
P=/sys/module/wlan/parameters/con_mode
restore() {
  ip link set wlan0 down; echo 0 > $P; sleep 3
  svc wifi disable; sleep 3; ip link set wlan0 down
  rmmod wlan; echo "rmmod patched rc=$?"; sleep 2
  insmod /vendor/lib/modules/wlan.ko; echo "insmod vendor rc=$?"; sleep 5
  svc wifi enable; echo restored
}
svc wifi disable; sleep 4; ip link set wlan0 down
rmmod wlan; echo "rmmod vendor rc=$?"; sleep 2
insmod $D/wlan_montx.ko; echo "insmod patched rc=$?"; sleep 5
svc wifi enable; sleep 8; svc wifi disable; sleep 4
trap restore EXIT
ip link set wlan0 down; echo 4 > $P; sleep 3; ip link set wlan0 up; echo "up rc=$?"
echo "con_mode=$(cat $P) type=$(cat /sys/class/net/wlan0/type) carrier=$(cat /sys/class/net/wlan0/carrier)"
for f in 2437 2412 2462 5745; do timeout 20 $D/radiotest_own wlan0 $f; sync; done
echo "tx_dropped=$(cat /sys/class/net/wlan0/statistics/tx_dropped)"
for k in "vdev [0-9]* fc" "to firmware" "no PE session" "fw completion"; do echo "$k: $(dmesg | grep -c "montx: .*$k")"; done
dmesg | grep "montx: fw completion" | sed "s/.*desc [0-9]* //" | sort | uniq -c
dmesg | grep -E "montx: (to firmware|no PE)" | head -4
dmesg | grep -E "Could not send|mgmt tx failed|CFI failure" | head -5
