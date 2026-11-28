#!/system/bin/sh
# usage: run_bridge.sh <seconds> send|receive    Everything is undone on exit.
#        <seconds> is how long to wait; a transfer already running then is not cut off.
#        run_bridge.sh recover                   Undo what an interrupted run left behind.
# Wi-Fi is disconnected for the run and restored afterwards (wifi_state.sh).
D=/data/local/tmp/rt; S=/sys/module/wlan/parameters; FREQ=5745; DUR=${1:-60}; MODE=${2:-send}
# a running transfer may go past DUR, but not forever
MAX=$((DUR+1800))
INIS="/vendor/firmware/wlan/qca_cld/qca6750/WCNSS_qcom_cfg.ini /vendor/etc/wifi/WCNSS_qcom_cfg.ini"
WKO=/data/adb/modules/mosey-edge30/system/vendor/lib/modules/wonder_mosey.ko
SVC=com.google.android.mosey/.ExternalSharingService
. $D/wifi_state.sh || exit 1
load() { svc wifi disable; sleep 4; ip link set wlan0 down; rmmod wlan; echo "rmmod wlan rc=$?"; sleep 2; insmod $1; echo "insmod wlan rc=$?"; sleep 5; svc wifi enable; [ "$2" = hold ] && wifi_hold; sleep 20; }
wonder() { # reload the dummy PHY with a given MAC and restart the daemon
  kill $(pidof mosey_server) 2>/dev/null; sleep 2
  kill -9 $(pidof mosey_server) 2>/dev/null   # one that ignored the request
  rmmod wonder_mosey; echo "rmmod wonder rc=$?"
  insmod $WKO $1; echo "insmod wonder rc=$?"; sleep 2
  /vendor/bin/mosey_server > $D/server.log 2>&1 &
  sleep 3; echo "mosey_server pid=$(pidof mosey_server)"
}
# Quick Share's screen process keeps one list entry per bridge session; ending it clears
# them. It restarts when Quick Share is next opened.
close_share_ui() { kill $(pidof com.google.android.gms.ui) 2>/dev/null; }
restore() {
  # let the restore finish. Not trap '': programs started from here would inherit the
  # ignored signals, and mosey_server could then not be stopped.
  trap : INT TERM HUP
  am stop-service -n $SVC >/dev/null 2>&1; am force-stop com.google.android.mosey; pm unstop --user 0 com.google.android.mosey >/dev/null
  close_share_ui
  kill $BR $SSPID $TCPD 2>/dev/null; $D/monif del mon0 >/dev/null 2>&1; sleep 2
  for f in $INIS; do umount $f 2>/dev/null; done
  load /vendor/lib/modules/wlan.ko; wonder ""; wifi_release; rm -f $PIDF; echo restored
}
# one run at a time: two of them would reload the driver under each other
PIDF=$D/run.pid
OTHER=$(cat $PIDF 2>/dev/null)
if [ -n "$OTHER" ] && grep -q run_bridge /proc/$OTHER/cmdline 2>/dev/null; then
  [ "$1" = recover ] || { echo "a run is already active (pid $OTHER); stop it with: touch $D/stop"; exit 1; }
  echo "stopping the active run (pid $OTHER), it restores by itself"
  kill -TERM $OTHER
  n=0; while [ -d /proc/$OTHER ] && [ $n -lt 120 ]; do sleep 2; n=$((n+1)); done
  [ -d /proc/$OTHER ] && { echo "it did not exit"; exit 1; }
  exit 0
fi
echo $$ > $PIDF
wifi_save
trap restore EXIT
trap 'exit 1' INT TERM HUP
# a killed run leaves its helpers behind; the exit trap then does the rest
[ "$1" = recover ] && { pkill -x mosey_bridge; pkill -x ss; pkill -x tcpdump; exit 0; }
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
load $D/wlan_montx.ko hold
cmd wifi set-scan-always-available disabled >/dev/null 2>&1
wifi_hold || { echo "cannot keep wlan0 unconnected, aborting"; exit 1; }
MAC=$(cat /sys/class/net/wlan0/address)
wonder "mac_addr=$MAC"
[ "$(cat /sys/class/net/wonder0/address)" = "$MAC" ] && echo "wonder0 MAC matches wlan0" || echo "wonder0 MAC DIFFERS"
echo Y > $S/montx_offchan; echo 500 > $S/montx_wait; echo Y > $S/montx_quiet
$D/monif add mon0; ip link set mon0 up
echo $FREQ > $S/montx_monchan; echo "set channel rc=$?"
logcat -c
ss -E -t -u -n -e > $D/destroyed.log 2>/dev/null &
SSPID=$!
close_share_ui; sleep 1
am start -n com.google.android.gms/.nearby.sharing.main.MainActivity >/dev/null 2>&1; sleep 4
am start-service -n $SVC -a com.google.android.nearby.SHARING_PROVIDER >/dev/null
sleep 3; if [ $MODE = send ]; then input tap 814 2230; else input tap 265 2230; fi
# the bridge must outlive the loop below; restore kills it
$D/mosey_bridge $((MAX+120)) $FREQ > $D/bridge.log 2>&1 &
BR=$!
# headers only. All interfaces, because mosey0 is replaced during a session
tcpdump -i any -s 128 -U -w $D/tcp8770.pcap 'tcp port 8770' > $D/tcpdump.log 2>&1 &
TCPD=$!
sleep 1; echo "wonder0 ifindex at bridge start=$(cat /sys/class/net/wonder0/ifindex 2>/dev/null)"
ok0=$(cat $S/montx_ok); bad0=$(cat $S/montx_fail)
t=0
echo "health at start: system_server=$(pidof system_server) javaheap_kb=$(heap)"
SS=$(pidof system_server)
START=$(date +%s)
ACTIVE=0
while [ ! -f $D/stop ] && { [ $t -lt $DUR ] || { [ $ACTIVE = 1 ] && [ $t -lt $MAX ]; }; }; do
  w=0
  while [ $w -lt 5 ] && [ ! -f $D/stop ]; do
    sleep 2; w=$((w+1))
    # remembered once seen: the log rotates during a long transfer
    if [ $ACTIVE = 0 ] && logcat -d -v time -s Mosey.A 2>/dev/null | grep -q 'Event received: START_TRANSFER'; then
      ACTIVE=1; echo "transfer started"
    fi
    # stop soon after a transfer: give the last reply a few seconds to go out
    if logcat -d -v time -s Mosey.A 2>/dev/null | grep -qE 'Reporting status: COMPLETE|Event received: END_TRANSFER'; then
      echo "transfer finished, stopping"; sleep 8; touch $D/stop
    fi
    wifi_connected && { echo "ABORT: wlan0 connected during the run"; touch $D/stop; }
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
