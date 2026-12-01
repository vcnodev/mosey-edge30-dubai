#!/system/bin/sh
# usage: run_bridge.sh <seconds> send|receive|manual|auto    Everything is undone on exit.
#        manual: do not tap a Quick Share tab, the user picks Send or Receive.
#        auto:   used by watcher.sh. Quick Share is already open and is not relaunched; the
#                session outlives a transfer and ends when $WORK/leave appears.
#        <seconds> is how long to wait; a transfer already running then is not cut off.
#        run_bridge.sh recover                   Undo what an interrupted run left behind.
# Wi-Fi is disconnected for the run and restored afterwards (wifi_state.sh).
#
# Programs and the patched driver are read from this script's folder. Logs and state go to
# $WORK (default: the same folder). Screenshots, captures and system logs are kept only if
# $WORK/debug exists: they contain personal data.
B=$(cd "$(dirname "$0")" && pwd); D=${WORK:-$B}
S=/sys/module/wlan/parameters; FREQ=5745; DUR=${1:-60}; MODE=${2:-send}
mkdir -p $D
DEBUG=; [ -f $D/debug ] && DEBUG=1
# a running transfer may go past DUR, but not forever
MAX=$((DUR+1800))
INIS="/vendor/firmware/wlan/qca_cld/qca6750/WCNSS_qcom_cfg.ini /vendor/etc/wifi/WCNSS_qcom_cfg.ini"
WKO=/data/adb/modules/mosey-edge30/system/vendor/lib/modules/wonder_mosey.ko
SVC=com.google.android.mosey/.ExternalSharingService
. $B/wifi_state.sh || exit 1
. $B/qs.sh || exit 1
# the only feedback there is without a computer. Posted as the shell user (2000).
notify() { echo "notify: $1"; su 2000 -c "cmd notification post -t 'AirDrop bridge' airdrop_bridge '$1'" >/dev/null 2>&1; }
# Swap the Wi-Fi driver: load <module> [hold]. Each step waits for the thing it needs; the
# two short settles give the driver time to finish work it does not report.
load() {
  cmd wifi set-scan-always-available disabled >/dev/null 2>&1
  svc wifi disable
  await 15 wifi_off || echo "wifi did not report off"
  sleep 1
  ip link set wlan0 down 2>/dev/null
  rmmod wlan; echo "rmmod wlan rc=$?"
  insmod $1; r=$?; echo "insmod wlan rc=$r"
  await 10 '[ -e /dev/wlan ]'
  svc wifi enable
  [ "$2" = hold ] && [ $r = 0 ] && wifi_hold
  await 20 wifi_up || { echo "wlan0 did not come up"; r=1; }
  sleep 2
  return $r
}
wonder() { # reload the dummy PHY with a given MAC and restart the daemon
  kill $(pidof mosey_server) 2>/dev/null
  await 2 '! pidof mosey_server' || kill -9 $(pidof mosey_server) 2>/dev/null   # ignored the request
  await 2 '! pidof mosey_server'
  rmmod wonder_mosey; echo "rmmod wonder rc=$?"
  insmod $WKO $1; echo "insmod wonder rc=$?"
  await 5 '[ -e /sys/class/net/wonder0 ]'
  /vendor/bin/mosey_server > $D/server.log 2>&1 &
  sleep 0.5
  await 5 'service check com.google.pixel.moseyservice.IMoseyService/default | grep -q ": found"'
  echo "mosey_server pid=$(pidof mosey_server)"
}
# Quick Share's screen process keeps one list entry per bridge session; ending it clears
# them. It restarts when Quick Share is next opened.
close_share_ui() { kill $(pidof com.google.android.gms.ui) 2>/dev/null; }
restore() {
  # let the restore finish. Not trap '': programs started from here would inherit the
  # ignored signals, and mosey_server could then not be stopped.
  trap : INT TERM HUP
  R0=$(now)
  touch $D/ending
  am stop-service -n $SVC >/dev/null 2>&1; am force-stop com.google.android.mosey; pm unstop --user 0 com.google.android.mosey >/dev/null
  # in auto mode the user may still be looking at the result
  { [ $MODE = auto ] && in_quick_share; } || close_share_ui
  kill $BR $SSPID $TCPD 2>/dev/null
  await 2 '! pidof mosey_bridge'
  $B/monif del mon0 >/dev/null 2>&1
  await 3 '[ ! -e /sys/class/net/mon0 ]'
  for f in $INIS; do umount $f 2>/dev/null; done
  load /vendor/lib/modules/wlan.ko; stock=$?; wonder ""; wifi_release; screen_release; rm -f $PIDF
  if [ -n "$QUIET" ]; then :
  elif [ $stock = 0 ]; then notify "${REASON:-Stopped}. Wi-Fi restored."
  else notify "The normal Wi-Fi driver did not load. Reboot the phone."; fi
  rm -f $D/ending $D/leave
  echo "restored in $(since $R0) s"
  echo restored
}
# seconds since boot, and seconds elapsed since such a value
now() { cut -d' ' -f1 /proc/uptime; }
since() { echo "$(now) $1" | awk '{printf "%.1f", $1 - $2}'; }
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
# a driver built for another kernel can crash the phone: refuse before touching anything
if [ "$1" != recover ] && [ -f $B/kernel.txt ] && [ "$(cat /proc/version)" != "$(cat $B/kernel.txt)" ]; then
  notify "Not started: this build is for a different kernel. Rebuild the Wi-Fi driver."
  exit 1
