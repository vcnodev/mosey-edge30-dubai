# Transmit benchmark in the bridge's radio setup (stock mode, wlan0 idle, mon0 on channel).
# Needs wlan_montx.ko, monif, txbench and wifi_state.sh in $D. Broadcast frames only.
D=/data/local/tmp/rt; S=/sys/module/wlan/parameters; FREQ=5745
INIS="/vendor/firmware/wlan/qca_cld/qca6750/WCNSS_qcom_cfg.ini /vendor/etc/wifi/WCNSS_qcom_cfg.ini"
. $D/wifi_state.sh || exit 1
load() { svc wifi disable; sleep 4; ip link set wlan0 down; rmmod wlan; echo "rmmod rc=$?"; sleep 2; insmod $1; echo "insmod rc=$?"; sleep 5; svc wifi enable; [ "$2" = hold ] && wifi_hold; sleep 15; }
restore() {
  trap : INT TERM HUP
  $D/monif del mon0 >/dev/null 2>&1; sleep 2
  for f in $INIS; do umount $f 2>/dev/null; done
  load /vendor/lib/modules/wlan.ko; wifi_release; echo restored
}
wifi_save; trap restore EXIT; trap 'exit 1' INT TERM HUP
n=0
for f in $INIS; do
  [ -f $f ] || continue; n=$((n+1)); c=$D/cfg$n.ini
  awk '/^END/ && !d {print "monitor_mode_concurrency=1"; d=1} {print} END {if (!d) print "monitor_mode_concurrency=1"}' $f > $c
  chmod 644 $c; chcon "$(ls -Z $f | awk '{print $1}')" $c; mount -o bind $c $f
done
load $D/wlan_montx.ko hold
wifi_hold || { echo "cannot hold wlan0, aborting"; exit 1; }
MAC=$(tr -d ':' < /sys/class/net/wlan0/address)
echo Y > $S/montx_quiet
$D/monif add mon0; ip link set mon0 up; echo $FREQ > $S/montx_monchan; echo "set channel rc=$?"
one() { # offchan wait_ms size in_flight
  echo $1 > $S/montx_offchan; echo $2 > $S/montx_wait; sleep 1
  echo "offchan=$1 wait=$2: $($D/txbench $FREQ ffffffffffff $MAC $3 $4 5)"
}
one Y 500 1400 1; one Y 500 1400 4; one Y 500 1400 16; one Y 500 100 1
one Y 50 1400 4; one N 500 1400 1; one N 500 1400 4
dmesg | grep -E "CFI failure|Unable to handle" | head -3
