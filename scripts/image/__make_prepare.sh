#!/bin/bash
# scripts/image/__make_prepare.sh
# Stage 1: Prepare the boot, kernel, and rootfs components in a temporary directory
#
# Responsibilities:
#   1. Check that all input resources exist
#   2. Create the temporary directory structure
#   3. Create and mount the boot partition image
#   4. Extract rootfs and install boot/kernel deb packages
#   5. Run chroot post-processing (set-lcd, apt remove, gdm3→lightdm)

# Check whether all required files have been generated
check_resource() {
    local OUTDIR_boot_package=$1
    local OUTDIR_kernel_package=$2
    local OUTFILE_rootfs_tar=$3

    if [ ! -d "$OUTDIR_boot_package" ]; then
        echo "$OUTDIR_boot_package no exist"
        exit 1
    fi
    if [ ! -d "$OUTDIR_kernel_package" ]; then
        echo "$OUTDIR_kernel_package no exist"
        exit 1
    fi
    if [ ! -f "$OUTFILE_rootfs_tar" ]; then
        echo "$OUTFILE_rootfs_tar no exist"
        exit 1
    fi
}

__create_tmp_dir() {
    local TMP_ROOTFS_DIR=$1
    local TMP_mount_disk1=$2
    local TMP_mount_disk2=$3

    # Use the safe function to delete temporary directories
    if [ -n "$TMP_ROOTFS_DIR" ] && [ "$TMP_ROOTFS_DIR" != "/" ]; then
        if [ -d "$TMP_ROOTFS_DIR/boot" ]; then
            umount "$TMP_ROOTFS_DIR/boot" 2>/dev/null || true
            safe_remove_tmp_dir "$TMP_ROOTFS_DIR/boot"
        fi
        safe_remove_tmp_dir "$TMP_ROOTFS_DIR"
    else
        echo "Warning: TMP_ROOTFS_DIR variable is not properly set, skipping cleanup"
        echo "TMP_ROOTFS_DIR = $TMP_ROOTFS_DIR"
    fi

    if [ -n "$TMP_mount_disk1" ] && [ "$TMP_mount_disk1" != "/" ]; then
        safe_remove_tmp_dir "$TMP_mount_disk1"
    else
        echo "Warning: TMP_mount_disk1 variable is not properly set, skipping cleanup"
        echo "TMP_mount_disk1 = $TMP_mount_disk1"
    fi

    if [ -n "$TMP_mount_disk2" ] && [ "$TMP_mount_disk2" != "/" ]; then
        safe_remove_tmp_dir "$TMP_mount_disk2"
    else
        echo "Warning: TMP_mount_disk2 variable is not properly set, skipping cleanup"
        echo "TMP_mount_disk2 = $TMP_mount_disk2"
    fi

    mkdir -p $TMP_ROOTFS_DIR
    mkdir -p $TMP_ROOTFS_DIR/boot
    mkdir -p $TMP_mount_disk1
    mkdir -p $TMP_mount_disk2
}

__create_tmp_img_boot() {
    local TMP_IMG_BOOT=$1
    local PART1_SIZE=$2

    if [ -f "$TMP_IMG_BOOT" ]; then
        rm ${TMP_IMG_BOOT}
    fi
    run_status "create part1 file" dd if=/dev/zero of=$TMP_IMG_BOOT bs=1M count=$PART1_SIZE
    run_status "format part1 file" mkfs.fat -F 32 -n "boot" $TMP_IMG_BOOT
}

