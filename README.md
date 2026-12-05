# mosey-edge30-dubai

Experimental AirDrop ↔ Quick Share on the **Motorola Edge 30** (`dubai`, Snapdragon 778G+,
Qualcomm WCN6750), using Google's **Mosey** extension, a patched `qcacld` Wi-Fi driver and a
userspace AWDL bridge. Root required.

> **Research code. Not for daily use.** It removes safety checks from the Wi-Fi driver and adds
> debug hooks. It can panic your phone. Use at your own risk.

## Status (29 November 2026)

| Direction | File | Time | Date |
|---|---|---|---|
| Edge 30 → iPhone | 112,302 byte screenshot | 5.7 s from send to complete, including accepting | 28 Nov |
| Edge 30 → iPhone | the same screenshot | 9.2 s, of which about 3.6 s waiting for accept | 29 Nov |
| Edge 30 → iPhone | 24,111,176 byte video | 78 s including accepting (~300 KB/s) | 29 Nov |
| iPhone → Edge 30 | the same video | 16.4 s from start to end (~1.5 MB/s) | 28 Nov |
| iPhone → Edge 30 | the same video | 16.6 s | 29 Nov |
| iPhone → Edge 30 | the same video | 18.7 s (~1.3 MB/s) | 29 Nov |

All with one iPhone. The three received copies have the same checksum. The iPhone must be awake
with AirDrop set to **Everyone**.

**Sending is much slower than receiving, and less steady.** In one earlier attempt a large send
crawled at roughly 20–45 KB/s until the iPhone closed the connection after about 6 minutes. The
cause is unknown. Measured on the successful 24 MB send: 4.1% of TCP segments resent, typical
round trip 36 ms, no frames dropped on the phone. Broadcast frames through the same transmit path
reach about 550 KB/s.

### As a Magisk module

A send and a receive both worked with no computer attached, using the module, including after the
start-up was made faster (sizes and speeds were not logged). With it:

- Opening Quick Share starts a session: Wi-Fi disconnects, and after about **7 s** (up to about
  12 s) a notification says the phone is ready for Apple devices.
- Leaving Quick Share ends it: Wi-Fi is back after a 60 s grace period plus about 9 s (28 s once, when the phone was slow to
  rejoin the router). A running
  transfer is not cut off.
- The Magisk **Action** button switches this off and on. It is on by default.

**Download:** [`mosey-edge30-v5.0-addon.zip`](https://github.com/vcnodev/mosey-edge30-dubai/releases/latest)
from the Releases page (5.7 MB). It holds only this project's files: the scripts, the patched Wi-Fi
driver and the bridge. It is not installable by itself, because the Google Mosey app and the vendor
daemon are not redistributed here. Merge it with a Mosey module you obtained yourself (stage 6 of
[`REPRODUCING.md`](REPRODUCING.md)):

```bash
bash module/assemble.sh <your-mosey-module-folder> mosey-edge30-v5.0-addon.zip
```

That writes a flashable `mosey-edge30-v5.0.zip`. Install it in the Magisk app and reboot. Keep it
to yourself: it contains Google's and your vendor's binaries.

The driver in the add-on is built for **one exact kernel**, `5.4.302-moto-g678598486e6a` (Edge 30,
PixelOS Android 16). The installer refuses any other kernel. For another kernel or phone you
rebuild the driver (stages 1–5) and package it with `module/package.sh` (stage 9).

## Tested environment

| | |
|---|---|
| Model | Motorola Edge 30, XT2203-1 |
| OS | PixelOS Android 16 (`BP4A.251205.006`) |
| Kernel | `5.4.302-moto-g678598486e6a`, Clang 21, LTO + CFI + MODVERSIONS |
| Root | Magisk 31.1 |
| Mosey app | build 16753 (`1.0.884643880`) |
| Google Play services | 26.45.31 |

## How it fits together

```
 Quick Share (Play services)
        │ binds
 MoseyApp ──► mosey_server ──► wonder0   (dummy interface, wonder_mosey.ko)
                    │             │ ▲
                  mosey0          │ │   bridge/mosey_bridge.c
                (IPv6 data)       ▼ │
                           send: wlan0 (patched wlan.ko hook)
                        receive: mon0  (monitor interface beside wlan0)
```

Android's Wi-Fi stays **on but not connected** to any network. The run script disconnects and
blocks auto-join by itself, then restores Wi-Fi as it was. You lose Wi-Fi internet while sharing.

## Layout

| Path | Contents |
|---|---|
| [`REPRODUCING.md`](REPRODUCING.md) | **How this was done, step by step, for trying other devices** |
| `driver/wlan_tx/` | Build environment and patch scripts for `wlan.ko` |
| `driver/wonder_module/` | Virtual PHY source, build script and lifecycle test |
| `bridge/` | Userspace bridge, run script, Quick Share watcher, Wi-Fi handling and tests |
| `tools/` | Radio test and capture tools, symbol extraction |
| `module/` | Magisk module scripts, `assemble.sh` (merge the release add-on with your Mosey module) and `package.sh` (build from source) |

## Not included

Google's `mosey_server`, `libmosey_daemon_ffi.so` and the MoseyApp APKs are **not**
redistributed here, nor are firmware images, vendor modules or the kernel tree.
Get them from their original sources.

## Fixed: Android running out of memory

Bridge versions before 29 November 2026 could crash `system_server` (Java heap exhausted in
`NetworkStatsService`, with `SkDestroyListener ... ENOBUFS` in the log). Whenever `wonder0` was
down, the bridge's loop spun on an unread socket error and called `if_nametoindex()` on each pass,
creating and closing tens of thousands of sockets per second. `bridge/idle_test.sh` checks for it
without any radio. **Update if you copied an earlier version.**

## Known issues

- Sending is slow, and one large send failed (see Status).
- With the module on, **Wi-Fi drops every time Quick Share is opened**, also for sharing with
  Android devices. Switch it off with the Action button first.
- The module checks the screen every 3 s; its battery cost has not been measured. Sharing started
  from another app's share sheet has not been tried.
- If a run is killed outright or the phone reboots mid-run, "Wi-Fi scanning always available"
  stays off until you run `run_bridge.sh recover` or complete another run.
- A transfer cut off mid-way can leave Quick Share saying "Sharing is in progress". A reboot
  cleared it.
- Not tested: reliability over repeated runs, battery use, regulatory behaviour on other channels.

## Legal

You are responsible for following your local radio regulations. Only transmit to devices and
networks you own or have permission to test. Not affiliated with or endorsed by Google, Apple,
Motorola or Qualcomm; all trademarks belong to their owners.

## Credits and licence

- [thelok1s/mosey-extended](https://github.com/thelok1s/mosey-extended) (GPL-2.0): identified
  `mosey_server` and the `wonder` interface; the starting point for this work.
- [DanielNappa/ring-around-the-mosey](https://github.com/DanielNappa/ring-around-the-mosey)
  (Apache-2.0): showed that starting `ExternalSharingService` makes Play services use it.

GPL-2.0, see [`LICENSE`](LICENSE). The driver patches modify Qualcomm's `qcacld-3.0` and
`qca-wifi-host-cmn`, which keep their own licence headers.
