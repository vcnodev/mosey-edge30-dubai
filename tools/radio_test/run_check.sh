D=/data/local/tmp/rt; P=/sys/module/wlan/parameters/con_mode
restore() { ip link set wlan0 down; echo 0 > $P; sleep 3; ip link set wlan0 up; svc wifi enable; echo restored; }
trap restore EXIT
svc wifi disable; sleep 4; ip link set wlan0 down; echo 4 > $P; sleep 3
for r in 1 2; do for f in 2437 5220 5745; do ip link set wlan0 down; ip link set wlan0 up; $D/chan wlan0 $f >/dev/null; echo "stock monitor freq=$f: $($D/listen wlan0 8)"; done; done
