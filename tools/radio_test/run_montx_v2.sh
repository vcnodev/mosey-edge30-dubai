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
cmd wifi start-scan >/dev/null; sleep 6
cmd wifi list-scan-results > $D/scan.txt
bssid() { awk -v f=$1 '$2==f {print $3" "$1}' $D/scan.txt | sed 's/(.*)//' | sort -nr | head -1 | awk '{print $2}'; }
A6=$(bssid 2437); A149=$(bssid 5745); rm $D/scan.txt
svc wifi disable; sleep 4; ip link set wlan0 down
rmmod wlan; echo "rmmod vendor rc=$?"; sleep 2
insmod $D/wlan_montx.ko; echo "insmod patched rc=$?"; sleep 5
svc wifi enable; sleep 8; svc wifi disable; sleep 4
trap restore EXIT
ip link set wlan0 down; echo 4 > $P; sleep 3; ip link set wlan0 up; echo "up rc=$?"
echo "con_mode=$(cat $P) type=$(cat /sys/class/net/wlan0/type) carrier=$(cat /sys/class/net/wlan0/carrier)"
result() { echo "  firmware status counts:"; dmesg | grep "montx: fw completion" | sed "s/.*desc [0-9]* //" | sort | uniq -c; dmesg | grep -m1 "montx: session freq" | sed "s/.*montx: /  /"; dmesg | grep -m2 -E "montx: no PE|Could not send|CFI failure"; dmesg -c >/dev/null; }
dmesg -c >/dev/null
for p in "2437 $A6" "5745 $A149"; do
  set -- $p
  echo "== probe request $1"; timeout 20 $D/radiotest_v2 wlan0 $1; result
  [ -n "$2" ] && { echo "== action to AP $1"; timeout 20 $D/radiotest_v2 wlan0 $1 $2; result; }
done
