#!/usr/bin/env python3
"""Write a Module.symvers from the symbol CRCs a stock .ko imports.

Usage: extract_symvers.py wlan.ko > Module.symvers

Only symbols that the given module imports are listed. A patch that calls
anything else needs that symbol's CRC from another module or a full kernel build.
"""
import struct
import sys


def imports(path):
    data = open(path, "rb").read()
    if data[:5] != b"\x7fELF\x02":
        sys.exit("not a 64-bit ELF module")
    shoff = struct.unpack_from("<Q", data, 0x28)[0]
    entsize, count, strndx = struct.unpack_from("<HHH", data, 0x3A)
    sections = [struct.unpack_from("<IIQQQQIIQQ", data, shoff + i * entsize)
                for i in range(count)]
    names = sections[strndx][4]
    for sec in sections:
        start = names + sec[0]
        if data[start:data.index(b"\0", start)] == b"__versions":
            for off in range(sec[4], sec[4] + sec[5], 64):
                crc = struct.unpack_from("<Q", data, off)[0]
                name = data[off + 8:off + 64].split(b"\0")[0].decode()
                yield name, crc
            return
    sys.exit("no __versions section (CONFIG_MODVERSIONS off?)")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    for name, crc in imports(sys.argv[1]):
        print(f"0x{crc:08x}\t{name}\tvmlinux\tEXPORT_SYMBOL")
