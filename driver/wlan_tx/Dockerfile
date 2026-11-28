FROM ubuntu:24.04
RUN apt-get update && apt-get install -y wget ca-certificates gnupg build-essential bc bison flex libssl-dev libelf-dev python3 git kmod cpio rsync
RUN wget -qO /etc/apt/trusted.gpg.d/llvm.asc https://apt.llvm.org/llvm-snapshot.gpg.key && \
    echo "deb http://apt.llvm.org/noble/ llvm-toolchain-noble-21 main" > /etc/apt/sources.list.d/llvm.list && \
    apt-get update && apt-get install -y clang-21 lld-21 llvm-21
ENV PATH=/usr/lib/llvm-21/bin:$PATH
