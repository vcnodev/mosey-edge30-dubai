#!/system/bin/sh
# usage: run_bridge.sh <seconds>   Everything is undone on exit.
D=/data/local/tmp/rt; S=/sys/module/wlan/parameters; FREQ=5745; DUR=${1:-60}; MODE=${2:-send}
INIS="/vendor/firmware/wlan/qca_cld/qca6750/WCNSS_qcom_cfg.ini /vendor/etc/wifi/WCNSS_qcom_cfg.ini"
WKO=/data/adb/modules/mosey-edge30/system/vendor/lib/modules/wonder_mosey.ko
SVC=com.google.android.mosey/.ExternalSharingService
load() { svc wifi disable; sleep 4; ip link set wlan0 down; rmmod wlan; echo "rmmod wlan rc=$?"; sleep 2; insmod $1; echo "insmod wlan rc=$?"; sleep 5; svc wifi enable; sleep 20; }
wonder() { # reload the dummy PHY with a given MAC and restart the daemon
  kill $(pidof mosey_server) 2>/dev/null; sleep 2
  rmmod wonder_mosey; echo "rmmod wonder rc=$?"
  insmod $WKO $1; echo "insmod wonder rc=$?"; sleep 2
  /vendor/bin/mosey_server > $D/server.log 2>&1 &
  sleep 3; echo "mosey_server pid=$(pidof mosey_server)"
}
restore() {
  am stop-service -n $SVC >/dev/null 2>&1; am force-stop com.google.android.mosey; pm unstop --user 0 com.google.android.mosey >/dev/null
  kill $BR $SSPID 2>/dev/null; $D/monif del mon0 >/dev/null 2>&1; sleep 2
  for f in $INIS; do umount $f 2>/dev/null; done
  cmd wifi set-scan-always-available enabled >/dev/null 2>&1
  load /vendor/lib/modules/wlan.ko; wonder ""; svc wifi enable; echo restored
}
trap restore EXIT
# health of system_server, which ran out of heap after one long session
heap() { dumpsys -t 5 meminfo system_server 2>/dev/null | awk '/Java Heap:/ {print $3; exit}'; }
flood() { logcat -b all -d 2>/dev/null | grep -c 'SkDestroyListener.*ENOBUFS'; }
rm -f $D/stop $D/session.log $D/destroyed.log
n=0
for f in $INIS; do
  [ -f $f ] || continue; n=$((n+1)); c=$D/cfg$n.ini
  awk '/^END/ && !d {print "monitor_mode_concurrency=1"; d=1} {print} END {if (!d) print "monitor_mode_concurrency=1"}' $f > $c
  chmod 644 $c; chcon "$(ls -Z $f | awk '{print $1}')" $c; mount -o bind $c $f
