#!/bin/bash
# scripts/image/build.sh — image assembly entry point

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -z "${ROOT_DIR}" ]; then
    ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
fi
if [ -z "${PATH_PROJECT_DIR}" ]; then
    PATH_PROJECT_DIR="${ROOT_DIR}"
fi

source "${ROOT_DIR}/scripts/__common.sh"
source "${ROOT_DIR}/scripts/__path.sh"
source "${ROOT_DIR}/scripts/__option.sh"
source "${ROOT_DIR}/scripts/__menu.sh"

source "${SCRIPT_DIR}/__make_prepare.sh"
source "${SCRIPT_DIR}/__make_image.sh"

readonly IMAGE_FLAG_NO_SCREEN_DISPLAY=$OPT_NO
readonly IMAGE_FLAG_DISK_RAED_ONLY=$OPT_NO
readonly PART1_SIZE=150

# $1 - OUTDIR_boot_package: Boot package output directory
# $2 - OUTDIR_kernel_package: Kernel package output directory
# $3 - OUTFILE_rootfs_tar: Rootfs tar file path
# $4 - PATH_SOURCE: Source code path
# $5 - BOARD_MODEL: Development board model
# $6 - FILE_apt_del: List of apt packages to remove
# $7 - ENTER_os_ver: Operating system version selection
# $8 - ENTER_rootfs_type: Rootfs type
# $9 - IMAGE_FLAG_NO_SCREEN_DISPLAY: No screen display flag
# $10 - BOOTLOADER_NAME: Bootloader name
# $11 - OUTPATH_boot_bin: Output path for boot binary files
# $12 - LINUX_GIT: Linux Git repository URL
# $13 - LINUX_BRANCH: Linux branch name
# $14 - PATH_PROJECT_DIR: Project directory path
# $15 - ENTER_img_file: Burn image file path (optional)
pack_all_img() {
    local OUTDIR_boot_package=$1
    local OUTDIR_kernel_package=$2
    local OUTFILE_rootfs_tar=$3
    local PATH_SOURCE=$4
    local BOARD_MODEL=$5
    local FILE_apt_del=$6
    local ENTER_os_ver=$7
    local ENTER_rootfs_type=$8
    local IMAGE_FLAG_NO_SCREEN_DISPLAY=$9
    local BOOTLOADER_NAME=${10}
    local OUTPATH_boot_bin=${11}
    local LINUX_GIT=${12}
    local LINUX_BRANCH=${13}
    local PATH_PROJECT_DIR=${14}
    local ENTER_img_file="${15}"

    # Output all parameters
    echo "=================== pack_all_img parameter values ==================="
    echo "OUTDIR_boot_package: $OUTDIR_boot_package"
    echo "OUTDIR_kernel_package: $OUTDIR_kernel_package"
    echo "OUTFILE_rootfs_tar: $OUTFILE_rootfs_tar"
    echo "PATH_SOURCE: $PATH_SOURCE"
    echo "BOARD_MODEL: $BOARD_MODEL"
    echo "FILE_apt_del: $FILE_apt_del"
    echo "ENTER_os_ver: $ENTER_os_ver"
    echo "ENTER_rootfs_type: $ENTER_rootfs_type"
    echo "IMAGE_FLAG_NO_SCREEN_DISPLAY: $IMAGE_FLAG_NO_SCREEN_DISPLAY"
    echo "BOOTLOADER_NAME: $BOOTLOADER_NAME"
    echo "OUTPATH_boot_bin: $OUTPATH_boot_bin"
    echo "LINUX_GIT: $LINUX_GIT"
    echo "LINUX_BRANCH: $LINUX_BRANCH"
    echo "PATH_PROJECT_DIR: $PATH_PROJECT_DIR"
    echo "ENTER_img_file: $ENTER_img_file"
    echo "========================================================="

    # Define temporary directory paths
    local TMP_IMG_BOOT="${PATH_TMP}/IMG/BootDisk-${BOARD_NAME}-${ENTER_os_ver}_${ENTER_rootfs_type}"
    local TMP_ROOTFS_DIR="${PATH_TMP}/IMG/Rootfs-${BOARD_NAME}-${ENTER_os_ver}_${ENTER_rootfs_type}"
    local TMP_mount_disk1="${PATH_TMP}/MountPoint/PART1-${BOARD_NAME}-${ENTER_os_ver}_${ENTER_rootfs_type}"
    local TMP_mount_disk2="${PATH_TMP}/MountPoint/PART2-${BOARD_NAME}-${ENTER_os_ver}_${ENTER_rootfs_type}"

    create_dir "${PATH_TMP}/IMG"
    create_dir "${PATH_TMP}/MountPoint"

    # Stage 1: Prepare the boot, kernel, and rootfs components in a temporary directory
    prepare_staging \
        "$OUTDIR_boot_package" "$OUTDIR_kernel_package" "$OUTFILE_rootfs_tar" \
        "$FILE_apt_del" "$ENTER_os_ver" "$ENTER_rootfs_type" "$ENTER_img_file" \
        "$TMP_ROOTFS_DIR" "$TMP_IMG_BOOT" "$TMP_mount_disk1" "$TMP_mount_disk2"

    # Stage 2: Allocate a loop device from the temporary directory and create the final image file
    create_image_from_staging \
        "$PATH_SOURCE" "$BOARD_MODEL" "$ENTER_os_ver" "$ENTER_rootfs_type" \
        "$BOOTLOADER_NAME" "$OUTPATH_boot_bin" "$LINUX_GIT" "$LINUX_BRANCH" \
        "$PATH_PROJECT_DIR" "$ENTER_img_file" \
        "$TMP_ROOTFS_DIR" "$TMP_mount_disk1" "$TMP_mount_disk2"
}

