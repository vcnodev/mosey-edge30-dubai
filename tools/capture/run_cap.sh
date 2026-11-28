D=/data/local/tmp/rt
ip link add nlmon0 type nlmon && ip link set nlmon0 up && echo "nlmon ok" || echo "no nlmon"
am force-stop com.google.android.mosey; sleep 2; pm unstop --user 0 com.google.android.mosey >/dev/null
$D/wcap wonder0 75 $D/wonder0.pcap 127 > $D/c1.txt 2>&1 &
$D/wcap mosey0 75 $D/mosey0.pcap 101 > $D/c2.txt 2>&1 &
$D/wcap nlmon0 75 $D/nlmon.pcap 253 > $D/c3.txt 2>&1 &
sleep 2
am start -n com.google.android.gms/.nearby.sharing.main.MainActivity >/dev/null; sleep 5
am start-service -n com.google.android.mosey/.ExternalSharingService -a com.google.android.nearby.SHARING_PROVIDER >/dev/null
sleep 25
echo "--- receive screen:"; dumpsys com.google.pixel.moseyservice.IMoseyService/default
ip -o link | grep -E "wonder0|mosey0" | cut -c1-120
input tap 814 2230; sleep 30
echo "--- send screen:"; dumpsys com.google.pixel.moseyservice.IMoseyService/default | head -8
ip -o addr show | grep -E "mosey0" | sed 's/  */ /g'
wait; cat $D/c1.txt $D/c2.txt $D/c3.txt
ip link del nlmon0 2>/dev/null
