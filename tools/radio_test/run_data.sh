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
run() { # label freq ap vdev window(0|1)
  me=$M1; [ $4 = 0 ] && me=$M0
  ip link set wlan0 down; ip link set wlan0 up; c=$($D/chan wlan0 $2)
  if [ -n "$3" ]; then f=08010000$3$me${3}1000aaaa0300000088b5$PAY
  else f=08000000ffffffffffff${me}002500ff94730000aaaa030017f20800$PAY; fi
  echo $4 > $S/montx_data_vdev; dmesg -c >/dev/null
  $D/dlisten wlan0 6 $me > $D/rx.txt & sleep 0.5
  if [ $5 = 1 ]; then echo 1500 > $S/montx_wait; echo "$2 d0000000ffffffffffff${me}002500ff947300007f0017f208100300000000000000" > $S/montx_inject; sleep 0.2; fi
  ok=0; bad=0; for i in 1 2 3 4 5 6 7 8 9 10; do if echo $f > $S/montx_data 2>/dev/null; then ok=$((ok+1)); else bad=$((bad+1)); fi; sleep 0.1; done
  wait; sleep 1
  hw=$(dmesg | grep "data hw completion" | sed 's/.*status //' | sort | uniq -c | awk '{printf "%s:%s ", $2, $1}')
  fw=$(dmesg | grep "data fw completion" | sed 's/.*status //' | sort | uniq -c | awk '{printf "%s:%s ", $2, $1}')
  echo "$1 f=$2 vdev=$4 window=$5 $c | accepted=$ok rejected=$bad | completion hw=[${hw:-none}] fw=[${fw:-none}] | $(cat $D/rx.txt)"
  dmesg | grep -E "CFI failure|Unable to handle|montx: flow pool|wlan.*:E:.*(Tx_desc|roc|ROC)" | sed 's/.*wlan: \[[^]]*\] */    drv: /' | sed -E 's/([0-9a-f]{2}:){5}[0-9a-f]{2}/<mac>/g; s/0x[0-9a-f]+//g' | sort | uniq -c | sort -rn | head -3
  sync
}
for v in 1 0; do for w in 1 0; do
  [ -n "$OWN" ] && run "to-own-AP " $OWNF $OWN $v $w
  [ -n "$A2437" ] && run "to-AP     " 2437 $A2437 $v $w
  [ -n "$A5745" ] && run "to-AP     " 5745 $A5745 $v $w
  run "broadcast " 2437 "" $v $w
  run "broadcast " 5745 "" $v $w
done; done
rm -f $D/rx.txt