__add_file_to_tmp_rootfs_dir() {
    local OUTFILE_rootfs_tar=$1
    local OUTDIR_boot_package=$2
    local OUTDIR_kernel_package=$3
    local TMP_ROOTFS_DIR=$4
    local ENTER_img_file=$5

    run_status "add rootfs" tar xf $OUTFILE_rootfs_tar -C $TMP_ROOTFS_DIR -I 'xz -T0'

    # If ENTER_img_file is not empty
    if [ -n "$ENTER_img_file" ]; then
        mkdir -p ${TMP_ROOTFS_DIR}/opt/burn
        cp ${ENTER_img_file} ${TMP_ROOTFS_DIR}/opt/burn/
        run_status "copy $(basename $ENTER_img_file) to ${TMP_ROOTFS_DIR}/opt/burn/" cp "$ENTER_img_file" "${TMP_ROOTFS_DIR}/opt/burn/"
    fi

    echo "TMP_ROOTFS_DIR = ${TMP_ROOTFS_DIR}"

    cp /usr/bin/qemu-aarch64-static ${TMP_ROOTFS_DIR}/usr/bin/
    chmod +x ${TMP_ROOTFS_DIR}/usr/bin/qemu-aarch64-static

    # Install boot-related deb packages
    cp ${OUTDIR_boot_package}/*.deb ${TMP_ROOTFS_DIR}/opt/
    cd ${TMP_ROOTFS_DIR}/opt/
    local deb_packages=(*.deb)
    local total=${#deb_packages[@]}
    for ((i = 0; i < $total; i++)); do
        local deb_package=${deb_packages[$i]}
        run_status "boot package [$((i + 1))/${total}] : ${deb_package} " chroot ${TMP_ROOTFS_DIR} /bin/bash -c "dpkg -i /opt/${deb_package}"
        rm ${TMP_ROOTFS_DIR}/opt/${deb_package}
    done

    # Install kernel-generated deb packages, installing the oldest ones first
    cd ${OUTDIR_kernel_package}/
    local deb_packages=($(ls -t *.deb | tac))
    cp ${OUTDIR_kernel_package}/*.deb ${TMP_ROOTFS_DIR}/opt/
    cd ${TMP_ROOTFS_DIR}/opt/
    total=${#deb_packages[@]}
    for ((i = 0; i < $total; i++)); do
        local deb_package=${deb_packages[$i]}
        run_status "kernel package [$((i + 1))/${total}] : ${deb_package} " chroot ${TMP_ROOTFS_DIR} /bin/bash -c "dpkg -i /opt/${deb_package}"
        rm ${TMP_ROOTFS_DIR}/opt/${deb_package}
    done
}

# ============================================================
# Main function: prepare the boot, kernel, and rootfs components in a temporary directory
# ============================================================
# Parameter description:
# $1  - OUTDIR_boot_package:   Boot package output directory
# $2  - OUTDIR_kernel_package: Kernel package output directory
# $3  - OUTFILE_rootfs_tar:    Rootfs tar file path
# $4  - FILE_apt_del:          List of apt packages to remove
# $5  - ENTER_os_ver:          Operating system version
# $6  - ENTER_rootfs_type:     Rootfs type (server/desktop)
# $7  - ENTER_img_file:        Burn image file path (optional)
# $8  - TMP_ROOTFS_DIR:        Temporary rootfs directory
# $9  - TMP_IMG_BOOT:          Temporary boot image file
# $10 - TMP_mount_disk1:       Partition 1 mount point
# $11 - TMP_mount_disk2:       Partition 2 mount point
prepare_staging() {
    local OUTDIR_boot_package=$1
    local OUTDIR_kernel_package=$2
    local OUTFILE_rootfs_tar=$3
    local FILE_apt_del=$4
    local ENTER_os_ver=$5
    local ENTER_rootfs_type=$6
    local ENTER_img_file=$7
    local TMP_ROOTFS_DIR=$8
    local TMP_IMG_BOOT=$9
    local TMP_mount_disk1=${10}
    local TMP_mount_disk2=${11}

    check_resource "$OUTDIR_boot_package" "$OUTDIR_kernel_package" "$OUTFILE_rootfs_tar"

    __create_tmp_dir "$TMP_ROOTFS_DIR" "$TMP_mount_disk1" "$TMP_mount_disk2"
    __create_tmp_img_boot "$TMP_IMG_BOOT" "$PART1_SIZE"

    # Mount the boot img into the rootfs folder
    run_status "mount part1 file" mount -o loop $TMP_IMG_BOOT ${TMP_ROOTFS_DIR}/boot

    # Output boot, kernel, and rootfs into the temporary directory
    __add_file_to_tmp_rootfs_dir "$OUTFILE_rootfs_tar" "$OUTDIR_boot_package" "$OUTDIR_kernel_package" "$TMP_ROOTFS_DIR" "$ENTER_img_file"

    # set-lcd's driver Makefile detects the board from /tmp/walnutpi-board_model
    # when /proc/device-tree/model is unavailable inside the build chroot.
    echo -n "${BOARD_MODEL:-walnutpi-1b}" > "${TMP_ROOTFS_DIR}/tmp/walnutpi-board_model"

    # Run set-lcd once during the build so display support is configured consistently.
    chroot ${TMP_ROOTFS_DIR} /bin/bash -c "set-lcd"

    # The temporary board model hint is only needed while compiling inside the image.
    rm -f "${TMP_ROOTFS_DIR}/tmp/walnutpi-board_model"

    # Remove build-time only packages to reduce the final image size.
    if [ -f ${FILE_apt_del} ]; then
        mapfile -t packages < <(grep -vE '^[[:space:]]*#|^[[:space:]]*$' ${FILE_apt_del})
        local total=${#packages[@]}
        for ((i = 0; i < ${total}; i++)); do
            local package=${packages[$i]}
            run_status "apt purge [$((i + 1))/${total}] : $package " chroot $TMP_ROOTFS_DIR /bin/bash -c "DEBIAN_FRONTEND=noninteractive  apt-get -o Dpkg::Options::='--force-overwrite' purge -y ${package}"
        done
        run_status "apt autoremove" chroot $TMP_ROOTFS_DIR /bin/bash -c "DEBIAN_FRONTEND=noninteractive  apt-get autoremove --purge -y"
    fi

    # Remove forbidden legacy components (defense in depth; they are already
    # excluded from the rootfs build).
    chroot ${TMP_ROOTFS_DIR} systemctl disable map_device.service >/dev/null 2>&1 || true
    find "${TMP_ROOTFS_DIR}/etc/systemd" "${TMP_ROOTFS_DIR}/lib/systemd" "${TMP_ROOTFS_DIR}/usr/lib/systemd" \
        -name 'map_device.service' -delete 2>/dev/null || true
    rm -f "${TMP_ROOTFS_DIR}/usr/lib/walnutpi/service/map_device"
    rm -f "${TMP_ROOTFS_DIR}/etc/udev/rules.d/99-dev-pi.rules"
    rm -f "${TMP_ROOTFS_DIR}/lib/udev/rules.d/99-dev-pi.rules"
    rm -f "${TMP_ROOTFS_DIR}/usr/lib/udev/rules.d/99-dev-pi.rules"

    if [ -e "${TMP_ROOTFS_DIR}/etc/udev/rules.d/99-dev-pi.rules" ] || \
       [ -e "${TMP_ROOTFS_DIR}/lib/udev/rules.d/99-dev-pi.rules" ] || \
       [ -e "${TMP_ROOTFS_DIR}/usr/lib/udev/rules.d/99-dev-pi.rules" ] || \
       [ -e "${TMP_ROOTFS_DIR}/lib/systemd/system/map_device.service" ] || \
       [ -e "${TMP_ROOTFS_DIR}/usr/lib/systemd/system/map_device.service" ] || \
       [ -e "${TMP_ROOTFS_DIR}/usr/lib/walnutpi/service/map_device" ]; then
        echo "ERROR: forbidden component still present in staged rootfs (map_device / 99-dev-pi.rules)"
        exit 1
    fi

    echo "prepare_staging completed. TMP_ROOTFS_DIR=$TMP_ROOTFS_DIR"
}
