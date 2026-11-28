set -e
cd /w/src; git config --global --add safe.directory '*'
git checkout -q -- drivers/staging/qcacld-3.0 drivers/staging/qca-wifi-host-cmn
patch -p1 < /proj/driver/wlan_tx/montx.patch
python3 -I /proj/driver/wlan_tx/mk2.py
python3 -I /proj/driver/wlan_tx/mk3.py
python3 -I /proj/driver/wlan_tx/mk4.py
python3 -I /proj/driver/wlan_tx/mk5.py
python3 -I /proj/driver/wlan_tx/mk6.py
python3 -I /proj/driver/wlan_tx/mk7.py
python3 -I /proj/driver/wlan_tx/mk8.py
python3 -I /proj/driver/wlan_tx/mk9.py
python3 -I /proj/driver/wlan_tx/mk10.py
python3 -I /proj/driver/wlan_tx/mk11.py
python3 -I /proj/driver/wlan_tx/mk12.py
python3 -I /proj/driver/wlan_tx/mk13.py
python3 -I /proj/driver/wlan_tx/mk14.py
python3 -I /proj/driver/wlan_tx/mk15.py
python3 -I /proj/driver/wlan_tx/mk16.py
python3 -I /proj/driver/wlan_tx/mk17.py
git diff -- drivers/staging > /proj/driver/wlan_tx/montx_debug.patch
bash /proj/driver/wlan_tx/build.sh wlan_montx