fi
echo $$ > $PIDF
wifi_save
trap restore EXIT
trap 'exit 1' INT TERM HUP
# a killed run leaves its helpers behind; the exit trap then does the rest
[ "$1" = recover ] && { pkill -x mosey_bridge; pkill -x ss; pkill -x tcpdump; REASON=Recovered; exit 0; }
T0=$(now)
notify "Starting. Wi-Fi will disconnect; wait for the Ready message."
REASON="Could not start"
screen_hold
# health of system_server, which ran out of heap after one long session
heap() { dumpsys -t 5 meminfo system_server 2>/dev/null | awk '/Java Heap:/ {print $3; exit}'; }
flood() { logcat -b all -d 2>/dev/null | grep -c 'SkDestroyListener.*ENOBUFS'; }
rm -f $D/stop $D/leave $D/ending $D/session.log $D/destroyed.log $D/tcp8770.pcap $D/shot_*.png
n=0
for f in $INIS; do
  [ -f $f ] || continue; n=$((n+1)); c=$D/cfg$n.ini
  awk '/^END/ && !d {print "monitor_mode_concurrency=1"; d=1} {print} END {if (!d) print "monitor_mode_concurrency=1"}' $f > $c
  chmod 644 $c; chcon "$(ls -Z $f | awk '{print $1}')" $c; mount -o bind $c $f
done
am force-stop com.google.android.mosey; pm unstop --user 0 com.google.android.mosey >/dev/null
load $B/wlan_montx.ko hold || { REASON="The patched Wi-Fi driver did not load"; exit 1; }
wifi_hold || { echo "cannot keep wlan0 unconnected, aborting"; REASON="Could not disconnect Wi-Fi"; exit 1; }
MAC=$(cat /sys/class/net/wlan0/address)
wonder "mac_addr=$MAC"
[ "$(cat /sys/class/net/wonder0/address)" = "$MAC" ] && echo "wonder0 MAC matches wlan0" || echo "wonder0 MAC DIFFERS"
echo Y > $S/montx_offchan; echo 500 > $S/montx_wait; echo Y > $S/montx_quiet
await 5 "$B/monif add mon0" || { REASON="Could not create the monitor interface"; exit 1; }
ip link set mon0 up
await 5 "echo $FREQ > $S/montx_monchan" || { REASON="Could not set the radio channel"; exit 1; }
echo "set channel ok"
logcat -c
if [ $DEBUG ]; then ss -E -t -u -n -e > $D/destroyed.log 2>/dev/null & SSPID=$!; fi
if [ $MODE != auto ]; then
  close_share_ui; sleep 1
  am start -n com.google.android.gms/.nearby.sharing.main.MainActivity >/dev/null 2>&1; sleep 4
