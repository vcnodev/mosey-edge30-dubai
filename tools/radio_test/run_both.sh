D=/data/local/tmp/rt; S=/sys/module/wlan/parameters; P=$S/con_mode
load() { svc wifi disable; sleep 4; ip link set wlan0 down; rmmod wlan; echo "rmmod rc=$?"; sleep 2; insmod $1; echo "insmod rc=$?"; sleep 5; svc wifi enable; sleep 15; }
restore() {
  if [ -e /sys/class/net/montx0 ]; then echo 1 > $S/montx_delsta; echo "delsta rc=$?"; sleep 3; fi
  sync; ip link set wlan0 down; echo "leaving monitor mode"; sync; echo 0 > $P; sleep 4; echo "left monitor mode ok"; sync
  load /vendor/lib/modules/wlan.ko; svc wifi enable; echo restored
}
trap restore EXIT
load $D/wlan_montx.ko
cmd wifi start-scan >/dev/null; sleep 8; cmd wifi list-scan-results > $D/scan.txt
bssid() { awk -v f=$1 '$2==f {print $3" "$1}' $D/scan.txt | sed 's/(.*)//' | sort -nr | head -1 | awk '{print $2}' | tr -d ':'; }
A2437=$(bssid 2437); A5745=$(bssid 5745); rm $D/scan.txt
svc wifi disable; sleep 4; ip link set wlan0 down; echo 4 > $P; sleep 3; ip link set wlan0 up
echo 1 > $S/montx_addsta; echo "addsta rc=$?"; echo Y > $S/montx_offchan; sleep 2
ME=$(cat /sys/class/net/montx0/address | tr -d ':'); [ -n "$ME" ] || exit
BODY=7f0017f208100300000000000000; AWDL=002500ff9473
send() { # freq ap : alternate AP unicast and AWDL broadcast for ~10s
  for i in 1 2 3 4 5 6 7 8 9 10; do
    [ -n "$2" ] && echo "$1 d0000000$2$ME${2}0000$BODY" > $S/montx_inject 2>/dev/null && echo u >> $D/sent
    sleep 0.45
    echo "$1 d0000000ffffffffffff02a1b2c3d4e5${AWDL}0000$BODY" > $S/montx_inject 2>/dev/null && echo b >> $D/sent
    sleep 0.45
  done
}
st() { dmesg | grep "montx: fw completion" | sed "s/.*status //" | sort | uniq -c | awk '{printf "status%s=%s ", $2, $1}'; }
for w in 500 50; do
  echo $w > $S/montx_wait
  for p in "2437 $A2437" "5745 $A5745" "5220 "; do
    set -- $p
    ip link set wlan0 down; ip link set wlan0 up; c=$($D/chan wlan0 $1)
    q=$($D/listen wlan0 10)
    dmesg -c >/dev/null; rm -f $D/sent; touch $D/sent
    $D/listen wlan0 11 > $D/rx.txt & sleep 0.3; send $1 $2; wait; sleep 1
    fw=$(st); d=$(cat $D/rx.txt)
    after=$($D/listen wlan0 10)
    echo "wait=${w}ms freq=$1 $c"
    echo "  listen only, before: $q"
    echo "  listen while sending: $d | submitted: ap=$(grep -c u $D/sent) broadcast=$(grep -c b $D/sent) | firmware: $fw"
    echo "  listen only, after:  $after"
    sync
  done
done
rm -f $D/sent $D/rx.txt
