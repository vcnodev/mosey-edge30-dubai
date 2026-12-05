# Reproducing this on another device

This is the path that worked on the Motorola Edge 30 (WCN6750, `qcacld-3.0`), in order, with
the check that told us whether to continue. Run the checks before building anything: several
can end the attempt early and cheaply.

Commands marked *(root)* run on the phone under `su`. Everything else runs on a computer.

**What transfers to other devices**

| Your device | Expectation |
|---|---|
| Qualcomm Wi-Fi with `qcacld-3.0` built as a loadable `wlan.ko` | Closest match. The patch points are likely to exist, with different line context |
| Other Wi-Fi drivers (Broadcom, MediaTek, Exynos) | Stages 1, 2 and 6 apply. The driver patches do not |
| Driver built into the kernel | You would have to flash a kernel. Not covered |

Only the Edge 30 has been tested.

## Before you start

- Unlocked bootloader and root. **Keep a stock `boot.img` for your exact build.**
- The kernels here panic on oops (`CONFIG_PANIC_ON_OOPS=y`). A bad driver reboots the phone.
- Load test drivers with `insmod` at runtime only. A reboot then restores the stock driver.
  Do not put an experimental `wlan.ko` into a Magisk module.
- An iPhone (or Mac) you own, with AirDrop set to **Everyone**.
- Computer: `adb`, Docker, Android NDK, roughly 5 GB free.
- Transmit only to your own equipment where a test needs a target.

Build the tools once, then push them:

```bash
CC=$NDK/toolchains/llvm/prebuilt/<host>/bin/aarch64-linux-android34-clang
mkdir -p out
for f in tools/radio_test/*.c tools/capture/*.c bridge/*.c; do
  $CC -static -O2 -o out/$(basename ${f%.c}) $f
done
adb shell mkdir -p /data/local/tmp/rt
adb push out/. bridge/run_bridge.sh bridge/wifi_state.sh bridge/qs.sh bridge/wifi_test.sh /data/local/tmp/rt/
```

The scripts in `tools/*/run_*.sh` are the actual one-off experiments. They contain this phone's
paths and channels: read one before running it.

---

## Stage 1: Know your hardware

```bash
adb shell getprop ro.product.device
adb shell uname -r
adb shell su -c 'grep -E "wlan|qca|bcmdhd|mt76" /proc/modules; ls /vendor/lib/modules'
adb shell su -c 'zcat /proc/config.gz' > device/device.config
adb pull /vendor/lib/modules/wlan.ko device/device_wlan.ko
grep -E "CONFIG_(CFI_CLANG|LTO|MODVERSIONS|MODULE_UNLOAD|MODULE_SIG|CLANG_VERSION)" device/device.config
```

You need a loadable driver, `MODULE_UNLOAD=y`, no enforced module signatures, and **kernel
source at the commit named in `uname -r`**.

Check the stock driver survives a reload:

```bash
adb shell su -c 'svc wifi disable; sleep 4; ip link set wlan0 down; rmmod wlan && insmod /vendor/lib/modules/wlan.ko; svc wifi enable'
```

## Stage 2: Test the stock radio

**Receive (monitor mode).** On `qcacld`:

```bash
adb shell su -c 'svc wifi disable; ip link set wlan0 down; echo 4 > /sys/module/wlan/parameters/con_mode; ip link set wlan0 up'
adb shell su -c '/data/local/tmp/rt/chan wlan0 2437; /data/local/tmp/rt/listen wlan0 10'
```

Open the AirDrop share sheet on the iPhone. The `awdl=` count should be clearly above zero on
channel 6, 44 or 149. Reboot or write `0` to `con_mode` to return.

**Send (normal mode).** `tools/radio_test/actiontx.c` sends an off-channel action frame and
reports whether it was acknowledged. Target your own access point.

**Edge 30 results**, to compare:

