D=/data/local/tmp/rt; P=/sys/module/wlan/parameters/con_mode
sta() { for f in 2437 5220 5745; do $D/awdlrx wlan0 $f 12 | tail -1 | sed "s/^/station  $1: /"; done; }
mon() {
  svc wifi disable; sleep 4; ip link set wlan0 down; echo 4 > $P; sleep 3
  for f in 2437 5220 5745; do ip link set wlan0 down; ip link set wlan0 up; echo "monitor  freq=$f: $(timeout 20 $D/radiotest wlan0 $f | grep -E 'set_channel|listen|inject' | grep -oE 'set_channel=[-0-9]+|awdl=[0-9]+' | tr '\n' ' ')"; done
  ip link set wlan0 down; echo 0 > $P; sleep 3; ip link set wlan0 up; svc wifi enable; sleep 12
}
sta before; mon; sta after; echo finished
