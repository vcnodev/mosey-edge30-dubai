st() { dumpsys com.google.pixel.moseyservice.IMoseyService/default | grep -E "not running|Channels|Peers" | tr '\n' ' '; echo " wonder0_tx=$(cat /sys/class/net/wonder0/statistics/tx_packets)"; }
echo "wifi on : $(st)"
svc wifi disable
for i in 1 2 3 4; do sleep 10; echo "wifi off +${i}0s: $(st)  wifi=$(cmd wifi status | head -1)"; done
svc wifi enable; sleep 12; echo "wifi back: $(st)"
