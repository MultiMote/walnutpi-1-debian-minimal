#!/bin/bash
# scripts/image/__make_image.sh
# Stage 2: Create the final image file from the temporary directory
#
# Responsibilities:
#   1. Calculate rootfs size and determine partition and image sizes
#   2. Create a blank image file and partition it (msdos + fat32 + ext4)
#   3. Allocate a loop device and mount the image partitions
#   4. Write the bootloader into the image
#   5. Copy the temporary directory contents into the image partitions
#   6. Write PARTUUID configuration (config.txt / fstab)
#   7. Generate initramfs
#   8. Unmount, clean up loop devices, and rename the output image

__create_img_file() {
    local OUT_IMG_FILE=$1
    local IMG_SIZE=$2
    local PART1_SIZE=$3

    if [ -f "$OUT_IMG_FILE" ]; then
        rm ${OUT_IMG_FILE}
    fi
    run_status "create img file: $OUT_IMG_FILE $IMG_SIZE MB" dd if=/dev/zero of=$OUT_IMG_FILE bs=1M count=$IMG_SIZE
    echo "Creating partitions"
    parted $OUT_IMG_FILE --script mklabel msdos
    parted $OUT_IMG_FILE --script mkpart primary fat32 4M $((PART1_SIZE + 1))M
    parted $OUT_IMG_FILE --script mkpart primary ext4 $((PART1_SIZE + 1))M 100%
    parted $OUT_IMG_FILE set 1 boot on
}

__get_new_img_file_name() {
    local OUT_IMG_FILE=$1

    local current_hour=$(date +"%H")
    local current_minute=$(date +"%M")
    local formatted_hour=$(printf "%02d" "$current_hour")
    local formatted_minute=$(printf "%02d" "$current_minute")

    NEW_IMG_FILE_NAME="${OUT_IMG_FILE}--${formatted_hour}_${formatted_minute}.img"
    echo "${NEW_IMG_FILE_NAME}"
}

__mount_img_to_dir() {
    local OUT_IMG_FILE=$1
    local TMP_mount_disk1=$2
    local TMP_mount_disk2=$3

    LOOP_DEVICE=""
    local MAX_RETRIES=5

    # Atomic operation: find a free loop device and bind the image file in one step (eliminates TOCTOU race)
    for ((i = 0; i < MAX_RETRIES; i++)); do
        LOOP_DEVICE=$(losetup --find --show "$OUT_IMG_FILE" 2>/dev/null)
        local ret=$?

        if [ $ret -eq 0 ] && [ -n "$LOOP_DEVICE" ] && [ -b "$LOOP_DEVICE" ]; then
            # Verify: confirm the loop device actually points to our image file
            local actual_file=$(losetup -ln -O BACK-FILE "$LOOP_DEVICE" 2>/dev/null)
            if [ "$actual_file" = "$OUT_IMG_FILE" ]; then
                echo "Successfully bound loop device: $LOOP_DEVICE -> $OUT_IMG_FILE"
                break
            else
                echo "Warning: loop device verification failed, expected $OUT_IMG_FILE, got $actual_file"
                losetup -d "$LOOP_DEVICE" 2>/dev/null || true
                LOOP_DEVICE=""
            fi
        fi

        echo "Failed to obtain loop device, retrying ($((i + 1))/$MAX_RETRIES)..."
        sleep 2
    done

    if [ -z "$LOOP_DEVICE" ]; then
        echo "Error: unable to obtain an available loop device"
        exit 1
    fi

    # 3. Use kpartx to scan the partition table (more compatible than losetup -P, which does not work on some kernels)
    kpartx -av "$LOOP_DEVICE"
    local LOOP_BASENAME=$(basename "$LOOP_DEVICE")
    MAPPER_DEVICE1="/dev/mapper/${LOOP_BASENAME}p1"
    MAPPER_DEVICE2="/dev/mapper/${LOOP_BASENAME}p2"

    # Wait for partition devices to appear
    for i in {1..10}; do
        if [ -b "$MAPPER_DEVICE1" ] && [ -b "$MAPPER_DEVICE2" ]; then
            break
        fi
        echo "Waiting for partition devices to become ready... ($i/10)"
        sleep 0.5
    done

    if [ ! -b "$MAPPER_DEVICE1" ] || [ ! -b "$MAPPER_DEVICE2" ]; then
        echo "Error: partition devices did not appear: $MAPPER_DEVICE1 $MAPPER_DEVICE2"
        kpartx -dv "$LOOP_DEVICE" 2>/dev/null || true
        losetup -d "$LOOP_DEVICE"
        exit 1
    fi

    echo "Partition devices ready: $MAPPER_DEVICE1 $MAPPER_DEVICE2"

    # Format and mount
    run_status "format part 1" mkfs.vfat "$MAPPER_DEVICE1"
    run_status "format part 2" mkfs.ext4 "$MAPPER_DEVICE2"

    mount "$MAPPER_DEVICE1" "$TMP_mount_disk1"
    mount "$MAPPER_DEVICE2" "$TMP_mount_disk2"

    if [ ! -d "$TMP_mount_disk2/boot" ]; then
        mkdir -p "$TMP_mount_disk2/boot"
    fi

    mount "$MAPPER_DEVICE1" "$TMP_mount_disk2/boot"
}

