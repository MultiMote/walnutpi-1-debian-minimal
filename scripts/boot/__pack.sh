#!/bin/bash

readonly BOOT_DEB_DIR="${PATH_PROJECT_DIR}/scripts/boot/deb"

# Safely read a key=value entry from config.txt without executing it as shell.
# $1: config file path
# $2: key name
_config_value() {
    local file=$1
    local key=$2
    awk -v key="$key" '
        /^[[:space:]]*#/ { next }
        {
            line = $0
            sub(/^[[:space:]]+/, "", line)
            pos = index(line, "=")
            if (pos == 0) next
            k = substr(line, 1, pos - 1)
            sub(/[[:space:]]+$/, "", k)
            if (k != key) next
            v = substr(line, pos + 1)
            sub(/^[[:space:]]+/, "", v)
            sub(/[[:space:]]+$/, "", v)
            val = v
        }
        END { print val }
    ' "$file"
}

_pack_as_boot_deb(){
    local path_package=$1
    local part_name=$2
    local package_desc=$3
    local BOARD_NAME=$4
    local SYTERKIT_BRANCH=$5
    local UBOOT_BRANCH=$6
    local ENTER_board_name=$7
    local OUTDIR_boot_package=$8
    local CHIP_ARCH=$9
    
    local package_name="$part_name-${BOARD_NAME}-${SYTERKIT_BRANCH}${UBOOT_BRANCH}"
    local control_file=$path_package/DEBIAN/control
    
    if [ ! -d $path_package/DEBIAN ];then
        mkdir -p $path_package/DEBIAN
    fi
    
    # Read version information
    local deb_version
    deb_version=$(_config_value "${ENTER_board_name}/config.txt" "version")
    
    cd $path_package
    local size=$(du -sk --exclude=DEBIAN . | cut -f1)
    
    cat << EOF > $control_file
Package: ${package_name}
Description: ${package_desc}
Maintainer: walnutpi-build
Version: ${deb_version}
Section: free
Priority: optional
Installed-Size: ${size}
Architecture: ${CHIP_ARCH}
EOF
    local DEB_PACKAGE_NAME="${package_name}_${deb_version}_${CHIP_ARCH}.deb"
    echo "Creating deb package ${DEB_PACKAGE_NAME}"
    dpkg-deb -Zgzip -b "$path_package" "${OUTDIR_boot_package}/${DEB_PACKAGE_NAME}"
}

# Package the config.txt file
# $1: PATH_TMP - temporary directory path
# $2: ENTER_board_name - board configuration directory path
# $3: OUTDIR_boot_package - output directory
# $4: CHIP_ARCH - chip architecture
pack_config_txt() {
    local PATH_TMP=$1
    local ENTER_board_name=$2
    local OUTDIR_boot_package=$3
    local CHIP_ARCH=$4
    
    local path_tmp_package_configtxt="${PATH_TMP}/boot-configtxt-$(basename ${ENTER_board_name})"
    if [ -d $path_tmp_package_configtxt ]; then
        rm -r $path_tmp_package_configtxt
    fi
    mkdir -p $path_tmp_package_configtxt
    
    local path_board_tmp_boot="/tmp-boot/boot-configtxt"
    local path_tmp_boot=${path_tmp_package_configtxt}${path_board_tmp_boot}
    mkdir -p $path_tmp_boot
    
    cp ${ENTER_board_name}/config.txt $path_tmp_boot
    
    local postinst_file=$path_tmp_package_configtxt/DEBIAN/postinst
    if [ ! -d $path_tmp_package_configtxt/DEBIAN ];then
        mkdir $path_tmp_package_configtxt/DEBIAN
    fi
    
    cp ${BOOT_DEB_DIR}/config-txt-postinst.sh $postinst_file
    chmod 755 $postinst_file
    
    # BOARD_NAME, SYTERKIT_BRANCH and UBOOT_BRANCH come from board.conf
    local BOARD_NAME_VAR="$BOARD_NAME"
    local SYTERKIT_BRANCH_VAR="$SYTERKIT_BRANCH"
    local UBOOT_BRANCH_VAR="$UBOOT_BRANCH"
    
    _pack_as_boot_deb $path_tmp_package_configtxt "configtxt" "config.txt for boot" \
        "$BOARD_NAME_VAR" "$SYTERKIT_BRANCH_VAR" "$UBOOT_BRANCH_VAR" \
        "$ENTER_board_name" "$OUTDIR_boot_package" "$CHIP_ARCH"
}


