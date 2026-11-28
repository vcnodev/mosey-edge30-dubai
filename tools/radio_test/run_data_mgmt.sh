D=/data/local/tmp/rt; S=/sys/module/wlan/parameters; P=$S/con_mode
load() { svc wifi disable; sleep 4; ip link set wlan0 down; rmmod wlan; echo "rmmod rc=$?"; sleep 2; insmod $1; echo "insmod rc=$?"; sleep 5; svc wifi enable; sleep 15; }
restore() {
  echo 0 > $S/montx_dp_log
  if [ -e /sys/class/net/montx0 ]; then echo 1 > $S/montx_delsta; sleep 3; fi
  ip link set wlan0 down; echo 0 > $P; sleep 4; echo "left monitor mode ok"; load /vendor/lib/modules/wlan.ko; svc wifi enable; echo restored
}
# the network the phone is currently on (the owner's access point); addresses are not printed
st=$(cmd wifi status)
OWN=$(echo "$st" | grep -m1 -oE 'BSSID: [0-9a-f:]{17}' | awk '{print $2}' | tr -d ':')
OWNF=$(echo "$st" | grep -m1 -oE 'Frequency: [0-9]+' | awk '{print $2}')
trap restore EXIT
load $D/wlan_montx.ko
cmd wifi start-scan >/dev/null; sleep 8; cmd wifi list-scan-results > $D/scan.txt
bssid() { awk -v f=$1 '$2==f {print $3" "$1}' $D/scan.txt | sed 's/(.*)//' | sort -nr | head -1 | awk '{print $2}' | tr -d ':'; }
A2437=$(bssid 2437); A5745=$(bssid 5745); rm $D/scan.txt
svc wifi disable; sleep 4; ip link set wlan0 down; echo 4 > $P; sleep 3; ip link set wlan0 up
echo 1 > $S/montx_addsta; echo "addsta rc=$?"; echo Y > $S/montx_offchan; echo 1 > $S/montx_dp_log; sleep 2
M0=$(cat /sys/class/net/wlan0/address | tr -d ':'); M1=$(cat /sys/class/net/montx0/address | tr -d ':'); [ -n "$M1" ] || exit
PAY=6d6f6e74782d646174612d74657374
run() { # label freq ap fc
  if [ -n "$3" ]; then f=${4}010000$3$M1${3}1000aaaa0300000088b5$PAY
  else f=${4}000000ffffffffffff${M1}002500ff94730000aaaa030017f20800$PAY; fi
  ip link set wlan0 down; ip link set wlan0 up; c=$($D/chan wlan0 $2); echo 500 > $S/montx_wait; dmesg -c >/dev/null
  $D/dlisten wlan0 9 $M1 > $D/rx.txt & sleep 0.5
  ok=0; bad=0; for i in 1 2 3 4 5 6 7 8 9 10; do if echo "$2 $f" > $S/montx_inject 2>/dev/null; then ok=$((ok+1)); else bad=$((bad+1)); fi; sleep 0.65; done
  wait; sleep 1
  st=$(dmesg | grep "montx: fw completion" | sed 's/.*status //' | sort | uniq -c | awk '{printf "status%s=%s ", $2, $1}')
  echo "$1 f=$2 fc=0x$4 $c | submitted=$ok rejected=$bad | firmware: ${st:-no completion} | $(cat $D/rx.txt)"
  dmesg | grep -E "CFI failure|Unable to handle|wlan.*:E:" | sed 's/.*wlan: \[[^]]*\] */    drv: /' | sed -E 's/([0-9a-f]{2}:){5}[0-9a-f]{2}/<mac>/g; s/0x[0-9a-f]+//g' | sort | uniq -c | sort -rn | head -2
  sync
}
for fc in d0 08; do
  [ $fc = d0 ] && echo "-- control: same frames marked as management (action)" || echo "-- data frames"
  [ -n "$OWN" ] && run "to-own-AP " $OWNF $OWN $fc
  [ -n "$A2437" ] && run "to-AP     " 2437 $A2437 $fc
  [ -n "$A5745" ] && run "to-AP     " 5745 $A5745 $fc
  run "broadcast " 2437 "" $fc
  run "broadcast " 5745 "" $fc
done
rm -f $D/rx.txt
