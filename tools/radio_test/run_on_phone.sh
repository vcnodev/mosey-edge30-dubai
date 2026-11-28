#!/system/bin/sh
# usage: run_on_phone.sh <freq>...   Switches wlan0 to monitor mode, then restores.
D=/data/local/tmp
P=/sys/module/wlan/parameters/con_mode
restore() {
  ip link set wlan0 down
  echo 0 > $P
  sleep 3
  ip link set wlan0 up
  svc wifi enable
  echo "restored con_mode=$(cat $P)"
}
trap restore EXIT
svc wifi disable; sleep 4
ip link set wlan0 down
echo 4 > $P; echo "write con_mode=4 rc=$?"
sleep 3
ip link set wlan0 up; echo "link up rc=$?"
echo "con_mode=$(cat $P) type=$(cat /sys/class/net/wlan0/type) (803 = monitor)"
for f in "$@"; do timeout 20 $D/radiotest wlan0 $f; done
dmesg | grep -iE "monitor|con_mode|wlan.*(err|fail)" | tail -25
