D=/data/local/tmp/rt; S=/sys/module/wlan/parameters
INIS="/vendor/firmware/wlan/qca_cld/qca6750/WCNSS_qcom_cfg.ini /vendor/etc/wifi/WCNSS_qcom_cfg.ini"
load() { svc wifi disable; sleep 4; ip link set wlan0 down; rmmod wlan; echo "rmmod rc=$?"; sleep 2; insmod $1; echo "insmod rc=$?"; sleep 5; svc wifi enable; sleep 20; }
restore() { $D/monif del mon0 >/dev/null 2>&1; sleep 2; for f in $INIS; do umount $f 2>/dev/null; done; load /vendor/lib/modules/wlan.ko; echo restored; }
idle() { if [ "$(ip -4 -o addr show wlan0 | wc -l)" = 0 ]; then echo "wlan0 idle"; else echo "wlan0 CONNECTED"; fi; cmd wifi status | head -1; }
trap restore EXIT
n=0
for f in $INIS; do
  [ -f $f ] || continue; n=$((n+1)); c=$D/cfg$n.ini
  awk '/^END/ && !d {print "monitor_mode_concurrency=1"; d=1} {print} END {if (!d) print "monitor_mode_concurrency=1"}' $f > $c
  chmod 644 $c; chcon "$(ls -Z $f | awk '{print $1}')" $c; mount -o bind $c $f
done
load $D/wlan_montx.ko
cmd wifi set-scan-always-available disabled >/dev/null 2>&1
idle
$D/monif add mon0; ip link set mon0 up; echo "mon0 up rc=$?"
for f in 5745 2437 5745; do
  dmesg -c >/dev/null
  if echo $f > $S/montx_monchan 2>/dev/null; then c="set=ok"; else c="set=FAILED"; fi; echo "freq=$f $c | listen: $($D/listen mon0 8)"
  dmesg | grep -E "montx: monitor|CFI failure|wlan.*:E:.*(monitor|vdev up)" | sed "s/.*wlan: \[[^]]*\] */    drv: /; s/.*montx: /    /" | sort | uniq -c | head -4
done
echo "-- send from wlan0 while mon0 listens"
ME=$(cat /sys/class/net/wlan0/address | tr -d ':'); echo Y > $S/montx_offchan; echo 500 > $S/montx_wait; echo Y > $S/montx_quiet
for f in 5745 2437; do
  echo $f > $S/montx_monchan 2>/dev/null || echo "  channel set failed"; ok0=$(cat $S/montx_ok); bad0=$(cat $S/montx_fail)
  $D/listen mon0 9 > $D/rx.txt & sleep 0.5; s=0
  for i in 1 2 3 4 5 6 7 8 9 10; do echo "$f d0000000ffffffffffff${ME}002500ff947300007f0017f208100300000000000000" > $S/montx_inject 2>/dev/null && s=$((s+1)); sleep 0.7; done
  wait; echo "freq=$f submitted=$s firmware ok=$(( $(cat $S/montx_ok) - ok0 )) failed=$(( $(cat $S/montx_fail) - bad0 )) | mon0 during: $(cat $D/rx.txt)"
done
idle
rm -f $D/rx.txt
cmd wifi set-scan-always-available enabled >/dev/null 2>&1
