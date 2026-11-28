D=/data/local/tmp/rt; P=/sys/module/wlan/parameters/con_mode
restore() { ip link set wlan0 down; echo 0 > $P; sleep 3; ip link set wlan0 up; svc wifi enable; echo restored; }
for r in 1 2; do echo "station round $r: $($D/awdlrx wlan0 2437 15 | tail -1)"; done
trap restore EXIT
svc wifi disable; sleep 4; ip link set wlan0 down; echo 4 > $P; sleep 3; ip link set wlan0 up
for r in 1 2 3 4; do ip link set wlan0 down; ip link set wlan0 up; echo "monitor round $r: $(timeout 20 $D/radiotest wlan0 2437 | grep -E 'set_channel|listen|inject' | tr '\n' ' ')"; done
