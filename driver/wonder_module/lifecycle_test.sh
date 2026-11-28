#!/system/bin/sh
# usage (root, on the phone): sh lifecycle_test.sh /path/to/wonder_mosey.ko
# Needs wonder_if (built from wonder_if.c) in the same folder. Stop nothing by hand:
# the script kills mosey_server, and leaves wonder_mosey unloaded when it ends.
# A broken module can panic or hang the phone here. ROUNDS (default 100) sets the race test.
KO=$1; D=$(cd "$(dirname "$0")" && pwd); IF=$D/wonder_if; MAC=02:11:22:33:44:55; LIMIT=8
[ -f "$KO" ] && [ -x "$IF" ] || { echo "usage: sh $0 <wonder_mosey.ko> (with ./wonder_if)"; exit 2; }

ifaces() { for n in /sys/class/net/*; do [ "$(cat $n/phy80211/name 2>/dev/null)" = wonder ] && basename $n; done; }
loaded() { grep -q '^wonder_mosey ' /proc/modules; }
# run a command in the background; return 124 if it has not finished within $LIMIT seconds
bounded() {
  rc=$D/.rc; rm -f $rc
  ( "$@"; echo $? > $rc ) &
  waited=0
  while [ ! -s $rc ]; do
    waited=$((waited+1)); [ $waited -gt $((LIMIT*10)) ] && return 124
    sleep 0.1
  done
  return $(cat $rc)
}
fail() {
  echo "FAIL: $1"
  p=$(pidof rmmod)
  if [ -n "$p" ]; then
    echo "rmmod is stuck, pid=$p state=$(grep State /proc/$p/status)"; cat /proc/$p/stack 2>/dev/null | head -6
    for n in $(ifaces); do echo "recovering: deleting $n"; $IF del $n; done
    sleep 3; echo "rmmod after recovery: ${p:+$(pidof rmmod || echo finished)}"
  fi
  exit 1
}
load() { insmod $KO mac_addr=$MAC || fail "insmod"; [ "$(cat /sys/class/net/wonder0/address)" = $MAC ] || fail "wonder0 missing or wrong MAC"; }
recreate() { bounded $IF del wonder0 || fail "delete wonder0 (rc=$?)"; bounded $IF add wonder0 || fail "create wonder0 (rc=$?)"; }
unload() {
  bounded rmmod wonder_mosey || fail "$1: rmmod rc=$?"
  loaded && fail "$1: module still loaded"
  [ -e /sys/class/ieee80211/wonder ] && fail "$1: wiphy still present"
  [ -e /sys/class/net/wonder0 ] || [ -e /sys/class/net/wonder1 ] && fail "$1: interface still present"
  echo "PASS: $1"
}

kill $(pidof mosey_server) 2>/dev/null; sleep 2
# Remove interfaces first: an unfixed module cannot be unloaded safely with a recreated one.
if loaded; then for n in $(ifaces); do $IF del $n; done; rmmod wonder_mosey || exit 1; fi
echo "wonder-lifecycle-test start $$" > /dev/kmsg

load; i=0
while [ $i -lt 50 ]; do recreate; i=$((i+1)); done
echo "PASS: delete and create wonder0 50 times"
ip link set wonder0 up || fail "up"
[ -x $D/wcap ] && { $D/wcap wonder0 20 $D/.cap 127 >/dev/null 2>&1 & sleep 1; }
unload "rmmod with a recreated wonder0, up"

load; recreate; unload "rmmod with a recreated wonder0, down"
load; bounded $IF del wonder0 || fail "delete"; unload "rmmod with no interface"
load; recreate; ip link set wonder0 up; bounded $IF add wonder1 || fail "create wonder1"; ip link set wonder1 up
unload "rmmod with two interfaces up"

r=0; ROUNDS=${ROUNDS:-100}
while [ $r -lt $ROUNDS ]; do
  load
  ( while loaded; do $IF del wonder0; $IF add wonder0; ip link set wonder0 up; done >/dev/null 2>&1 ) &
  churn=$!
  sleep 0.3
  unload "rmmod during interface churn, round $r" >/dev/null
  wait $churn
  r=$((r+1))
done
echo "PASS: rmmod during interface churn, $ROUNDS rounds"

bad=$(dmesg | sed -n "/wonder-lifecycle-test start $$/,\$p" | grep -E 'WARNING:|BUG:|Unable to handle|Oops|blocked for more|to become free')
[ -n "$bad" ] && { echo "$bad" | head; fail "kernel log has warnings"; }
echo "PASS: kernel log clean"
rm -f $D/.rc $D/.cap
echo "ALL PASSED"