# Clean up loop devices and mount points
cleanup_image() {
    local LOOP_DEVICE=$1
    local TMP_ROOTFS_DIR=$2
    local TMP_mount_disk1=$3
    local TMP_mount_disk2=$4
    local PATH_PROJECT_DIR=$5

    echo "Cleaning up..."
    cd $PATH_PROJECT_DIR

    # 1. Unmount main image partition mounts
    unmount_point "$TMP_mount_disk2/boot"
    unmount_point "$TMP_mount_disk1"
    unmount_point "$TMP_mount_disk2"

    # 2. Unmount the boot image (mounted by stage 1 prepare_staging) and release its loop device
    if [ -n "$TMP_ROOTFS_DIR" ] && [ "$TMP_ROOTFS_DIR" != "/" ]; then
        unmount_point "$TMP_ROOTFS_DIR/boot"

        # Find and release loop devices associated with the BootDisk image
        while IFS= read -r ld_dev; do
            [ -z "$ld_dev" ] && continue
            # Normalize format: strip any /dev/ prefix and prepend it again
            ld_dev="/dev/${ld_dev#/dev/}"
            echo "Releasing boot image loop device: $ld_dev"
            losetup -d "$ld_dev" 2>/dev/null || true
        done < <(losetup -ln -O NAME,BACK-FILE 2>/dev/null \
            | grep "BootDisk-" \
            | awk '{print $1}')
    fi

    # 3. Release the main image loop device (with max retries to avoid infinite loops)
    if [ -n "$LOOP_DEVICE" ]; then
        local max_release_retries=10
        for ((i = 0; i < max_release_retries; i++)); do
            if ! losetup -l 2>/dev/null | grep -q "$LOOP_DEVICE"; then
                echo "Loop device $LOOP_DEVICE already released"
                break
            fi
            echo "Releasing loop device $LOOP_DEVICE (attempt $((i + 1))/$max_release_retries)"
            kpartx -dv "$LOOP_DEVICE" 2>/dev/null || true
            losetup -d "$LOOP_DEVICE" 2>/dev/null && break
            echo "  -> release failed, retrying in 1s..."
            sleep 1
        done
        if losetup -l 2>/dev/null | grep -q "$LOOP_DEVICE"; then
            echo "WARNING: Failed to release loop device $LOOP_DEVICE after $max_release_retries attempts"
        fi
    fi
}

