#!/bin/bash
# Parameters:
# $1 - SOURCE_kernel: kernel source path
# $2 - LINUX_CONFIG: kernel configuration file name
# $3 - USE_CROSS_COMPILE: cross-compiler prefix
# $4 - CHIP_ARCH: chip architecture
compile_kernel() {
    local SOURCE_kernel=$1
    local LINUX_CONFIG=$2
    local USE_CROSS_COMPILE=$3
    local CHIP_ARCH=$4
    # Print all parameters
    echo "SOURCE_kernel=$SOURCE_kernel"
    echo "LINUX_CONFIG=$LINUX_CONFIG"
    echo "USE_CROSS_COMPILE=$USE_CROSS_COMPILE"
    echo "CHIP_ARCH=$CHIP_ARCH"

    if [ $CHIP_ARCH == "riscv64" ]; then
        CHIP_ARCH="riscv"
    fi
    
    cd $SOURCE_kernel
    # Pass an empty LOCALVERSION to suppress the scm suffix from scripts/setlocalversion (-g<hash>/-dirty/+)
    export LOCALVERSION=
    if [ ! -f .scmversion ]; then
        touch .scmversion
        # Remove the old kernel.release to force make to recompute the version with the new .scmversion
        rm -f include/config/kernel.release
    fi
    make $LINUX_CONFIG CROSS_COMPILE=$USE_CROSS_COMPILE ARCH=${CHIP_ARCH}
    make -j$(nproc) CROSS_COMPILE=$USE_CROSS_COMPILE ARCH=${CHIP_ARCH}

    if [ -d bsp/modules/gpu ]; then
        export srctree=$(pwd)
        make -j$(nproc) CROSS_COMPILE=$USE_CROSS_COMPILE ARCH=${CHIP_ARCH} -C bsp/modules/gpu M=bsp/modules/gpu
    fi
    exit_if_last_error
    echo "kernel compile success"
}
