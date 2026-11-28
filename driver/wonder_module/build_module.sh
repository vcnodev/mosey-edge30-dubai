#!/bin/bash
# Build wonder_mosey.ko. Run from the project root, on the host:
#
#   docker build -t wonder-builder driver/wonder_module
#   bash driver/wonder_module/build_module.sh
#
# Needs device/device.config, device/Module.symvers and a git clone of your
# kernel in upstream/kernel. The kernel is checked out afresh inside the Docker
# volume "wonderbuild", so your tree is not touched (this also avoids the file
# name clashes a case-insensitive macOS disk causes).
# Output: driver/wonder_module/out/wonder_mosey.ko
set -euo pipefail

if [ "${1:-}" != --in-container ]; then
  P=$PWD
  [ -d "$P/upstream/kernel/.git" ] || { echo "run from the project root (upstream/kernel/.git not found)"; exit 1; }
  mkdir -p "$P/driver/wonder_module/out"
  exec docker run --rm -v wonderbuild:/w \
    -v "$P/driver/wonder_module":/src:ro -v "$P/driver/wonder_module/out":/out \
    -v "$P/device":/device:ro -v "$P/upstream/kernel/.git":/repo:ro \
    wonder-builder bash /src/build_module.sh --in-container
fi

export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- LLVM=1 LLVM_IAS=1 CC=clang LD=ld.lld
git config --global --add safe.directory '*'
[ -d /w/kernel ] || git clone -q --shared /repo /w/kernel
mkdir -p /w/kout
cp /device/device.config /w/kout/.config
make -s -C /w/kernel O=/w/kout olddefconfig
make -s -C /w/kernel O=/w/kout -j"$(nproc)" modules_prepare
cp /device/Module.symvers /w/kout/Module.symvers
rm -rf /w/module
mkdir -p /w/module
cp /src/wonder_mosey.c /src/Makefile /w/module/
make -C /w/kout M=/w/module modules 2>&1 | tee /w/build.log
# modversions: an unresolved symbol would only fail later, at insmod
if grep -q 'undefined!' /w/build.log; then echo "unresolved symbols, see above"; exit 1; fi
cp /w/module/wonder_mosey.ko /out/
echo "built driver/wonder_module/out/wonder_mosey.ko"
