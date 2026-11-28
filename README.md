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
| iPhone → Edge 30 | 24,111,176 byte video | 16.4 s from start to end (~1.5 MB/s) | 28 Nov |
| iPhone → Edge 30 | the same video | 16.6 s; both received copies have the same checksum | 29 Nov |

That is two runs in each direction, all with one iPhone. The 29 November runs used the current
`wonder_mosey` source. The iPhone must be awake with AirDrop set to **Everyone**.

It only works while `bridge/run_bridge.sh` is running. Nothing is packaged for normal use.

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

Android's Wi-Fi stays **on but not connected** to any network. You lose Wi-Fi internet while
sharing.

## Layout

| Path | Contents |
|---|---|
| [`REPRODUCING.md`](REPRODUCING.md) | **How this was done, step by step, for trying other devices** |
| `driver/wlan_tx/` | Build environment and patch scripts for `wlan.ko` |
| `driver/wonder_module/` | Virtual PHY source, build script and lifecycle test |
| `bridge/` | Userspace bridge, run script and idle test |
| `tools/` | Radio test and capture tools, symbol extraction |
| `module/` | The `service.sh` and `sepolicy.rule` used on this phone |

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

- Wi-Fi auto-connect has to be turned off by hand before running.
- Larger Edge 30 → iPhone transfers are untested.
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