| Path | Result |
|---|---|
| Monitor mode receive | works, hears AWDL |
| Monitor mode send, stock | no transmit function in the driver |
| Monitor mode send, patched | firmware **discards** every frame |
| Normal mode send, public action frame | acknowledged on channels 6 and 149 |
| Normal mode send, vendor action (AWDL's type) | refused by `cfg80211` when unassociated |
| Normal mode receive of AWDL | nothing delivered |

If your phone cannot transmit composed management frames at all, stop here.

## Stage 3: Build your own `wlan.ko`

Do this **unmodified** first.

1. Put the kernel tree in `upstream/kernel/` and your files in `device/`.
2. Make the symbol checksum list from your stock driver:
   ```bash
   python3 tools/extract_symvers.py device/device_wlan.ko > device/Module.symvers
   ```
3. Match the compiler's major version (`driver/wlan_tx/Dockerfile` installs Clang 21).
   With CFI on, a mismatch can panic the phone.
4. Edit `build.sh` for your driver path, then:
   ```bash
   docker build -t wlan-builder driver/wlan_tx
   docker volume create wlanbuild
   RUN="docker run --rm -v wlanbuild:/w -v $PWD:/proj -v $PWD/upstream/kernel/.git:/repo:ro wlan-builder"
   $RUN bash /proj/driver/wlan_tx/prep.sh          # clone inside Linux, configure
   $RUN bash /proj/driver/wlan_tx/build.sh wlan_stock
   python3 driver/wlan_tx/cmp.py driver/wlan_tx/out/wlan_stock.ko
   ```

Continue only if:

- `prep.sh` prints no config differences except the compiler version, and your exact kernel release.
- `cmp.py` shows **the same imports, no CRC mismatches**, and the same
  `.gnu.linkonce.this_module` size.
- The module loads and Wi-Fi scans.

Building on a case-insensitive filesystem (macOS default) corrupts some kernel files; that is why
`prep.sh` clones inside a Docker volume.

A patch may only call symbols already in your `Module.symvers`.

## Stage 4: Make the driver send

Build the full patch set:

```bash
$RUN bash /proj/driver/wlan_tx/build_dbg.sh
```

`build_dbg.sh` applies `montx.patch` (generated by `mk.py`) and then `mk2.py` … `mk17.py`. Each script asserts the
text it replaces, so on another tree it fails loudly instead of patching the wrong place.
`montx_debug.patch` is the combined diff for reading.

**Apply all of them, in order.** Some add nothing the working path uses, but later scripts edit the
text they added, so leaving them out breaks the chain.

| Script | What it does | Used by the working path? | Later scripts that fail without it |
|---|---|---|---|
| `montx.patch` | Transmit from the monitor interface | No: firmware discards | none |
| `mk2` | Logging for the above | No | `mk3`, `mk14` |
| `mk3` | **`montx_inject` hook**: send a management frame through the station interface, skipping the `cfg80211` check | **Yes** | `mk5`, `mk7`, `mk14`, `mk17` |
| `mk4` | Counters for management frames reaching the host | No: diagnostic | none |
| `mk5` | **`montx_offchan` switch**; also adds a station interface inside global monitor mode | **Yes**, the switch | `mk7` |
| `mk6` | Removes that interface; NULL check in monitor teardown | No: global monitor mode only | `mk10` |
| `mk7` | **`montx_wait`**: adjustable off-channel wait | **Yes** | none |
| `mk8` | Raw data frames through the datapath | No: firmware drops them | `mk10` |
| `mk9`–`mk12` | More work on that datapath route | No | none |
| `mk13` | **Let data frames through the management path** | **Yes** | none |
| `mk14` | **Completion counters** and quiet switch, read by `run_bridge.sh` | **Yes** | none |
| `mk15` | **`montx_monchan` hook**: set the monitor channel beside a running station | **Yes** | none |
| `mk16` | **`montx_rx` hook**: deliver received frames into `wonder0` | **Yes** | none |
| `mk17` | Frame size limit to 2000 bytes | **Yes** | none |

The last column was checked by leaving out one step at a time and seeing which later steps no longer
apply. It does not show that a reduced set compiles or works; only the full set was built and run.
The dead ends are also worth re-testing, since your firmware may behave differently.

The working idea for sending:

- `cfg80211` is built into the kernel and rejects some frames. The driver's own transmit function
  does not repeat those checks, so a module hook calls it directly.
- The firmware refused data frames on the datapath but **accepted them on the management path**.
  Proof on air: your access point acknowledges them and replies with a deauthentication.
- Keep the off-channel flag on. Without it, frames were discarded.

Measured transmit rate on this path: 180–300 KB/s.

## Stage 5: Receive while sending

Global monitor mode needs Android's Wi-Fi off, which stops Mosey. Use a **concurrent monitor
interface** instead:

1. Add `monitor_mode_concurrency=1` before the `END` line of `WCNSS_qcom_cfg.ini`
   (bind-mount a copy; `run_bridge.sh` does this), then reload the driver.
2. Leave `wlan0` enabled but **not connected**.
3. *(root)* `monif add mon0; ip link set mon0 up`
4. *(root)* `echo 5745 > /sys/module/wlan/parameters/montx_monchan`

Linux refuses a monitor channel change while a normal interface runs
(`cfg80211_has_monitors_only`); the hook goes around that.

Check: `listen mon0 10` shows AWDL frames while `montx_inject` is sending.

## Stage 6: Get Mosey running

1. Get Google's Mosey files yourself, for example by following
   [mosey-extended](https://github.com/thelok1s/mosey-extended). Install its module, then use this
   repo's `module/service.sh` and `module/sepolicy.rule`. The module ID assumed by
   `run_bridge.sh` is `mosey-edge30`.
2. Provide `wonder0`. Build `wonder_mosey.ko` for your kernel (below) and put it where
   `run_bridge.sh` loads it:
   `/data/adb/modules/mosey-edge30/system/vendor/lib/modules/wonder_mosey.ko`.
3. Open Quick Share, then *(root)*:
   ```bash
   am start-service -n com.google.android.mosey/.ExternalSharingService -a com.google.android.nearby.SHARING_PROVIDER
   ```

**Use `start-service`, not `start-foreground-service`.** The service never calls
`startForeground()`, so Android kills the app after about 30 seconds.

Check: `dumpsys com.google.pixel.moseyservice.IMoseyService/default` shows a channel and a
master node, and `wonder0`'s transmit counter rises.

Notes:

- No feature-flag edits were needed. Flag `45713369` defaults to `true` in build 16753.
  Do not rewrite or delete Play services' `phenotype.db` files.
- If a Play Store update replaces the app, the bundled version may need restoring.

### Building and testing `wonder_mosey.ko`

It needs the same `device/` files and kernel clone as stage 3, but its own builder image (Clang 14,
which is what this module was built and tested with on this kernel):

```bash
docker build -t wonder-builder driver/wonder_module
bash driver/wonder_module/build_module.sh      # -> driver/wonder_module/out/wonder_mosey.ko
```

Test loading, interface re-creation and unloading before relying on it. **A broken module can hang
or panic the phone here**, so save your work first. The test stops `mosey_server` and leaves the
module unloaded; reboot afterwards.

```bash
$CC -static -O2 -o out/wonder_if driver/wonder_module/wonder_if.c     # CC as in "Before you start"
adb shell mkdir -p /data/local/tmp/wm
adb push out/wonder_if driver/wonder_module/lifecycle_test.sh driver/wonder_module/out/wonder_mosey.ko /data/local/tmp/wm/
adb shell su -c "'sync; sh /data/local/tmp/wm/lifecycle_test.sh /data/local/tmp/wm/wonder_mosey.ko'"
```

Check: it ends with `ALL PASSED`.

Three things a virtual `cfg80211` driver has to get right here, all because `mosey_server` deletes
`wonder0` and creates it again:

| Mistake | Result |
|---|---|
| `register_netdev()`/`unregister_netdev()` in `add`/`del_virtual_intf` | Deadlock: `cfg80211` already holds `rtnl_lock` |
| `exit` removes only the interface created at load | `rmmod` hangs in `wiphy_unregister()` (reproduced) |
| `exit` does not wait for pending netdev teardown | Kernel panic if a delete is still finishing (reproduced) |

## Stage 7: Bridge them

`bridge/mosey_bridge.c` does two things:

| From | To |
|---|---|
| Frames `mosey_server` writes to `wonder0` | `montx_inject` |
| AWDL frames heard on `mon0` (BSSID `00:25:00:ff:94:73`) | `montx_rx` → `wonder0` |

Check the bridge sleeps when there is nothing to do, before running it for real. This needs
`wonder0` (stage 6) but no patched driver and no radio:

```bash
adb push bridge/idle_test.sh /data/local/tmp/rt/      # mosey_bridge was pushed in "Before you start"
adb shell su -c "'sh /data/local/tmp/rt/idle_test.sh /data/local/tmp/rt/mosey_bridge'"
```

Both lines should say `PASS`.

Three details that mattered:

- A packet socket bound to an interface that is down holds an error until it is read, and `poll()`
  returns at once all that time. `wonder0` is down whenever Mosey is idle. Spinning there, with a
  socket created per pass by `if_nametoindex()`, crashed Android's `system_server`.
- `mosey_server` deletes and recreates `wonder0`. The bridge must re-bind when the interface
  index changes, or sending silently stops.
- Load `wonder_mosey` with `mac_addr=` set to `wlan0`'s address, so the virtual interface uses
  the real sender's MAC.

## Stage 8: Run it

### Check the Wi-Fi handling first

The bridge needs `wlan0` enabled but not connected. `wifi_state.sh` does that with a temporary
auto-join restriction (`cmd wifi start-restricting-auto-join-to-subscription-id`, with an id that
matches nothing). It changes no saved network. Turning Wi-Fi off and on clears it, so it is applied
after every driver reload. Connected to your network with auto-connect on, run *(root)*:

```bash
sh /data/local/tmp/rt/wifi_test.sh      # no patched driver needed; offline for a few minutes
```

Check: it ends with `ALL PASSED`. This was tested on Android 16 only.

### Run

Push your built driver as `/data/local/tmp/rt/wlan_montx.ko`, unlock the phone, then *(root)*:

```bash
sh /data/local/tmp/rt/run_bridge.sh 900 send      # this phone -> iPhone
sh /data/local/tmp/rt/run_bridge.sh 900 receive   # iPhone -> this phone
sh /data/local/tmp/rt/run_bridge.sh recover       # clean up after a run that was killed
```

The script loads the patched driver, runs the bridge, then restores the stock driver and Wi-Fi.
The number is how long it waits for a transfer; one already running is not cut off (hard cap 30
minutes more). It stops:

- a few seconds after Mosey logs the end of a transfer (also after a failed or declined one);
- at the time limit if no transfer has started;
- if `wlan0` connects, `system_server`'s Java heap passes 250,000 KB or its `ENOBUFS` errors pile
  up;
- if you create the file `/data/local/tmp/rt/stop`.

Only one run at a time is allowed.

Adapt these for your device before running:

- `input tap` coordinates for the Quick Share **Send** and **Receive** tabs. Check that the right
  tab opened.
- `FREQ=5745`: the channel Mosey picks depends on your country.
- The `WCNSS_qcom_cfg.ini` paths.
- The heap limit: compare with `dumpsys meminfo system_server` on your idle phone.

By default it keeps only counters and status in its logs. To diagnose a problem, create the file
`/data/local/tmp/rt/debug` first. It then also saves screenshots, packet headers of the AirDrop
connection (`tcp8770.pcap`, needs the phone's `tcpdump`), the system log (`session.log`) and a list
of every closed network connection (`destroyed.log`). **These contain personal data**; delete them
afterwards and never publish them unedited.

To see why a send is slow (with `debug` on):

```bash
adb shell su -c "'cat /data/local/tmp/rt/tcp8770.pcap'" > send.pcap
python3 tools/capture/tcp_stats.py send.pcap      # speed, resends, round trip, stalls
```

`bridge.log` also counts frames the phone dropped before the bridge read them.
`tools/radio_test/run_txbench.sh` measures the transmit path alone with broadcast frames (push it,
and `txbench`, to the same folder).

## Stage 9: Package it as a Magisk module

For the exact kernel the release was built for you can skip this stage: download the add-on zip
from Releases and run `bash module/assemble.sh <base-module-folder> <addon.zip>`. The rest of this
stage builds the zip from your own driver.

Do this only after stage 8 works. You need:

- a Mosey module folder you obtained yourself (stage 6), with `system/` and `sepolicy.rule`;
- `driver/wlan_tx/out/wlan_montx.ko` and `driver/wonder_module/out/wonder_mosey.ko`;
- the exact kernel the driver was built for, recorded from the phone.

```bash
adb shell cat /proc/version > device/proc_version.txt
CC=$NDK/toolchains/llvm/prebuilt/<host>/bin/aarch64-linux-android34-clang \
  bash module/package.sh <base-module-folder>        # -> module/mosey-edge30-v5.0.zip
```

Install the zip in the Magisk app and reboot. **Do not publish the zip.** The module refuses to
install or start on a kernel whose `/proc/version` differs.

The file lists in `package.sh` and `customize.sh` match the module folder used on this phone
(Mosey app under `system/product`, daemon under `system/vendor`); another base may need changes.
Change `FREQ`, the `WCNSS_qcom_cfg.ini` paths and the module ID as in stage 8.

The session script waits for each step instead of pausing for a fixed time (start about 7 s,
restore about 9 s). The signals it waits for were found on this phone and may differ on yours.
Measure them (`wifi_off`, `wifi_up` and the `/dev/wlan` check in `wifi_state.sh` and `load()`)
before trusting them: moving on too early inside a driver can panic the phone. Run several start
and stop cycles in a row and check the kernel log after each.

| Part | Job |
|---|---|
| `bridge/watcher.sh` | Starts a session while Quick Share is in front, ends it after you leave |
| `module/action.sh` | Switches the watcher off and on |
| `module/service.sh` | At boot: restores settings left by an interrupted session, starts the watcher |

Session logs are in `/data/adb/mosey/bridge`. Screenshots, captures and system logs are only kept
if you create a file named `debug` there.

One trap if you change these scripts: Android's services cannot write to files under `/data/adb`,
so `svc`, `cmd`, `am` and `settings` fail with "Failed transaction" if their output is redirected
there. Send output through a pipe.

## If it goes wrong

| Symptom | Try |
|---|---|
| Phone rebooted | Read `/sys/fs/pstore/` and `/data/system/dropbox/` |
| Android restarted, kernel did not | `system_server_crash` entries in dropbox; run `bridge/idle_test.sh` |
| Run ends with `ABORT` | Something is flooding the system; `destroyed.log` shows which sockets |
| Wi-Fi stays off or will not connect afterwards | `run_bridge.sh recover`, or reboot |
| Several entries for one iPhone | Stale entries: end the `com.google.android.gms.ui` process (the script does this) |
| "Sharing is in progress" with nothing running | A cut-off transfer; reboot |
| Peers appear, nothing is sent | Bridge not re-bound to the new `wonder0` |
| Monitor channel set fails | Use `montx_monchan`, not `iw` or `nl80211` |

## Reporting results for another device

Please include: model, SoC and Wi-Fi chip, kernel release, which stages passed, and the check
output. Remove MAC addresses, network names and device names first.