pack_boot_bin() {
    local PATH_TMP=$1
    local ENTER_board_name=$2
    local OUTFILE_boot_path=$3
    local PATH_save_boot_files=$4
    local OUTDIR_boot_package=$5
    local CHIP_ARCH=$6
    
    local path_tmp_package_configtxt="${PATH_TMP}/boot-bin-$(basename ${ENTER_board_name})"
    if [ -d $path_tmp_package_configtxt ]; then
        rm -r $path_tmp_package_configtxt
    fi
    mkdir -p $path_tmp_package_configtxt
    
    local path_board_tmp_boot="/tmp-boot/boot"
    local path_tmp_boot=${path_tmp_package_configtxt}${path_board_tmp_boot}
    mkdir -p $path_tmp_boot
    
    # Copy files (if they exist)
    if [ -f "${ENTER_board_name}/boot.cmd" ]; then
        echo "Copying ${ENTER_board_name}/boot.cmd into package"
        mkimage -C none -A arm -T script -d ${ENTER_board_name}/boot.cmd ${path_tmp_boot}/boot.scr
        cp ${ENTER_board_name}/boot.cmd $path_tmp_boot
    fi
    [ -f "${ENTER_board_name}/boot.scr" ] && cp ${ENTER_board_name}/boot.scr $path_tmp_boot
    [ -d "${OUTFILE_boot_path}" ] && cp ${OUTFILE_boot_path}/*.bin $path_tmp_boot
    
    # Add files saved by this project to be placed in the boot folder
    if [ -d $PATH_save_boot_files ]; then
        cp -r $PATH_save_boot_files/* $path_tmp_boot
    fi
    
    local postinst_file=$path_tmp_package_configtxt/DEBIAN/postinst
    mkdir -p $path_tmp_package_configtxt/DEBIAN
    
    cp ${BOOT_DEB_DIR}/boot-postinst.sh $postinst_file
    chmod 755 $postinst_file
    
    # BOARD_NAME, SYTERKIT_BRANCH and UBOOT_BRANCH come from board.conf
    local BOARD_NAME_VAR="$BOARD_NAME"
    local SYTERKIT_BRANCH_VAR="$SYTERKIT_BRANCH"
    local UBOOT_BRANCH_VAR="$UBOOT_BRANCH"
    
    _pack_as_boot_deb $path_tmp_package_configtxt "bootbin" "the boot bin" \
        "$BOARD_NAME_VAR" "$SYTERKIT_BRANCH_VAR" "$UBOOT_BRANCH_VAR" \
        "$ENTER_board_name" "$OUTDIR_boot_package" "$CHIP_ARCH"
}

# Pack boot-related deb packages
# Parameters:
# $1: PATH_TMP - temporary directory path
# $2: ENTER_board_name - board configuration directory path
# $3: OUTFILE_boot_path - board output path
# $4: PATH_save_boot_files - directory of saved boot files
# $5: OUTDIR_boot_package - output directory
# $6: CHIP_ARCH - chip architecture
pack_boot_deb(){
    local PATH_TMP=$1
    local ENTER_board_name=$2
    local OUTFILE_boot_path=$3
    local PATH_save_boot_files=$4
    local OUTDIR_boot_package=$5
    local CHIP_ARCH=$6
    
    pack_config_txt "$PATH_TMP" "$ENTER_board_name" "$OUTDIR_boot_package" "$CHIP_ARCH"
    pack_boot_bin "$PATH_TMP" "$ENTER_board_name" "$OUTFILE_boot_path" "$PATH_save_boot_files" "$OUTDIR_boot_package" "$CHIP_ARCH"
}