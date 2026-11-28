#!/usr/bin/env python3
"""Summarise the phone -> peer direction of AirDrop TCP connections.

Usage: tcp_stats.py capture.pcap [port]

Reads a capture made with `tcpdump -i any` (Linux cooked v2, headers are enough),
IPv6 only. "Peer" is the side that listens on `port` (8770).
"""
import struct
import sys
from collections import defaultdict

SLL2_LEN = 20


def packets(path):
    data = open(path, "rb").read()
    magic = data[:4]
    end = "<" if magic == b"\xd4\xc3\xb2\xa1" else ">"
    linktype = struct.unpack_from(end + "I", data, 20)[0]
    if linktype != 276:
        sys.exit("expected a Linux cooked v2 capture (tcpdump -i any), got linktype %d" % linktype)
    off = 24
    while off + 16 <= len(data):
        sec, usec, caplen, _ = struct.unpack_from(end + "IIII", data, off)
        off += 16
        yield sec + usec / 1e6, data[off:off + caplen]
        off += caplen


def window_scale(options):
    i = 0
    while i < len(options):
        kind = options[i]
        if kind == 0:
            break
        if kind == 1:
            i += 1
            continue
        if i + 1 >= len(options) or options[i + 1] < 2:
            break
        if kind == 3:
            return options[i + 2]
        i += options[i + 1]
    return 0


def parse(path, port):
    conns = defaultdict(list)
    for ts, frame in packets(path):
        ip = frame[SLL2_LEN:]
        if len(ip) < 60 or ip[0] >> 4 != 6 or ip[6] != 6:
            continue
        plen = struct.unpack_from(">H", ip, 4)[0]
        tcp = ip[40:]
        sport, dport, seq, ack = struct.unpack_from(">HHII", tcp, 0)
        hlen = (tcp[12] >> 4) * 4
        flags = tcp[13]
        window = struct.unpack_from(">H", tcp, 14)[0]
        if dport == port:
            key, out = sport, True
        elif sport == port:
            key, out = dport, False
        else:
            continue
        conns[key].append((ts, out, seq, ack, flags, window, plen - hlen, tcp[20:hlen]))
    return conns


def report(key, segs):
    isn = next((s[2] for s in segs if s[1]), 0)
    rel = lambda n: (n - isn) & 0xFFFFFFFF
    scale = next((window_scale(s[7]) for s in segs if not s[1] and s[4] & 0x02), 0)

    start = segs[0][0]
    highest = sent = retrans = 0
    retrans_segs = data_segs = 0
    acked = 0
    pending = {}          # end sequence -> time first sent
    rtts, stalls, windows = [], [], []
    last_progress = None
    buckets = defaultdict(int)
    for ts, out, seq, ack, flags, window, length, _ in segs:
        if out and length > 0:
            data_segs += 1
            sent += length
            end = rel(seq) + length
            if end <= highest:
                retrans_segs += 1
                retrans += length
                pending.pop(end, None)      # ambiguous for timing
            else:
                highest = end
                pending[end] = ts
            if last_progress is None:
                last_progress = ts
        elif not out and flags & 0x10:
            value = rel(ack)
            if value > 0x7FFFFFFF:
                continue
            if not flags & 0x02:
                windows.append(window << scale)
            if value > acked:
                if last_progress is not None and ts - last_progress > 1.0 and highest > acked:
                    stalls.append((last_progress - start, ts - last_progress))
                buckets[int((ts - start) // 10)] += value - acked
                acked = value
                last_progress = ts
                for e in [e for e in pending if e <= value]:
                    rtts.append(ts - pending.pop(e))

    if data_segs < 20:
        return
    duration = segs[-1][0] - start
    print("connection from local port %d: %.1f s" % (key, duration))
    print("  acknowledged by peer: %d bytes (%.1f KB/s)" % (acked, acked / duration / 1024))
    print("  sent: %d bytes in %d segments, retransmitted %.1f%% of segments"
          % (sent, data_segs, 100 * retrans_segs / data_segs))
    if rtts:
        r = sorted(rtts)
        print("  round trip ms: median %.0f, 90th %.0f, max %.0f"
              % (1000 * r[len(r) // 2], 1000 * r[int(len(r) * 0.9)], 1000 * r[-1]))
    if windows:
        w = sorted(windows)
        print("  peer receive window bytes: min %d, median %d" % (w[0], w[len(w) // 2]))
    total = sum(d for _, d in stalls)
    print("  stalls over 1 s with data outstanding: %d, %.0f s in total" % (len(stalls), total))
    for at, length in sorted(stalls, key=lambda s: -s[1])[:5]:
        print("    at %6.1f s for %.1f s" % (at, length))
    print("  KB/s in each 10 s: " + " ".join(
        "%.0f" % (buckets.get(i, 0) / 10 / 1024) for i in range(int(duration // 10) + 1)))


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    port = int(sys.argv[2]) if len(sys.argv) > 2 else 8770
    conns = parse(sys.argv[1], port)
    if not conns:
        print("no TCP packets for port %d" % port)
    for key, segs in conns.items():
        report(key, segs)


if __name__ == "__main__":
    main()
