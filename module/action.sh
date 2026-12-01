# The Magisk app's Action button: switch automatic sharing on or off.
# Magisk runs this with BusyBox; the watcher needs Android's own shell and tools.
MODDIR=$(cd "$(dirname "$0")" && pwd)
export WORK=/data/adb/mosey/bridge
export PATH=/system/bin:/system/xbin:/vendor/bin:$PATH
unset ASH_STANDALONE
mkdir -p $WORK
chmod 0700 /data/adb/mosey $WORK
. $MODDIR/bridge/qs.sh

if [ ! -f $WORK/off ] && running $WORK/watcher.pid watcher.sh; then
  touch $WORK/off
  running $WORK/run.pid run_bridge && touch $WORK/stop &&
    echo "Ending the current session; Wi-Fi comes back in about 45 seconds."
  echo "Automatic Apple sharing is now OFF."
  echo "Quick Share works as usual, without touching Wi-Fi."
  exit 0
fi

rm -f $WORK/off $WORK/watcher.pid
detach $WORK/watcher.log "/system/bin/sh $MODDIR/bridge/watcher.sh"
sleep 2
if ! running $WORK/watcher.pid watcher.sh; then
  echo "Could not start:"
  cat $WORK/watcher.log
  exit 1
fi
echo "Automatic Apple sharing is now ON."
echo "Open Quick Share: Wi-Fi disconnects, and after about 10 seconds"
echo "Apple devices can see this phone. Leave Quick Share to reconnect."
