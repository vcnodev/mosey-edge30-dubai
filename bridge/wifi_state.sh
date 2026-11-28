# Sourced by run_bridge.sh and wifi_test.sh (Android shell, root).
# Keeps wlan0 enabled but unconnected for the bridge, then puts Wi-Fi back as it was.
#
# Auto-join is blocked with a temporary restriction to a subscription id that matches
# nothing. It changes no saved network and a reboot clears it. Turning Wi-Fi off and on
# also clears it, so apply it after every "svc wifi enable".
WSTATE=${D:-/data/local/tmp/rt}/wifi.state
HOLD_ID=99999

wifi_connected() { [ -n "$(ip -4 -o addr show wlan0 2>/dev/null)" ]; }
wifi_held() { [ "$(dumpsys wifi 2>/dev/null | grep -c "^mSubscriptionId=$HOLD_ID\$")" -gt 0 ]; }

# Remember how Wi-Fi was. A file left by an interrupted run holds the real originals.
wifi_save() {
  if [ -f $WSTATE ]; then echo "wifi: keeping the state saved by an interrupted run"; return; fi
  c=0; wifi_connected && c=1
  echo "prev_on=$(settings get global wifi_on) prev_scan=$(settings get global wifi_scan_always_enabled) prev_connected=$c" > $WSTATE
  echo "wifi: saved $(cat $WSTATE)"
}

# Disconnect and keep disconnected. Fails if that cannot be confirmed.
wifi_hold() {
  n=0
  while [ $n -lt 5 ]; do
    cmd wifi start-restricting-auto-join-to-subscription-id $HOLD_ID >/dev/null 2>&1
    sleep 2
    wifi_held && ! wifi_connected && return 0
    n=$((n+1))
  done
  return 1
}

wifi_release() {
  cmd wifi stop-restricting-auto-join-to-subscription-id >/dev/null 2>&1
  [ -f $WSTATE ] || return 0
  . $WSTATE
  if [ "$prev_scan" = 1 ]; then m=enabled; else m=disabled; fi
  cmd wifi set-scan-always-available $m >/dev/null 2>&1
  case "$prev_on" in
    0|3) svc wifi disable; echo "wifi: turned off, as it was" ;;
    *)
      svc wifi enable
      if [ "$prev_connected" = 1 ]; then
        n=0
        while [ $n -lt 30 ] && ! wifi_connected; do
          [ $((n % 5)) = 2 ] && cmd wifi start-scan >/dev/null 2>&1
          sleep 2; n=$((n+1))
        done
        if wifi_connected; then echo "wifi: reconnected"
        else echo "wifi: NOT reconnected after 60 s, connect by hand"; fi
      fi ;;
  esac
  rm -f $WSTATE
}