fi
am start-service -n $SVC -a com.google.android.nearby.SHARING_PROVIDER >/dev/null
case $MODE in send) sleep 3; input tap 814 2230 ;; receive) sleep 3; input tap 265 2230 ;; esac
# the bridge must outlive the loop below; restore kills it
$B/mosey_bridge $((MAX+120)) $FREQ > $D/bridge.log 2>&1 &
BR=$!
# headers only. All interfaces, because mosey0 is replaced during a session
if [ $DEBUG ]; then tcpdump -i any -s 128 -U -w $D/tcp8770.pcap 'tcp port 8770' > $D/tcpdump.log 2>&1 & TCPD=$!; fi
echo "ready in $(since $T0) s"
echo "wonder0 ifindex at bridge start=$(cat /sys/class/net/wonder0/ifindex 2>/dev/null)"
ok0=$(cat $S/montx_ok); bad0=$(cat $S/montx_fail)
t=0
echo "health at start: system_server=$(pidof system_server) javaheap_kb=$(heap)"
SS=$(pidof system_server)
START=$(date +%s)
ACTIVE=0
REASON=
SEEN=
if [ $MODE = auto ]; then notify "Ready for Apple devices. Wi-Fi returns when you leave Quick Share."
else notify "Ready. In Quick Share choose Send or Receive."; fi
while [ ! -f $D/stop ] && { [ $t -lt $DUR ] || { [ $ACTIVE = 1 ] && [ $t -lt $MAX ]; }; }; do
  w=0
  while [ $w -lt 5 ] && [ ! -f $D/stop ]; do
    sleep 2; w=$((w+1))
    # act on each new start or end once; the log rotates during a long transfer
    last=$(logcat -d -v time -s Mosey.A 2>/dev/null | grep -E 'Event received: (START|END)_TRANSFER|Reporting status: COMPLETE' | tail -1)
    if [ -n "$last" ] && [ "$last" != "$SEEN" ]; then
      SEEN=$last
      case "$last" in
        *START_TRANSFER*) ACTIVE=1; echo "transfer started" ;;
        *)
          ACTIVE=0
          if [ $MODE = auto ]; then
            echo "transfer finished"; START=$(date +%s)   # the waiting time starts again
          else
            # stop soon: give the last reply a few seconds to go out
            echo "transfer finished, stopping"; REASON="Transfer ended"; sleep 8; touch $D/stop
          fi ;;
      esac
    fi
    if [ -f $D/leave ] && [ $ACTIVE = 0 ]; then REASON="Left Quick Share"; touch $D/stop; fi
    wifi_connected && { echo "ABORT: wlan0 connected during the run"; REASON="Stopped: Wi-Fi connected"; touch $D/stop; }
    hh=$(heap)
    if [ "${hh:-0}" -gt 250000 ]; then echo "ABORT: system_server heap $hh"; REASON="Stopped for safety: memory"; touch $D/stop; fi
  done
  t=$(( $(date +%s) - START ))
  h=$(heap); f=$(flood)
  echo "health t=${t}s javaheap_kb=$h enobufs=$f system_server=$(pidof system_server)"
  [ "${h:-0}" -gt 250000 ] && { echo "ABORT: system_server heap"; REASON="Stopped for safety: memory"; touch $D/stop; }
  [ "${f:-0}" -gt 200 ] && { echo "ABORT: SkDestroyListener flood"; REASON="Stopped for safety: system flood"; touch $D/stop; }
  [ "$(pidof system_server)" != "$SS" ] && { echo "ABORT: system_server restarted"; REASON="Stopped: Android restarted"; touch $D/stop; }
  am start-service -n $SVC -a com.google.android.nearby.SHARING_PROVIDER >/dev/null 2>&1
  [ $DEBUG ] && [ -f $D/destroyed.log ] && echo "closed_sockets=$(wc -l < $D/destroyed.log)"
  echo "--- t=${t}s ip=$(ip -4 -o addr show wlan0 | wc -l)"
  grep "^tx " $D/bridge.log | tail -1
  echo "wonder0 ifindex=$(cat /sys/class/net/wonder0/ifindex) tx_packets=$(cat /sys/class/net/wonder0/statistics/tx_packets) state=$(cat /sys/class/net/wonder0/operstate)"
  echo "firmware: ok=$(( $(cat $S/montx_ok) - ok0 )) failed=$(( $(cat $S/montx_fail) - bad0 )) delivered_to_wonder0=$(cat $S/montx_rx_delivered)"
  if [ $DEBUG ]; then   # these name nearby devices
    dumpsys com.google.pixel.moseyservice.IMoseyService/default | grep -vE "^ *(Elected|Last|Next|Current|Score)" | head -12
    screencap -p $D/shot_$t.png
    logcat -d -v time | grep -E "Mosey.A.*(NSD service (found|lost)|discover target|Resolved|Discovered|Reporting target|Exception|Ask|Upload|[Tt]ransfer|[Ss]end|[Aa]dvertis|[Ww]akeup|[Rr]eceive|Server|server)" | sed "s/.*Mosey.A *([ 0-9]*): //" | cut -c1-150 | tail -6
  fi
  sync
done
if [ -z "$REASON" ]; then
  if [ $t -ge $DUR ]; then REASON="No transfer started in time"; else REASON="Stopped"; fi
fi
[ $DEBUG ] && logcat -d -v threadtime > $D/session.log 2>/dev/null
ip -o -6 addr show mosey0 2>/dev/null | head -1; cat /sys/class/net/mosey0/statistics/rx_packets /sys/class/net/mosey0/statistics/tx_packets 2>/dev/null | tr '\n' ' '; echo " <- mosey0 rx tx"
grep -c recreated $D/bridge.log; grep -iE "panic|error" $D/server.log | head -4