# ============================================================
# Main function: create the final image file from the temporary directory
# ============================================================
# Parameter description:
# $1  - PATH_SOURCE:       Source code path
# $2  - BOARD_MODEL:       Development board model
# $3  - ENTER_os_ver:      Operating system version
# $4  - ENTER_rootfs_type: Rootfs type (server/desktop)
# $5  - BOOTLOADER_NAME:   Bootloader name
# $6  - OUTPATH_boot_bin:  Path to boot binary files
# $7  - LINUX_GIT:         Linux Git repository URL
# $8  - LINUX_BRANCH:      Linux branch name
# $9  - PATH_PROJECT_DIR:  Project directory path
# $10 - ENTER_img_file:    Burn image file path (optional)
# $11 - TMP_ROOTFS_DIR:    Prepared temporary rootfs directory
# $12 - TMP_mount_disk1:   Partition 1 mount point
# $13 - TMP_mount_disk2:   Partition 2 mount point
create_image_from_staging() {
    local PATH_SOURCE=$1
    local BOARD_MODEL=$2
    local ENTER_os_ver=$3
    local ENTER_rootfs_type=$4
    local BOOTLOADER_NAME=$5
    local OUTPATH_boot_bin=$6
    local LINUX_GIT=$7
    local LINUX_BRANCH=$8
    local PATH_PROJECT_DIR=$9
    local ENTER_img_file=${10}
    local TMP_ROOTFS_DIR=${11}
    local TMP_mount_disk1=${12}
    local TMP_mount_disk2=${13}

    # Set a trap to properly clean up loop devices on abnormal exit
    trap 'cleanup_image "$LOOP_DEVICE" "$TMP_ROOTFS_DIR" "$TMP_mount_disk1" "$TMP_mount_disk2" "$PATH_PROJECT_DIR"; exit' SIGINT SIGTERM EXIT

    # Calculate rootfs size and determine partition sizes
    local ROOTFS_SIZE=$(du -sm $TMP_ROOTFS_DIR | cut -f1)
    local PART2_SIZE=$(echo "scale=0; ($ROOTFS_SIZE * 1.1)/1" | bc)

    echo "PART1_SIZE=${PART1_SIZE}MB"
    echo "PART2_SIZE=${PART2_SIZE}MB"

    # Determine the output image file name
    local VERSION_APT="${IMAGE_VERSION:-clean-1.0.0}"
    if [ -n "$ENTER_img_file" ]; then
        local OUT_IMG_FILE="${PATH_OUTPUT}/eMMC_burner-$(basename $ENTER_img_file)"
    else
        local OUT_IMG_FILE="${PATH_OUTPUT}/V${VERSION_APT}_$(date +%Y-%m-%d)_${ENTER_rootfs_type}_${BOARD_NAME}_${LINUX_BRANCH}_${ENTER_os_ver}"
    fi
    echo "Image file name is $OUT_IMG_FILE"

    local IMG_SIZE=$((PART1_SIZE + PART2_SIZE + 2))
    __create_img_file "$OUT_IMG_FILE" "$IMG_SIZE" "$PART1_SIZE"

    __mount_img_to_dir "$OUT_IMG_FILE" "$TMP_mount_disk1" "$TMP_mount_disk2"

    local BOOT_PARTUUID=$(blkid -s PARTUUID -o value $MAPPER_DEVICE1)
    local ROOTFS_PARTUUID=$(blkid -s PARTUUID -o value $MAPPER_DEVICE2)

    # Write the bootloader into the image
    if [ -f "$OUTPATH_boot_bin/boot.bin" ]; then
        run_status "add $BOOTLOADER_NAME" dd if=$OUTPATH_boot_bin/boot.bin of=$OUT_IMG_FILE bs=1K seek=8 conv=notrunc
    fi
    if [ -f "$OUTPATH_boot_bin/boot_1M.bin" ]; then
        run_status "add $BOOTLOADER_NAME $OUTPATH_boot_bin/boot_1M.bin" dd if=$OUTPATH_boot_bin/boot_1M.bin of=$OUT_IMG_FILE bs=1 seek=1M conv=notrunc
    fi
    if [ -f "$OUTPATH_boot_bin/boot_2M.bin" ]; then
        run_status "add $BOOTLOADER_NAME $OUTPATH_boot_bin/boot_2M.bin" dd if=$OUTPATH_boot_bin/boot_2M.bin of=$OUT_IMG_FILE bs=1 seek=2M conv=notrunc
    fi

    # Use tar to copy all files under TMP_ROOTFS_DIR verbatim into TMP_mount_disk2
    echo "move the rootfs files into the image"
    tar -cf - -C "$TMP_ROOTFS_DIR" . | tar -xf - -C "$TMP_mount_disk2"

    # Write PARTUUID
    echo "rootdev=PARTUUID=${ROOTFS_PARTUUID}" | sudo tee -a ${TMP_mount_disk1}/config.txt
    if [ "x$ENTER_img_file" == "x" ]; then
        echo "PARTUUID=${ROOTFS_PARTUUID} / ext4 defaults,acl,noatime,commit=600,errors=remount-ro 0 1" | sudo tee -a ${TMP_mount_disk2}/etc/fstab
    else
        local config_file="${TMP_mount_disk1}/config.txt"
        run_status "config.txt : console_display=disable" sed -i 's/console_display=enable/console_display=disable/g' "$config_file"
        run_status "config.txt : display_bootinfo=disable" sed -i 's/display_bootinfo=enable/display_bootinfo=disable/g' "$config_file"
        echo "PARTUUID=${ROOTFS_PARTUUID} / ext4 ro,defaults,acl,noatime,commit=600,errors=remount-ro 0 1" | sudo tee -a ${TMP_mount_disk2}/etc/fstab
    fi
    echo "PARTUUID=${BOOT_PARTUUID} /boot vfat defaults 0 0" | sudo tee -a ${TMP_mount_disk2}/etc/fstab

    # Generate initramfs
    local SOURCE_kernel="${PATH_SOURCE}/$(basename "$LINUX_GIT" .git)-$LINUX_BRANCH"
    local kernel_version=$(get_linux_version $SOURCE_kernel)
    echo "generate initramfs"
    run_as_silent chroot $TMP_mount_disk2 /bin/bash -c "DEBIAN_FRONTEND=noninteractive  update-initramfs -uv -k $kernel_version"

    # Clean up and rename the output image
    trap - SIGINT SIGTERM EXIT
    cleanup_image "$LOOP_DEVICE" "$TMP_ROOTFS_DIR" "$TMP_mount_disk1" "$TMP_mount_disk2" "$PATH_PROJECT_DIR"

    NEW_IMG_FILE_NAME=$(__get_new_img_file_name "$OUT_IMG_FILE")
    mv $OUT_IMG_FILE $NEW_IMG_FILE_NAME

    echo -e "\noutputfile:\n\n\t\033[32m$(du -h ${NEW_IMG_FILE_NAME})\033[0m\n\n"
}
