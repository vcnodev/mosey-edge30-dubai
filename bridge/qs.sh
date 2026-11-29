# Sourced by run_bridge.sh, watcher.sh and the module scripts (Android shell, root).

# The Quick Share screen is the activity in front. Pulling down the notification shade does
# not change that.
in_quick_share() {
  dumpsys activity activities 2>/dev/null | grep -m1 'topResumedActivity=' |
    grep -q 'com.google.android.gms/.nearby.sharing.main.MainActivity'
}
locked() { dumpsys window 2>/dev/null | grep -m1 isKeyguardShowing | grep -q true; }

# is the process recorded in <pidfile> alive and running <name>?
running() { p=$(cat $1 2>/dev/null); [ -n "$p" ] && grep -q $2 /proc/$p/cmdline 2>/dev/null; }

# start a command detached, logging to <file>. Through a pipe: Android's services cannot
# write to a file under /data/adb, so svc, cmd, am and settings fail if redirected there.
detach() {
  l=$1; shift
  /system/bin/setsid /system/bin/nohup /system/bin/sh -c "$* 2>&1 | cat > $l" < /dev/null > /dev/null 2>&1 &
}
