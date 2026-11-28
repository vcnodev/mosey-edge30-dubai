D=/data/local/tmp; chmod 755 $D/actiontx
cmd wifi start-scan >/dev/null; sleep 6
cmd wifi list-scan-results > $D/scan.txt
# strongest AP per target channel; addresses are not printed
for f in 2412 2437 2462 5180 5220 5260 5745 5785; do
  b=$(awk -v f=$f '$2==f {print $3" "$1}' $D/scan.txt | sed 's/(.*)//' | sort -nr | head -1 | awk '{print $2}')
  [ -z "$b" ] && { echo "freq=$f: no access point seen"; continue; }
  for c in 4 127; do $D/actiontx wlan0 $f $b $c; done
done
rm $D/scan.txt