done
am force-stop com.google.android.mosey; pm unstop --user 0 com.google.android.mosey >/dev/null
load $D/wlan_montx.ko
cmd wifi set-scan-always-available disabled >/dev/null 2>&1
[ "$(ip -4 -o addr show wlan0 | wc -l)" = 0 ] || { echo "wlan0 is connected; auto-connect must be off. aborting"; exit 1; }
MAC=$(cat /sys/class/net/wlan0/address)
wonder "mac_addr=$MAC"
[ "$(cat /sys/class/net/wonder0/address)" = "$MAC" ] && echo "wonder0 MAC matches wlan0" || echo "wonder0 MAC DIFFERS"
echo Y > $S/montx_offchan; echo 500 > $S/montx_wait; echo Y > $S/montx_quiet
$D/monif add mon0; ip link set mon0 up
echo $FREQ > $S/montx_monchan; echo "set channel rc=$?"
logcat -c
ss -E -t -u -n -e > $D/destroyed.log 2>/dev/null &
SSPID=$!
am start -n com.google.android.gms/.nearby.sharing.main.MainActivity >/dev/null 2>&1; sleep 4
am start-service -n $SVC -a com.google.android.nearby.SHARING_PROVIDER >/dev/null
sleep 3; if [ $MODE = send ]; then input tap 814 2230; else input tap 265 2230; fi
# the bridge must outlive the loop below; restore kills it
$D/mosey_bridge $((DUR+120)) $FREQ > $D/bridge.log 2>&1 &
BR=$!
( sleep 8; $D/wcap mosey0 $((DUR-10)) $D/mosey0.pcap 101 > $D/wcap.log 2>&1 ) &
sleep 1; echo "wonder0 ifindex at bridge start=$(cat /sys/class/net/wonder0/ifindex 2>/dev/null)"
ok0=$(cat $S/montx_ok); bad0=$(cat $S/montx_fail)
t=0
echo "health at start: system_server=$(pidof system_server) javaheap_kb=$(heap)"
SS=$(pidof system_server)
START=$(date +%s)
while [ $t -lt $DUR ] && [ ! -f $D/stop ]; do
  w=0
  while [ $w -lt 5 ] && [ ! -f $D/stop ]; do
    sleep 2; w=$((w+1))
    # stop soon after a transfer: give the last reply a few seconds to go out
    if logcat -d -v time -s Mosey.A 2>/dev/null | grep -qE 'Reporting status: COMPLETE|Event received: END_TRANSFER'; then
      echo "transfer finished, stopping"; sleep 8; touch $D/stop
    fi
    hh=$(heap)
    if [ "${hh:-0}" -gt 250000 ]; then echo "ABORT: system_server heap $hh"; touch $D/stop; fi
  done
  t=$(( $(date +%s) - START ))
  h=$(heap); f=$(flood)
  echo "health t=${t}s javaheap_kb=$h enobufs=$f closed_sockets=$(wc -l < $D/destroyed.log) system_server=$(pidof system_server)"
  [ "${h:-0}" -gt 250000 ] && { echo "ABORT: system_server heap"; touch $D/stop; }
  [ "${f:-0}" -gt 200 ] && { echo "ABORT: SkDestroyListener flood"; touch $D/stop; }
  [ "$(pidof system_server)" != "$SS" ] && { echo "ABORT: system_server restarted"; touch $D/stop; }
  am start-service -n $SVC -a com.google.android.nearby.SHARING_PROVIDER >/dev/null 2>&1
  echo "--- t=${t}s wifi=$(cmd wifi status | head -1) ip=$(ip -4 -o addr show wlan0 | wc -l)"
  grep "^tx " $D/bridge.log | tail -1
  echo "wonder0 ifindex=$(cat /sys/class/net/wonder0/ifindex) tx_packets=$(cat /sys/class/net/wonder0/statistics/tx_packets) state=$(cat /sys/class/net/wonder0/operstate)"
  dumpsys com.google.pixel.moseyservice.IMoseyService/default | grep -vE "^ *(Elected|Last|Next|Current|Score)" | head -12
  echo "firmware: ok=$(( $(cat $S/montx_ok) - ok0 )) failed=$(( $(cat $S/montx_fail) - bad0 )) delivered_to_wonder0=$(cat $S/montx_rx_delivered)"
  screencap -p $D/shot_$t.png
  logcat -d -v time | grep -E "Mosey.A.*(NSD service (found|lost)|discover target|Resolved|Discovered|Reporting target|Exception|Ask|Upload|[Tt]ransfer|[Ss]end|[Aa]dvertis|[Ww]akeup|[Rr]eceive|Server|server)" | sed "s/.*Mosey.A *([ 0-9]*): //" | cut -c1-150 | tail -6
  sync
done
logcat -d -v threadtime > $D/session.log 2>/dev/null
ip -o -6 addr show mosey0 2>/dev/null | head -1; cat /sys/class/net/mosey0/statistics/rx_packets /sys/class/net/mosey0/statistics/tx_packets 2>/dev/null | tr '\n' ' '; echo " <- mosey0 rx tx"
grep -c recreated $D/bridge.log; grep -iE "panic|error" $D/server.log | head -4
