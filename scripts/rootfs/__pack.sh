#!/bin/bash

# Parameter description:
# $1 - TMP_rootfs_build: temporary directory for building rootfs
# $2 - OUTFILE_rootfs_tar: output path for the rootfs tar archive
pack_rootfs_tar() {
    local TMP_rootfs_build=$1
    local OUTFILE_rootfs_tar=$2
    echo "TMP_rootfs_build: $TMP_rootfs_build"
    echo "OUTFILE_rootfs_tar: $OUTFILE_rootfs_tar"

    local OUTFILE_dirname=$(dirname "$OUTFILE_rootfs_tar")
    create_dir "$OUTFILE_dirname"

    cd ${TMP_rootfs_build}
    if [ -f "$OUTFILE_rootfs_tar" ]; then
        rm $OUTFILE_rootfs_tar
    fi
    run_status "create tar" tar -c -I 'xz -T0' -f $OUTFILE_rootfs_tar ./
}