FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y \
    build-essential \
    bc \
    bison \
    flex \
    libssl-dev \
    libelf-dev \
    python3 \
    git \
    curl \
    gcc-aarch64-linux-gnu \
    binutils-aarch64-linux-gnu \
    clang-14 \
    lld-14 \
    llvm-14 \
    kmod \
    && rm -rf /var/lib/apt/lists/*

RUN ln -sf /usr/bin/clang-14 /usr/bin/clang && \
    ln -sf /usr/bin/lld-14 /usr/bin/lld && \
    ln -sf /usr/bin/lld-14 /usr/bin/ld.lld && \
    ln -sf /usr/bin/llvm-ar-14 /usr/bin/llvm-ar && \
    ln -sf /usr/bin/llvm-nm-14 /usr/bin/llvm-nm && \
    ln -sf /usr/bin/llvm-objcopy-14 /usr/bin/llvm-objcopy && \
    ln -sf /usr/bin/llvm-objdump-14 /usr/bin/llvm-objdump && \
    ln -sf /usr/bin/llvm-readelf-14 /usr/bin/llvm-readelf && \
    ln -sf /usr/bin/llvm-strip-14 /usr/bin/llvm-strip

WORKDIR /workspace
CMD ["/bin/bash"]
