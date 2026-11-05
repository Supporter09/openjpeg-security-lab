FROM --platform=linux/amd64 ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Etc/UTC

# Layer 1: System essentials & build toolchain
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    cmake \
    ninja-build \
    git \
    curl \
    wget \
    ca-certificates \
    pkg-config \
    zlib1g-dev \
    libtiff-dev \
    libwebp-dev \
    libzstd-dev \
    liblcms2-dev \
    python3 \
    bc \
    file \
    xxd \
    procps \
    && rm -rf /var/lib/apt/lists/*

# Layer 2: Security & Analysis Tools (Clang with ASan/UBSan, AFL++, Cppcheck, Valgrind)
RUN apt-get update && apt-get install -y --no-install-recommends \
    clang \
    clang-tools \
    llvm \
    lld \
    afl++ \
    cppcheck \
    valgrind \
    && rm -rf /var/lib/apt/lists/*

# Layer 3: Build and install Radamsa from official repository
RUN git clone --depth 1 https://gitlab.com/akihe/radamsa.git /tmp/radamsa && \
    make -C /tmp/radamsa && \
    make -C /tmp/radamsa install && \
    rm -rf /tmp/radamsa

WORKDIR /workspace

CMD ["/bin/bash"]
