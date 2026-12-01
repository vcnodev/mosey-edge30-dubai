# Sourced by run_bridge.sh and wifi_test.sh (Android shell, root).
# Keeps wlan0 enabled but unconnected for the bridge, then puts Wi-Fi back as it was.
#
# Auto-join is blocked with a temporary restriction to a subscription id that matches
# nothing. It changes no saved network and a reboot clears it. Turning Wi-Fi off and on
# also clears it, so apply it after every "svc wifi enable".
WSTATE=${D:-/data/local/tmp/rt}/wifi.state
HOLD_ID=99999

# wait until the command in $2 succeeds, for at most $1 seconds
await() {
  tries=$(($1 * 5))
  until eval "$2" >/dev/null 2>&1; do
    tries=$((tries - 1)); [ $tries -gt 0 ] || return 1
    sleep 0.2
  done
}
# Off: no client manager left and the interface down. With "scanning always available" on,
# the interface stays up while Wi-Fi is off, so disable that before waiting for this.
wifi_off() {
  ! cmd wifi status 2>/dev/null | grep -q ClientModeManager &&
    ! ip link show wlan0 2>/dev/null | grep -qE '[<,]UP[,>]'
}
wifi_up() {
  ip link show wlan0 2>/dev/null | grep -qE '[<,]UP[,>]' &&
    cmd wifi status 2>/dev/null | grep -q ROLE_CLIENT_PRIMARY
}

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
    await 2 'wifi_held && ! wifi_connected' && return 0
    n=$((n+1))
  done
  return 1
}

# Without a computer nothing keeps the phone awake. Hold a wake lock, and make sure the
# screen stays on for at least 10 minutes; the old timeout is put back afterwards.
screen_hold() {
  echo airdrop_bridge > /sys/power/wake_lock 2>/dev/null
  t=$(settings get system screen_off_timeout)
  [ -f ${WSTATE%/*}/screen.state ] && return
  if [ "$t" -lt 600000 ] 2>/dev/null; then
    echo $t > ${WSTATE%/*}/screen.state
    settings put system screen_off_timeout 600000
  fi
}

screen_release() {
  if [ -f ${WSTATE%/*}/screen.state ]; then
    # keep the saved value if it could not be put back, to try again later
    settings put system screen_off_timeout $(cat ${WSTATE%/*}/screen.state) &&
      rm -f ${WSTATE%/*}/screen.state
  fi
  echo airdrop_bridge > /sys/power/wake_unlock 2>/dev/null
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
