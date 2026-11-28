#!/bin/bash
set -e

cd /workspace/upstream/kernel

echo "=== 1. Preparing kernel configuration ==="
cp /workspace/device/device.config .config
cp /workspace/device/Module.symvers Module.symvers

export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
export CC=clang
export LLVM=1
export LLVM_IAS=1

echo "=== 2. Running make olddefconfig ==="
make olddefconfig

echo "=== 3. Checking vermagic configuration ==="
./scripts/setlocalversion .

echo "=== 4. Running make modules_prepare ==="
make -j$(nproc) modules_prepare

echo "=== 5. Compiling wonder_mosey.ko ==="
cd /workspace/driver/wonder_module
make -C /workspace/upstream/kernel M=/workspace/driver/wonder_module modules

echo "=== 6. Build completed ==="
ls -lh /workspace/driver/wonder_module/wonder_mosey.ko
modinfo /workspace/driver/wonder_module/wonder_mosey.ko
