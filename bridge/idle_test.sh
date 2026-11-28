#!/system/bin/sh
# usage (root, on the phone): sh idle_test.sh /path/to/mosey_bridge
# No radio needed: a dummy interface stands in for mon0, wonder0 is left down.
# The bridge must then sleep, not spin: a spinning bridge once closed ~40000 sockets
# per second, which ran Android's system_server out of memory. Runs are kept short.
BR=$1; D=$(cd "$(dirname "$0")" && pwd)
[ -x "$BR" ] || { echo "usage: sh $0 <mosey_bridge>"; exit 2; }
ip link show mon0 >/dev/null 2>&1 && { echo "mon0 already exists, stop the real bridge first"; exit 2; }
ip link add mon0 type dummy && ip link set mon0 up || { echo "cannot create dummy mon0"; exit 2; }
trap 'kill $B $S 2>/dev/null; ip link del mon0; rm -f $D/.closed $D/.bridge' EXIT
ip link set wonder0 down
rc=0
ss -E -u -n > $D/.closed 2>/dev/null & S=$!
$BR 30 5745 > $D/.bridge 2>&1 & B=$!
sleep 1
ticks() { awk '{print $14+$15}' /proc/$B/stat; }
check() { # $1 = label; measured over 2 s
  c0=$(wc -l < $D/.closed); t0=$(ticks); sleep 2
  c=$(( $(wc -l < $D/.closed) - c0 )); t=$(( $(ticks) - t0 ))
  if [ $c -lt 200 ] && [ $t -lt 40 ]; then r=PASS; else r=FAIL; rc=1; fi
  echo "$r: $1: sockets closed=$c, bridge CPU ticks=$t (of 200)"
}
check "wonder0 down at start"
ip link set wonder0 up; sleep 1; ip link set wonder0 down; sleep 1
check "wonder0 taken down while running"
kill $B 2>/dev/null; wait $B 2>/dev/null
exit $rc
