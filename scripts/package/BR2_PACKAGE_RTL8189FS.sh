#!/bin/bash

# Output the compiled ko modules to the linux source path
# 1 Path used to download this package source
# 2 linux source path
# 3 cross-compiler path
# 4 architecture
PATH_SOURCE=$1
SOURCE_kernel=$2
CROSS_COMPILE=$3
ARCH=$4

echo "Compiling RTL8189FS driver module"
echo "PATH_SOURCE=$PATH_SOURCE"
echo "SOURCE_kernel=$SOURCE_kernel"
echo "CROSS_COMPILE=$CROSS_COMPILE"
echo "ARCH=$ARCH"

if [ "$ARCH" == "riscv64" ]; then
    ARCH="riscv"
fi

PACKAGE_PATH="${PATH_SOURCE}/rtl8189fs"
if [ ! -d "$PACKAGE_PATH" ]; then
    git clone https://github.com/jwrdegoede/rtl8189ES_linux.git "$PACKAGE_PATH"
    cd "$PACKAGE_PATH"
    git checkout 5d523593f41c0b8d723c6aa86b217ee1d0965786
fi

# Apply patch: disable CONFIG_CONCURRENT_MODE
# Check whether line 26 is the target line and replace it if so
cd "$PACKAGE_PATH"
line_26=$(sed -n '26p' Makefile 2>/dev/null)
if [ "$line_26" = "EXTRA_CFLAGS += -DCONFIG_CONCURRENT_MODE" ]; then
    echo "Applying patch to disable CONFIG_CONCURRENT_MODE..."
    if sed -i '26s/^EXTRA_CFLAGS += -DCONFIG_CONCURRENT_MODE$/# EXTRA_CFLAGS += -DCONFIG_CONCURRENT_MODE/' Makefile; then
        echo "Patch applied successfully"
    else
        echo "Warning: failed to apply patch"
        exit 1
    fi
else
    echo "Patch already exists"
fi

cd "$PACKAGE_PATH"
# make -C $SOURCE_kernel \
#     ARCH=$ARCH \
#     CROSS_COMPILE=$CROSS_COMPILE \
#     M=$(pwd) \
#     clean
make -C $SOURCE_kernel \
    ARCH=$ARCH \
    CROSS_COMPILE=$CROSS_COMPILE \
    M=$(pwd) \
    CONFIG_RTL8189FS=m \
    CONFIG_LITTLE_ENDIAN=m \
    CONFIG_RTW_DEBUG=n \
    modules -j$(nproc)
cp "$PACKAGE_PATH/8189fs.ko" "$SOURCE_kernel/"