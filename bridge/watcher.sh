# Starts a bridge session while Quick Share is on screen and ends it after you leave.
# Started by the module with WORK set. Create $WORK/off to make it exit.
B=$(cd "$(dirname "$0")" && pwd); W=${WORK:?set WORK}
. $B/qs.sh
GRACE=${GRACE:-60}   # seconds away before ending: picking files leaves Quick Share too

running $W/watcher.pid watcher.sh && exit 0
echo $$ > $W/watcher.pid
trap 'rm -f $W/watcher.pid' EXIT
trap 'exit 0' INT TERM

armed=1        # start only once per visit, so a failing session cannot restart in a loop
away_since=0
while [ ! -f $W/off ]; do
  if ! locked && in_quick_share; then
    away_since=0; rm -f $W/leave
    if running $W/run.pid run_bridge; then
      # while an old session is still restoring, stay armed for the next one
      [ -f $W/ending ] || armed=0
    elif [ $armed = 1 ]; then
      echo "$(date +%T) Quick Share open: starting a session"
      detach $W/run.log "/system/bin/sh $B/run_bridge.sh 600 auto"
      armed=0
      sleep 3
    fi
  else
    now=$(date +%s)
    [ $away_since = 0 ] && away_since=$now
    away=$((now - away_since))
    [ $away -ge 6 ] && armed=1
    if [ $away -ge $GRACE ] && running $W/run.pid run_bridge && [ ! -f $W/leave ]; then
      echo "$(date +%T) Quick Share left: ending the session"
      touch $W/leave
    fi
  fi
  sleep 3
done
echo "$(date +%T) switched off"
