D=/data/local/tmp/rt; S=/sys/module/wlan/parameters; P=$S/con_mode
load() { svc wifi disable; sleep 4; ip link set wlan0 down; rmmod wlan; echo "rmmod rc=$?"; sleep 2; insmod $1; echo "insmod rc=$?"; sleep 5; svc wifi enable; sleep 15; }
restore() { ip link set wlan0 down; echo 0 > $P; sleep 3; load /vendor/lib/modules/wlan.ko; echo restored; }
trap restore EXIT
load $D/wlan_montx.ko
cmd wifi start-scan >/dev/null; sleep 8; cmd wifi list-scan-results > $D/scan.txt
bssid() { awk -v f=$1 '$2==f {print $3" "$1}' $D/scan.txt | sed 's/(.*)//' | sort -nr | head -1 | awk '{print $2}' | tr -d ':'; }
A2437=$(bssid 2437); A5745=$(bssid 5745); rm $D/scan.txt
svc wifi disable; sleep 4; ip link set wlan0 down; echo 4 > $P; sleep 3; ip link set wlan0 up
echo "con_mode=$(cat $P)"; $D/radiotest wlan0 2437 | grep -oE 'set_channel=[-0-9]+'
dmesg -c >/dev/null; sync
echo 1 > $S/montx_addsta; echo "addsta rc=$?"; sleep 2; sync
dmesg | grep -E "montx: addsta|CFI|Unable to handle" | sed 's/.*montx: /  /'
dmesg | grep -iE "wlan.*:E:" | sed 's/.*wlan: \[[^]]*\] */  drv: /' | sort | uniq -c | head -8
ip -o link | grep -oE "montx0[^:]*:" ; ME=$(cat /sys/class/net/montx0/address 2>/dev/null | tr -d ':'); [ -n "$ME" ] || exit
BODY=7f0017f208100300000000000000; AWDL=002500ff9473
batch() { dmesg -c >/dev/null; ok=0; bad=0
  for i in 1 2 3 4 5 6 7 8 9 10; do if echo "$2 d0000000$3$4${5}0000$BODY" > $S/montx_inject 2>/dev/null; then ok=$((ok+1)); else bad=$((bad+1)); fi; sleep 0.7; done
  sleep 1; st=$(dmesg | grep "montx: fw completion" | sed "s/.*status //" | sort | uniq -c | awk '{printf "status%s=%s ", $2, $1}')
  echo "  $1: submitted=$ok rejected=$bad fw: ${st:-no completion}"
  dmesg | grep -E "montx: inject|wlan.*:E:|CFI" | sed 's/.*wlan: \[[^]]*\] */    drv: /; s/.*montx: /    /' | sed 's/0x[0-9a-f]*//g' | sort | uniq -c | sort -rn | head -4; sync; }
for p in "2437 $A2437" "5745 $A5745"; do
  set -- $p
  for oc in Y N; do
    echo $oc > $S/montx_offchan
    ip link set wlan0 down; ip link set wlan0 up
    timeout 40 $D/radiotest wlan0 $1 > $D/rx.txt 2>&1 &
    sleep 6; echo "-- freq=$1 offchan=$oc"
    [ -n "$2" ] && batch "vendor frame to AP " $1 $2 $ME $2
    batch "AWDL broadcast     " $1 ffffffffffff 02a1b2c3d4e5 $AWDL
    wait; echo "  monitor during sends: $(grep -E 'set_channel|listen|inject' $D/rx.txt | grep -oE 'set_channel=[-0-9]+|frames=[0-9]+|awdl=[0-9]+' | tr '\n' ' ')"; sync
  done
done
