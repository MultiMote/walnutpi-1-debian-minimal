
FROM ubuntu:22.04

# Install software non-interactively
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && \
    apt-get install -y \
    gcc-aarch64-linux-gnu \
    gawk \
    gcc-arm-none-eabi \
    cmake \
    debian-archive-keyring \
    curl \
    wget \
    gpg \
    whiptail \
    bc \
    qemu-user-static \
    debootstrap \
    kpartx \
    git \
    bison \
    flex \
    swig \
    libssl-dev \
    device-tree-compiler \
    u-boot-tools \
    make \
    python3 \
    python3-dev \
    python3-setuptools \
    python3-pip \
    sudo \
    libpam-runtime \
    dosfstools \
    parted  \
    build-essential \
    xz-utils && \
    apt-get clean && rm -rf /var/lib/apt/lists/*

# Create user pi with password pi
RUN useradd -m -s /bin/bash pi && \
echo "pi:pi" | chpasswd

# The pi user does not need a password to run sudo
RUN mkdir -p /etc/sudoers.d
RUN echo "pi ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/pi && \
    chmod 0440 /etc/sudoers.d/pi

# To remove pip installation restrictions
RUN LIB_DIR="/usr/lib" && \
    FILE_NAME="EXTERNALLY-MANAGED" && \
    find $LIB_DIR -type f -name "$FILE_NAME"  -delete

RUN pip3 install setuptools