# $1 is the path to the board configuration folder
# $2 is the OS version
# $3 is the rootfs type
# $4 is the image file path
main() {
    local ENTER_board_name="${PATH_board}/${1}"
    local ENTER_os_ver=$2
    local ENTER_rootfs_type=$3
    local ENTER_img_file=$4

    if [ "${ENTER_rootfs_type}" != "${OPT_rootfs_server}" ]; then
        echo "Only the headless '${OPT_rootfs_server}' rootfs type is supported." >&2
        exit 1
    fi

    source $ENTER_board_name/board.conf

    local OUTDIR_boot_package=$(_path_outdir_boot "$1")
    local OUTDIR_kernel_package=$(_path_outdir_kernel "$1")
    local OUTFILE_rootfs_tar=$(_path_outfile_rootfs_tar "$1" "$ENTER_os_ver" "$ENTER_rootfs_type")
    local FILE_apt_del=$(_path_file_apt_del "$1" "$ENTER_os_ver")

    pack_all_img \
        "$OUTDIR_boot_package" "$OUTDIR_kernel_package" "$OUTFILE_rootfs_tar" \
        "$PATH_SOURCE" "$BOARD_MODEL" "$FILE_apt_del" "$ENTER_os_ver" "$ENTER_rootfs_type" \
        "$IMAGE_FLAG_NO_SCREEN_DISPLAY" "$BOOTLOADER_NAME" "$OUTDIR_boot_package" \
        "$LINUX_GIT" "$LINUX_BRANCH" "$PATH_PROJECT_DIR" "$ENTER_img_file"
}

# If fewer than 3 arguments are passed, show the selection menu
if [ $# -lt 3 ]; then
    ENTER_board_name=$(basename $(MENU_choose_board $PATH_board))
    [[ -z ${ENTER_board_name} ]] && exit
    ENTER_os_ver=$(MENU_choose_os "${PATH_board}/$ENTER_board_name")
    if [ $ENTER_os_ver == $OPT_os_debian12_burn ]; then
        ENTER_rootfs_type=$OPT_rootfs_server
        ENTER_img_file="$(MENU_choose_img_file)"
        [[ -z ${ENTER_board_name} ]] && exit
        ENTER_img_file="$PATH_OUTPUT/$ENTER_img_file"
    else
        ENTER_rootfs_type=$(MENU_choose_rootfs_type)
    fi
else
    ENTER_board_name=$1
    ENTER_os_ver=$2
    ENTER_rootfs_type=$3
    ENTER_img_file=$4
fi

[[ -z ${ENTER_board_name} ]] && exit
[[ -z ${ENTER_os_ver} ]] && exit
[[ -z ${ENTER_rootfs_type} ]] && exit
main $ENTER_board_name $ENTER_os_ver $ENTER_rootfs_type $ENTER_img_file
