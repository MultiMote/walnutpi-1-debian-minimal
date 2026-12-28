#!/bin/bash

# Compile ARM Trusted Firmware
# Parameters:
# $1: PATH_SOURCE - source path
# $2: ATF_GIT - ATF Git repository URL
# $3: ATF_BRANCH - ATF branch name
# $4: ATF_PLAT - ATF platform configuration
# $5: USE_CROSS_COMPILE - cross-compiler prefix
compile_atf() {
    local PATH_SOURCE=$1
    local ATF_GIT=$2
    local ATF_BRANCH=$3
    local ATF_PLAT=$4
    local USE_CROSS_COMPILE=$5

    # Print all passed parameter values
    echo "<atf> PATH_SOURCE: $PATH_SOURCE"
    echo "<atf> ATF_GIT: $ATF_GIT"
    echo "<atf> ATF_BRANCH: $ATF_BRANCH"
    echo "<atf> ATF_PLAT: $ATF_PLAT"
    echo "<atf> USE_CROSS_COMPILE: $USE_CROSS_COMPILE"
    
    cd $PATH_SOURCE
    echo $ATF_GIT
    local dirname="${PATH_SOURCE}/$(basename "$ATF_GIT" .git)"
    # Clone only if the dirname path does not exist
    if [ ! -d $dirname ]; then
        git clone $ATF_GIT
    fi
    cd $dirname
    git checkout $ATF_BRANCH
    run_as_user make PLAT=$ATF_PLAT DEBUG=1 bl31 CROSS_COMPILE=$USE_CROSS_COMPILE
    exit_if_last_error
}

# Compile U-Boot
# $1: PATH_SOURCE - source path
# $2: UBOOT_GIT - U-Boot Git repository URL
# $3: UBOOT_BRANCH - U-Boot branch name
# $4: UBOOT_CONFIG - U-Boot configuration
# $5: USE_CROSS_COMPILE - cross-compiler prefix
# $6: ATF_PLAT - ATF platform configuration (optional)
compile_uboot() {
    local PATH_SOURCE=$1
    local UBOOT_GIT=$2
    local UBOOT_BRANCH=$3
    local UBOOT_CONFIG=$4
    local USE_CROSS_COMPILE=$5
    local ATF_PLAT=$6
    # Print all passed parameter values
    
    echo "<uboot> PATH_SOURCE: $PATH_SOURCE"
    echo "<uboot> UBOOT_GIT: $UBOOT_GIT"
    echo "<uboot> UBOOT_BRANCH: $UBOOT_BRANCH"
    echo "<uboot> UBOOT_CONFIG: $UBOOT_CONFIG"
    echo "<uboot> USE_CROSS_COMPILE: $USE_CROSS_COMPILE"
    echo "<uboot> ATF_PLAT: $ATF_PLAT"


    cd $PATH_SOURCE
    local dirname="${PATH_SOURCE}/$(basename "$UBOOT_GIT" .git)-$UBOOT_BRANCH"
    clone_branch $UBOOT_GIT $UBOOT_BRANCH $dirname
    cd $dirname

    # SWIG 4.3+ changed SWIG_Python_AppendOutput to take an extra argument.
    # The version-independent SWIG_AppendOutput macro works with both old and
    # new SWIG releases (same fix as newer upstream U-Boot).
    local pylibfdt_dir="scripts/dtc/pylibfdt"
    if [ -f "$pylibfdt_dir/libfdt.i_shipped" ]; then
        sed -i 's/SWIG_Python_AppendOutput(/SWIG_AppendOutput(/g' \
            "$pylibfdt_dir/libfdt.i_shipped"
        rm -f "$pylibfdt_dir/libfdt.i" \
              "$pylibfdt_dir/libfdt_wrap.c" \
              "$pylibfdt_dir/_libfdt.so" \
              "$pylibfdt_dir/libfdt.py"
    fi

    make $UBOOT_CONFIG
    
    # If ATF_PLAT is provided, build with the BL31 parameter; otherwise build directly with CROSS_COMPILE
    if [ -n "$ATF_PLAT" ]; then
        make BL31=../arm-trusted-firmware/build/$ATF_PLAT/debug/bl31.bin \
        CROSS_COMPILE=$USE_CROSS_COMPILE
    else
        make CROSS_COMPILE=$USE_CROSS_COMPILE
    fi
    
    exit_if_last_error
}