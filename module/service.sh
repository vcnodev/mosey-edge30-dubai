#!/system/bin/sh
# Late-boot launcher for mosey_server (v4.7 - Edge 30)
#
# This script deliberately does NOT touch Google Play Services or phenotype.db,
# and does NOT start ExternalSharingService: it is a bound service that GMS
# starts itself. Starting it as a foreground service crashes MoseyApp.

MODDIR="${0%/*}"
LOGDIR="/data/adb/mosey-edge30"
LOGFILE="$LOGDIR/service.log"
RUNLOG="$LOGDIR/mosey_server.log"
PIDFILE="$LOGDIR/mosey_server.pid"
PKG="com.google.android.mosey"

mkdir -p "$LOGDIR"
chmod 0700 "$LOGDIR"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S%z') [mosey] $*" >>"$LOGFILE"; }

# Capture output through a pipe: system_server cannot write to a file in
# /data/adb, so redirecting cmd/am/pm there fails with "Failed transaction".
run() {
  out="$("$@" 2>&1)"
  rc=$?
  [ "$rc" -ne 0 ] && log "failed ($rc): $* : $out"
  return "$rc"
}

log "service.sh start (v4.7)"

i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 180 ]; do
  i=$((i+1))
  sleep 1
done
log "boot_completed=$(getprop sys.boot_completed) after ${i}s"

# Use the bundled priv-app build, not an update installed over it.
if pm path "$PKG" 2>/dev/null | grep -q "^package:/data/app/"; then
  log "removing /data/app update of $PKG"
  run pm uninstall -k "$PKG"
  sleep 2
fi

run am set-standby-bucket "$PKG" active
run cmd deviceidle whitelist "+$PKG"

for perm in BLUETOOTH_SCAN BLUETOOTH_ADVERTISE BLUETOOTH_CONNECT \
  NEARBY_WIFI_DEVICES ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION \
  ACCESS_BACKGROUND_LOCATION; do
  run pm grant "$PKG" "android.permission.$perm"
done

# GMS cannot bind a package Android has marked "stopped".
is_stopped() { dumpsys package "$PKG" | grep -m1 'User 0:' | grep -q ' stopped=true'; }
if is_stopped; then
  log "$PKG is stopped, clearing"
  run pm unstop --user 0 "$PKG"
  is_stopped && log "ERROR: $PKG still stopped"
fi

# Virtual wonder PHY. Note: it has no radio behind it (TX is discarded).
if ! grep -q '^wonder_mosey ' /proc/modules; then
  KO="$MODDIR/system/vendor/lib/modules/wonder_mosey.ko"
  if insmod "$KO" 2>>"$LOGFILE"; then
    log "wonder_mosey loaded"
  else
    log "ERROR: insmod $KO failed"
  fi
fi

BIN="/vendor/bin/mosey_server"
[ -x "$BIN" ] || BIN="$MODDIR/system/vendor/bin/mosey_server"
[ -x "$BIN" ] || { log "ERROR: mosey_server not found"; exit 1; }

if pidof mosey_server >/dev/null; then
  log "mosey_server already running"
  exit 0
fi

"$BIN" >"$RUNLOG" 2>&1 &
pid=$!
echo "$pid" >"$PIDFILE"
sleep 2
if kill -0 "$pid" 2>/dev/null; then
  log "mosey_server started (pid=$pid)"
else
  log "ERROR: mosey_server exited"
  tail -n 40 "$RUNLOG" >>"$LOGFILE"
  exit 1
fi
