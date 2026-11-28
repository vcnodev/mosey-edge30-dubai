D=/data/local/tmp/rt; P=/sys/module/wlan/parameters/con_mode; S=/sys/module/wlan/parameters
load() { svc wifi disable; sleep 4; ip link set wlan0 down; rmmod wlan; echo "rmmod rc=$?"; sleep 2; insmod $1; echo "insmod rc=$?"; sleep 5; svc wifi enable; sleep 15; }
restore() { ip link set wlan0 down; echo 0 > $P; sleep 3; load /vendor/lib/modules/wlan.ko; echo restored; }
trap restore EXIT
load $D/wlan_montx.ko
for r in 1 2; do for f in 2437 5745; do
  echo 0 > $S/montx_rx_all; echo 0 > $S/montx_rx_apple
  out=$($D/awdlrx wlan0 $f 12 | tail -1 | grep -oE "apple_action_frames=[0-9]+")
  echo "station freq=$f: reached driver: mgmt=$(cat $S/montx_rx_all) apple=$(cat $S/montx_rx_apple); reached app: $out"
done; done
svc wifi disable; sleep 4; ip link set wlan0 down; echo 4 > $P; sleep 3
for f in 2437 5745; do ip link set wlan0 down; ip link set wlan0 up; echo "monitor control freq=$f: $(timeout 20 $D/radiotest wlan0 $f | grep -oE 'awdl=[0-9]+' | tr '\n' ' ')"; done
