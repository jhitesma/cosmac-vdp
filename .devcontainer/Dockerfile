# Dev container for cosmac-vdp: RP2350 firmware, the JavaScript reference
# model, host tests, and (later) the card's schematic and PCB in KiCad.
# Ubuntu 24.04 so KiCad's Python module (pcbnew) matches the system python3.
FROM mcr.microsoft.com/devcontainers/base:ubuntu-24.04

ARG KICAD_PPA=kicad/kicad-10.0-releases
# 2.3.1 is the first Pico SDK release with the waveshare_core2350b board.
ARG PICO_SDK_TAG=2.3.1
ARG PICOTOOL_TAG=2.3.1
# Raspberry Pi's OpenOCD fork: upstream OpenOCD 0.12 has no RP2350 support.
ARG OPENOCD_BRANCH=sdk-2.0.0

# Base tools, the ARM toolchain, host C compiler, SVG rendering, serial
# terminals, and build dependencies for picotool and OpenOCD.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      python3 python3-pip python3-venv python3-dev python3-pil \
      make curl unzip jq git pkg-config \
      gcc g++ libc6-dev cmake ninja-build \
      gcc-arm-none-eabi libnewlib-arm-none-eabi libstdc++-arm-none-eabi-newlib \
      gdb-multiarch libusb-1.0-0-dev libhidapi-dev \
      autoconf automake libtool texinfo \
      librsvg2-bin poppler-utils minicom picocom ffmpeg \
      xvfb xauth imagemagick \
 && rm -rf /var/lib/apt/lists/*

# KiCad from the official PPA (kicad-cli, pcbnew, symbol and footprint
# libraries) for the card's schematic and PCB. 3D models left out.
RUN apt-get update \
 && apt-get install -y --no-install-recommends software-properties-common gpg-agent \
 && add-apt-repository -y "ppa:${KICAD_PPA}" \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      kicad kicad-symbols kicad-footprints kicad-templates \
 && rm -rf /var/lib/apt/lists/*

# Pico SDK with TinyUSB (USB serial). mbedtls is only for signed images.
RUN git clone --depth 1 -b "${PICO_SDK_TAG}" https://github.com/raspberrypi/pico-sdk.git /opt/pico-sdk \
 && git -C /opt/pico-sdk submodule update --init --depth 1 lib/tinyusb
ENV PICO_SDK_PATH=/opt/pico-sdk

# picotool, prebuilt so SDK builds don't fetch and compile it on first use.
RUN git clone --depth 1 -b "${PICOTOOL_TAG}" https://github.com/raspberrypi/picotool.git /tmp/picotool \
 && cmake -S /tmp/picotool -B /tmp/picotool/build -G Ninja -DCMAKE_BUILD_TYPE=Release \
      -DPICOTOOL_FLAT_INSTALL=1 -DCMAKE_INSTALL_PREFIX=/opt/picotool \
 && ninja -C /tmp/picotool/build install \
 && ln -s /opt/picotool/picotool/picotool /usr/local/bin/picotool \
 && mkdir -p /etc/udev/rules.d \
 && install -m 644 /tmp/picotool/udev/60-picotool.rules /etc/udev/rules.d/ \
 && rm -rf /tmp/picotool
ENV picotool_DIR=/opt/picotool/picotool

# OpenOCD (Raspberry Pi fork) for SWD flashing and debugging with a Debug
# Probe or a Pico running debugprobe. Only the jimtcl submodule is needed.
RUN git clone --depth 1 -b "${OPENOCD_BRANCH}" https://github.com/raspberrypi/openocd.git /tmp/openocd \
 && cd /tmp/openocd \
 && git submodule update --init --depth 1 jimtcl \
 && ./bootstrap nosubmodule \
 && ./configure --prefix=/usr/local --disable-werror --enable-cmsis-dap --enable-internal-jimtcl \
 && make -j"$(nproc)" && make install \
 && cd / && rm -rf /tmp/openocd

# Rust for tools/vdp-bench (the bench app): Linux, and Windows .exe by
# cross-compiling with MinGW. Its GUI needs udev, xkbcommon and GL headers;
# Mesa's software GL lets it run under Xvfb for screenshots.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      mingw-w64 libudev-dev libxkbcommon-dev libgl-dev libgl1-mesa-dri libegl1 \
 && rm -rf /var/lib/apt/lists/*
ENV RUSTUP_HOME=/usr/local/rustup CARGO_HOME=/usr/local/cargo PATH=/usr/local/cargo/bin:$PATH
RUN curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --no-modify-path \
      --target x86_64-pc-windows-gnu \
 && chmod -R a+w /usr/local/rustup /usr/local/cargo
