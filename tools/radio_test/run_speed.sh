D=/data/local/tmp/rt; S=/sys/module/wlan/parameters; P=$S/con_mode
load() { svc wifi disable; sleep 4; ip link set wlan0 down; rmmod wlan; echo "rmmod rc=$?"; sleep 2; insmod $1; echo "insmod rc=$?"; sleep 5; svc wifi enable; sleep 15; }
restore() {
  if [ -e /sys/class/net/montx0 ]; then echo 1 > $S/montx_delsta; sleep 3; fi
  ip link set wlan0 down; echo 0 > $P; sleep 4; echo "left monitor mode ok"; load /vendor/lib/modules/wlan.ko; svc wifi enable; echo restored
}
st=$(cmd wifi status)
OWN=$(echo "$st" | grep -m1 -oE 'BSSID: [0-9a-f:]{17}' | awk '{print $2}' | tr -d ':')
OWNF=$(echo "$st" | grep -m1 -oE 'Frequency: [0-9]+' | awk '{print $2}')
[ -n "$OWN" ] && [ -n "$OWNF" ] || { echo "not connected to own AP, aborting"; echo restored; exit; }
echo "target: own access point, $OWNF MHz"
trap restore EXIT
load $D/wlan_montx.ko
svc wifi disable; sleep 4; ip link set wlan0 down; echo 4 > $P; sleep 3; ip link set wlan0 up
echo 1 > $S/montx_addsta; echo "addsta rc=$?"; echo Y > $S/montx_offchan; echo Y > $S/montx_quiet; sleep 2
M1=$(cat /sys/class/net/montx0/address | tr -d ':'); [ -n "$M1" ] || exit
one() { # size window wait_ms
  echo $3 > $S/montx_wait; ip link set wlan0 down; ip link set wlan0 up; $D/chan wlan0 $OWNF >/dev/null
  $D/dlisten wlan0 12 $M1 > $D/rx.txt & sleep 0.5
  echo "wait=${3}ms $($D/speedtx $OWNF $OWN $M1 $1 $2 8)"
  wait; echo "    air: $(cat $D/rx.txt | grep -oE 'ack=[0-9]+')"
  sync; sleep 2
}
for w in 500 20; do one 100 1 $w; one 1400 1 $w; one 1400 4 $w; one 1400 16 $w; done
one 1500 16 500
dmesg | grep -E "CFI failure|Unable to handle" | head -3
rm -f $D/rx.txt
