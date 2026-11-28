D=/data/local/tmp/rt
P=/sys/module/wlan/parameters/montx_inject
INIS="/vendor/firmware/wlan/qca_cld/qca6750/WCNSS_qcom_cfg.ini /vendor/etc/wifi/WCNSS_qcom_cfg.ini"
load() { svc wifi disable; sleep 4; ip link set wlan0 down; rmmod wlan; echo "rmmod rc=$?"; sleep 2; insmod $1; echo "insmod rc=$?"; sleep 5; svc wifi enable; sleep 20; }
restore() { $D/monif del mon0 >/dev/null 2>&1; for f in $INIS; do umount $f 2>/dev/null; done; load /vendor/lib/modules/wlan.ko; echo restored; }
trap restore EXIT
n=0
for f in $INIS; do
  [ -f $f ] || continue; n=$((n+1)); c=$D/cfg$n.ini
  awk '/^END/ && !d {print "monitor_mode_concurrency=1"; d=1} {print} END {if (!d) print "monitor_mode_concurrency=1"}' $f > $c
  chmod 644 $c; chcon "$(ls -Z $f | awk '{print $1}')" $c; mount -o bind $c $f
done
load $D/wlan_montx.ko
[ -e $P ] && echo "hook present"
cmd wifi start-scan >/dev/null; sleep 8
cmd wifi list-scan-results > $D/scan.txt
bssid() { awk -v f=$1 '$2==f {print $3" "$1}' $D/scan.txt | sed 's/(.*)//' | sort -nr | head -1 | awk '{print $2}' | tr -d ':'; }
A2437=$(bssid 2437); A5745=$(bssid 5745); rm $D/scan.txt
ME=$(cat /sys/class/net/wlan0/address | tr -d ':')
BODY=7f0017f208100300000000000000
BC=ffffffffffff
AWDL=002500ff9473
batch() { # label freq da sa bssid
  dmesg -c >/dev/null; ok=0; bad=0
  for i in 1 2 3 4 5 6 7 8 9 10; do
    if echo "$2 d0000000$3$4${5}0000$BODY" > $P 2>/dev/null; then ok=$((ok+1)); else bad=$((bad+1)); fi
    sleep 0.7
  done
  sleep 1
  st=$(dmesg | grep "montx: fw completion" | sed "s/.*status //" | sort | uniq -c | awk '{printf "status%s=%s ", $2, $1}')
  echo "  $1: submitted=$ok rejected=$bad fw: ${st:-no completion}"
  dmesg | grep -m2 -iE "no valid peer|CFI failure|montx: inject .* ret -"
}
all() { # freq ap
  [ -n "$2" ] && batch "vendor frame to AP       " $1 $2 $ME $2 || echo "  no AP seen on $1"
  batch "AWDL broadcast, own MAC  " $1 $BC $ME $AWDL
  batch "AWDL broadcast, random MAC" $1 $BC 02a1b2c3d4e5 $AWDL
}
echo "== A: station interface only"
echo "-- 2437"; all 2437 $A2437
echo "-- 5745"; all 5745 $A5745
echo "== B: with mon0 listening"
$D/monif add mon0; ip link set mon0 up; echo "mon0 type=$(cat /sys/class/net/mon0/type)"
for p in "2437 $A2437" "5745 $A5745"; do
  set -- $p
  ip link set mon0 down; ip link set mon0 up
  timeout 40 $D/radiotest mon0 $1 > $D/rx.txt 2>&1 &
  sleep 3; echo "-- $1"; all $1 $2
  wait; grep -E "set_channel|listen|inject" $D/rx.txt
done
