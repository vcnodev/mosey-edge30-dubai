#!/system/bin/sh
# usage (root, on the phone, connected to a Wi-Fi network with auto-connect on):
#   sh wifi_test.sh
# Checks wifi_state.sh without the patched driver. Wi-Fi drops for a few minutes.
D=$(cd "$(dirname "$0")" && pwd); . $D/wifi_state.sh
wifi_connected || { echo "connect to Wi-Fi (auto-connect on) first"; exit 2; }
[ -f $WSTATE ] && { echo "$WSTATE exists: run 'run_bridge.sh recover' first"; exit 2; }
trap wifi_release EXIT; trap 'exit 1' INT TERM HUP
rc=0
result() { if [ $1 = 0 ]; then echo "PASS: $2"; else echo "FAIL: $2"; rc=1; fi; }
cycle() { svc wifi disable; sleep 4; svc wifi enable; }
# seconds until connected, scanning as Android might; empty if not within $1 seconds
connects_within() {
  s=0
  while [ $s -lt $1 ]; do
    wifi_connected && { echo $s; return 0; }
    [ $((s % 10)) = 4 ] && cmd wifi start-scan >/dev/null 2>&1
    sleep 2; s=$((s+2))
  done
  return 1
}

# control: without a hold, a driver-reload style cycle reconnects by itself
cycle; t=$(connects_within 40); result $? "control: reconnects by itself after Wi-Fi off/on (${t:-never} s)"

wifi_save
cycle; wifi_hold; result $? "hold applied and wlan0 unconnected"
t=$(connects_within 90); [ -z "$t" ]; result $? "stays unconnected for 90 s with scans (connected after: ${t:-never})"
wifi_held; result $? "hold still in place"
trap - EXIT
wifi_release
wifi_connected; result $? "reconnected after release"
[ ! -f $WSTATE ]; result $? "state file removed"
[ $rc = 0 ] && echo "ALL PASSED"
exit $rc
