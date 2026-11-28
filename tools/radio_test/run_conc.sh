D=/data/local/tmp/rt
INIS="/vendor/firmware/wlan/qca_cld/qca6750/WCNSS_qcom_cfg.ini /vendor/etc/wifi/WCNSS_qcom_cfg.ini"
reload() { svc wifi disable; sleep 4; ip link set wlan0 down; rmmod wlan; echo "rmmod rc=$?"; sleep 2; insmod /vendor/lib/modules/wlan.ko; echo "insmod rc=$?"; sleep 5; svc wifi enable; sleep 15; }
restore() {
  $D/monif del mon0 2>/dev/null
  for f in $INIS; do umount $f 2>/dev/null; done
  reload; echo restored
}
trap restore EXIT
n=0
for f in $INIS; do
  [ -f $f ] || continue
  n=$((n+1)); c=$D/cfg$n.ini
  # the setting must sit before the END marker
  awk '/^END/ && !d {print "monitor_mode_concurrency=1"; d=1} {print} END {if (!d) print "monitor_mode_concurrency=1"}' $f > $c
  chmod 644 $c; chcon "$(ls -Z $f | awk '{print $1}')" $c
  mount -o bind $c $f && echo "mounted override on $f"
done
reload
echo "sta connected: $(ip -4 -o addr show wlan0 | wc -l)"
$D/monif add mon0
ip link set mon0 up; echo "mon0 up rc=$? type=$(cat /sys/class/net/mon0/type 2>/dev/null)"
echo "-- while STA connected"
for f in 2437 5745; do timeout 20 $D/radiotest mon0 $f; echo "sta still has ip: $(ip -4 -o addr show wlan0 | wc -l)"; done
echo "-- after disconnecting STA"
ip link set mon0 down; cmd wifi set-wifi-enabled enabled; cmd wifi settings 2>/dev/null; cmd wifi set-scan-always-available disabled 2>/dev/null
cmd wifi disconnect 2>/dev/null; sleep 3; ip link set mon0 up
for f in 2437 5745; do timeout 20 $D/radiotest mon0 $f; done
cmd wifi set-scan-always-available enabled 2>/dev/null; cmd wifi reconnect 2>/dev/null
dmesg | grep -iE "monitor|concurren" | grep -iE "wlan" | grep -E ":E:|fail|not" | tail -8
