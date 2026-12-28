#!/bin/bash

readonly DEBIAN_BASE_URL="http://deb.debian.org/debian/"

# Parameter description:
# $1 - base_url: Download URL for the Debian base image
# $2 - debian_name: Debian release name
# $3 - tmp_dir: Extraction target directory
# $4 - chip_arch: Chip architecture
_download_debian_base() {
    local base_url=$1
    local debian_name=$2
    local tmp_dir=$3
    local chip_arch=$4
    echo "chip_arch=$chip_arch"

    echo "Updating Debian repository GPG key..."
    wget -O - https://ftp-master.debian.org/keys/archive-key-12.asc | gpg --dearmor > /usr/share/keyrings/debian-archive-keyring.gpg
    debootstrap --foreign --verbose --arch=${chip_arch} ${debian_name} ${tmp_dir} $base_url
    exit_if_last_error

    # Complete rootfs initialization
    cd ${tmp_dir}
    mount_chroot $tmp_dir
    LC_ALL=C LANGUAGE=C LANG=C chroot ${tmp_dir} /debootstrap/debootstrap --second-stage --verbose
    exit_if_last_error
    run_slient_when_successfuly chroot $tmp_dir /bin/bash -c "DEBIAN_FRONTEND=noninteractive  apt-get clean"
    umount_chroot $tmp_dir
}

# Download the base rootfs or extract an existing rootfs
# Parameter description:
# $1 - FILE_base_rootfs: Path to the base rootfs archive
# $2 - TMP_rootfs_build: Temporary directory for building the rootfs
# $3 - ENTER_os_ver: Operating system version selection
# $4 - chip_arch: Chip architecture
_download_base_rootfs() {
    local FILE_base_rootfs=$1
    local TMP_rootfs_build=$2
    local ENTER_os_ver=$3
    local chip_arch=$4

    if [[ -d $TMP_rootfs_build ]]; then
        run_as_silent umount_chroot $TMP_rootfs_build
        rm -r ${TMP_rootfs_build}
    fi
    mkdir ${TMP_rootfs_build}
    echo "FILE_base_rootfs = $FILE_base_rootfs"
    if [[ -f $FILE_base_rootfs ]]; then
        run_status "unzip last rootfs" tar -xvf $FILE_base_rootfs -C $TMP_rootfs_build
    else

        run_as_silent mkdir ${TMP_rootfs_build} -p
        case "${ENTER_os_ver}" in
        "${OPT_os_debian13}" | "$OPT_os_debian13_burn")
            _download_debian_base $DEBIAN_BASE_URL "trixie" $TMP_rootfs_build $chip_arch
            ;;
        "${OPT_os_debian12}" | "$OPT_os_debian12_burn")
            _download_debian_base $DEBIAN_BASE_URL "bookworm" $TMP_rootfs_build $chip_arch
            ;;
        "${OPT_os_debian11}")
            _download_debian_base $DEBIAN_BASE_URL "bullseye" $TMP_rootfs_build $chip_arch
            ;;
        esac
        cd $TMP_rootfs_build
        tar -czf $FILE_base_rootfs ./
    fi
}
# Parameter description:
# $1 - TMP_rootfs_build: Temporary directory for building the rootfs
# $2 - FILE_apt_base: Base package list file
# $3 - FILE_apt_desktop: Desktop environment package list file
# $4 - ENTER_rootfs_type: Rootfs type (desktop or other)
# $5 - PLACE_sf_list: Installed package record file
# $6 - FILE_base_rootfs: Path to the base rootfs archive
_apt_install_base_rootfs() {
    local TMP_rootfs_build=$1
    local FILE_apt_base=$2
    local FILE_apt_desktop=$3
    local ENTER_rootfs_type=$4
    local PLACE_sf_list=$5
    local FILE_base_rootfs=$6

    # Install common software with apt
    # cd $TMP_rootfs_build
    mount_chroot $TMP_rootfs_build

    run_status "apt update" chroot ${TMP_rootfs_build} /bin/bash -c "apt-get update"

    # Use this file as the list of installed software to save time on repeated builds
    if [[ ! -f $PLACE_sf_list ]]; then
        touch $PLACE_sf_list
    fi

    # Get the package installation list for this script
    mapfile -t packages_build < <(grep -vE '^#|^$' ${FILE_apt_base})
    if [[ ${ENTER_rootfs_type} == "desktop" ]]; then
        mapfile -t desktop_packages < <(grep -vE '^#|^$' ${FILE_apt_desktop})
        packages_build=("${packages_build[@]}" "${desktop_packages[@]}")
    fi

    # Get the list of packages installed in the rootfs
    mapfile -t packages_rootfs < <(grep -vE '^#|^$' ${PLACE_sf_list})
    # echo ${packages_build[@]}
    packages_install=()
    packages_remove=()
    # Find packages that need to be installed
    for pkg in "${packages_build[@]}"; do
        if ! [[ " ${packages_rootfs[@]} " =~ " ${pkg} " ]]; then
            packages_install+=("$pkg")
        fi
    done
    # Find packages that need to be removed
    for pkg in "${packages_rootfs[@]}"; do
        if ! [[ " ${packages_build[@]} " =~ " ${pkg} " ]]; then
            packages_remove+=("$pkg")
        fi
    done

    # Install packages in packages_install and remove packages in packages_remove
    total=${#packages_install[@]}
    for ((i = 0; i < ${total}; i++)); do
        package=${packages_install[$i]}
        run_status "apt install [$((i + 1))/${total}] : $package " chroot $TMP_rootfs_build /bin/bash -c "DEBIAN_FRONTEND=noninteractive  apt-get install -y  ${package}"
    done
    total=${#packages_remove[@]}
    for ((i = 0; i < ${total}; i++)); do
        package=${packages_remove[$i]}
        run_status "apt remove [$((i + 1))/${total}] : $package " chroot $TMP_rootfs_build /bin/bash -c "DEBIAN_FRONTEND=noninteractive  apt-get remove -y  ${package}"
    done
    run_slient_when_successfuly chroot $TMP_rootfs_build /bin/bash -c "DEBIAN_FRONTEND=noninteractive  apt-get clean"
    run_slient_when_successfuly chroot $TMP_rootfs_build /bin/bash -c "DEBIAN_FRONTEND=noninteractive  apt autoremove -y"

    # Write all installed package names to the file
    if [[ -f $PLACE_sf_list ]]; then
        rm $PLACE_sf_list
    fi
    touch $PLACE_sf_list
    for package in "${packages_build[@]}"; do
        echo "$package" >>$PLACE_sf_list
    done
    umount_chroot $TMP_rootfs_build

    # If apt packages in the saved rootfs were added or removed, recreate the archive
    if [ ${#packages_install[@]} -gt 0 ] || [ ${#packages_remove[@]} -gt 0 ]; then
        rm -r $FILE_base_rootfs
        cd ${TMP_rootfs_build}
        run_status "create the tar to save now rootfs" tar -czf $FILE_base_rootfs ./
    fi

}

# Parameter description:
# $1 - TMP_rootfs_build: Temporary directory for building the rootfs
# $2 - FILE_pip_list: pip package list file
_pip_install() {
    local TMP_rootfs_build=$1
    local FILE_pip_list=$2

    # Install specified software with pip
    local LIB_DIR="${TMP_rootfs_build}/usr/lib"
    local FILE_NAME="EXTERNALLY-MANAGED"
    find $LIB_DIR -type f -name "$FILE_NAME" -delete

    if [ -f $FILE_pip_list ]; then
        mapfile -t packages < <(grep -vE '^#|^$' ${FILE_pip_list})
        local total=${#packages[@]}
        for ((i = 0; i < ${total}; i++)); do
            local package=${packages[$i]}
            # echo "pip3 [$((i+1))/${total}] : $package"
            run_status "pip3 [$((i + 1))/${total}] : $package" chroot $TMP_rootfs_build /bin/bash -c "DEBIAN_FRONTEND=noninteractive  pip3 --no-cache-dir install --no-build-isolation ${package}"
        done
    fi
}

# Parameter description:
# $1 - PATH_SOURCE: Source code path
# $2 - FIRMWARE_GIT: Firmware Git repository URL
# $3 - TMP_rootfs_build: Temporary directory for building the rootfs
_add_firmware() {
    local PATH_SOURCE=$1
    local FIRMWARE_GIT=$2
    local TMP_rootfs_build=$3

    cd ${PATH_SOURCE}
    local firm_dir=$(basename "${FIRMWARE_GIT}" .git)

    if [ -n "${FIRMWARE_GIT}" ]; then
        if [[ ! -d "firmware" ]]; then
            run_status "download firmware" git clone "${FIRMWARE_GIT}"
        fi
        local FIRMWARE_PATH="${TMP_rootfs_build}/lib/firmware"
        if [ ! -d $FIRMWARE_PATH ]; then
            mkdir -p $FIRMWARE_PATH
        fi
        cp -r ${firm_dir}/* $FIRMWARE_PATH
    fi
}
# Install board hardware support packages from a local directory (without adding any third-party apt sources to the image)
# $1 - TMP_rootfs_build: Temporary directory for building the rootfs
# $2 - PACKAGES_DIR: Local .deb package directory
# $3 - FILE_PACKAGES_LIST: List of .deb file names to install
_install_local_board_packages() {
    local TMP_rootfs_build=$1
    local PACKAGES_DIR=$2
    local FILE_PACKAGES_LIST=$3

    local debs=()
    if [ -f "$FILE_PACKAGES_LIST" ]; then
        mapfile -t debs < <(grep -vE '^[[:space:]]*#|^[[:space:]]*$' "$FILE_PACKAGES_LIST")
    fi
    if [ ${#debs[@]} -eq 0 ]; then
        echo "No board hardware support packages need to be installed"
        return 0
    fi

    mount_chroot $TMP_rootfs_build
    rm -rf "${TMP_rootfs_build}/opt/wpi-debs"
    mkdir -p "${TMP_rootfs_build}/opt/wpi-debs"
    for deb in "${debs[@]}"; do
        if [ ! -f "${PACKAGES_DIR}/${deb}" ]; then
            echo "Missing local hardware support package: ${PACKAGES_DIR}/${deb}"
            umount_chroot $TMP_rootfs_build
            exit 1
        fi
        cp "${PACKAGES_DIR}/${deb}" "${TMP_rootfs_build}/opt/wpi-debs/"
    done

    run_status "install local board packages" chroot ${TMP_rootfs_build} /bin/bash -c "DEBIAN_FRONTEND=noninteractive apt-get -o Dpkg::Options::='--force-overwrite' install -y /opt/wpi-debs/*.deb"
    rm -rf "${TMP_rootfs_build}/opt/wpi-debs"
    run_slient_when_successfuly chroot ${TMP_rootfs_build} /bin/bash -c "DEBIAN_FRONTEND=noninteractive apt-get clean"
    umount_chroot $TMP_rootfs_build
}

# Clean and configure the final rootfs: en_US.UTF-8, standard Debian sources, pi/root accounts,
# remove unneeded components such as map-device / 99-dev-pi.rules.
_configure_clean_rootfs() {
    local TMP_rootfs_build=$1
    local VERSION=${IMAGE_VERSION:-clean-1.0.0}

    mount_chroot "$TMP_rootfs_build"

    # /etc/WalnutPi-release (used by scripts such as set-lcd)
    cat > "${TMP_rootfs_build}/etc/WalnutPi-release" <<EOF
version=${VERSION}
date=$(date "+%Y-%m-%d %H:%M")
os_type=server
EOF

    # Default language: en_US.UTF-8 (generate only the English locale)
    cat > "${TMP_rootfs_build}/etc/locale.gen" <<'EOF'
en_US.UTF-8 UTF-8
EOF
    run_status "generate en_US.UTF-8 locale" chroot ${TMP_rootfs_build} /bin/bash -c "locale-gen en_US.UTF-8"
    cat > "${TMP_rootfs_build}/etc/default/locale" <<'EOF'
LANG=en_US.UTF-8
EOF
    cat > "${TMP_rootfs_build}/etc/locale.conf" <<'EOF'
LANG=en_US.UTF-8
EOF
    if [ -f "${TMP_rootfs_build}/etc/environment" ]; then
        sed -i '/^LANG=/d;/^LC_ALL=/d' "${TMP_rootfs_build}/etc/environment"
    fi
    echo "LANG=en_US.UTF-8" >> "${TMP_rootfs_build}/etc/environment"

    # Standard Debian bookworm software sources (official Debian repositories only)
    cat > "${TMP_rootfs_build}/etc/apt/sources.list" <<'EOF'
deb http://deb.debian.org/debian bookworm main contrib non-free non-free-firmware
deb http://deb.debian.org/debian bookworm-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security bookworm-security main contrib non-free non-free-firmware
EOF
    rm -f "${TMP_rootfs_build}"/etc/apt/sources.list.d/*.list
    rm -f "${TMP_rootfs_build}"/etc/apt/sources.list.d/*.sources

    # Hostname
    echo "WalnutPi" > "${TMP_rootfs_build}/etc/hostname"
    if ! grep -qE '^127\.0\.0\.1[[:space:]]+WalnutPi([[:space:]]|$)' "${TMP_rootfs_build}/etc/hosts"; then
        echo -e "127.0.0.1\tWalnutPi" >> "${TMP_rootfs_build}/etc/hosts"
    fi

    # Default accounts (root/root, pi/pi); wpi-user is not installed,
    # so it will not create /etc/udev/rules.d/99-dev-pi.rules or overwrite user dotfiles.
    chroot ${TMP_rootfs_build} /bin/bash -c "echo 'root:root' | chpasswd"
    if ! chroot ${TMP_rootfs_build} id pi >/dev/null 2>&1; then
        chroot ${TMP_rootfs_build} useradd -m -s /bin/bash -G sudo pi
    fi
    chroot ${TMP_rootfs_build} /bin/bash -c "echo 'pi:pi' | chpasswd"
    mkdir -p "${TMP_rootfs_build}/etc/sudoers.d"
    echo "pi ALL=(ALL) NOPASSWD:ALL" > "${TMP_rootfs_build}/etc/sudoers.d/pi"
    chmod 0440 "${TMP_rootfs_build}/etc/sudoers.d/pi"

    # Allow root SSH login (consistent with official image behavior)
    mkdir -p "${TMP_rootfs_build}/etc/ssh/sshd_config.d"
    cat > "${TMP_rootfs_build}/etc/ssh/sshd_config.d/10-walnutpi-root.conf" <<'EOF'
PermitRootLogin yes
EOF

    # Enable only the command-line multi-user target
    chroot ${TMP_rootfs_build} systemctl set-default multi-user.target >/dev/null 2>&1 || true
    chroot ${TMP_rootfs_build} systemctl enable ssh >/dev/null 2>&1 || true

    # Explicitly delete unneeded services / udev rules and their remnants
    chroot ${TMP_rootfs_build} systemctl disable map_device.service >/dev/null 2>&1 || true
    chroot ${TMP_rootfs_build} systemctl stop map_device.service >/dev/null 2>&1 || true
    find "${TMP_rootfs_build}/etc/systemd" -name 'map_device.service' -delete 2>/dev/null || true
    find "${TMP_rootfs_build}/lib/systemd" -name 'map_device.service' -delete 2>/dev/null || true
    find "${TMP_rootfs_build}/usr/lib/systemd" -name 'map_device.service' -delete 2>/dev/null || true
    rm -f "${TMP_rootfs_build}/usr/lib/walnutpi/service/map_device"
    rm -f "${TMP_rootfs_build}/etc/udev/rules.d/99-dev-pi.rules"
    rm -f "${TMP_rootfs_build}/lib/udev/rules.d/99-dev-pi.rules"
    rm -f "${TMP_rootfs_build}/usr/lib/udev/rules.d/99-dev-pi.rules"

    # Clean up source/version-control remnants to reduce image size
    rm -rf "${TMP_rootfs_build}/usr/lib/walnutpi/set-lcd/.git"
    rm -rf "${TMP_rootfs_build}/usr/lib/walnutpi/hcitools/.git"

    # Clean apt cache and package indexes (keep standard Debian sources.list)
    chroot ${TMP_rootfs_build} /bin/bash -c "apt-get clean"
    rm -rf "${TMP_rootfs_build}"/var/lib/apt/lists/*

    umount_chroot "$TMP_rootfs_build"

    # Build-time assertion: forbidden components must never appear in the image
    if [ -e "${TMP_rootfs_build}/etc/udev/rules.d/99-dev-pi.rules" ] || \
       [ -e "${TMP_rootfs_build}/lib/systemd/system/map_device.service" ] || \
       [ -e "${TMP_rootfs_build}/usr/lib/walnutpi/service/map_device" ]; then
        echo "Error: map_device / 99-dev-pi.rules still exist in the final rootfs"
        exit 1
    fi
}
# Parameter description:
# $1  - TMP_rootfs_build: Temporary directory for building the rootfs
# $2  - FILE_base_rootfs: Path to the base rootfs archive
# $3  - ENTER_os_ver: Operating system version selection
# $4  - FILE_apt_base: Base package list file
# $5  - FILE_apt_desktop: Desktop environment package list file
# $6  - ENTER_rootfs_type: Rootfs type (desktop or other)
# $7  - PLACE_sf_list: Installed package record file
# $8  - PATH_SOURCE: Source code path
# $9  - FIRMWARE_GIT: Firmware Git repository URL
# $10 - FILE_pip_list: pip package list file
# $11 - FILE_apt_base_board: Board base package list file
# $12 - FILE_apt_desktop_board: Board desktop environment package list file
# $13 - BOARD_MODEL: Development board model
# $14 - MODULES_ENABLE: List of kernel modules to enable
# $15 - chip_arch: Chip architecture
gen_rootfs() {
    local TMP_rootfs_build=$1
    local FILE_base_rootfs=$2
    local ENTER_os_ver=$3
    local FILE_apt_base=$4
    local FILE_apt_desktop=$5
    local ENTER_rootfs_type=$6
    local PLACE_sf_list=$7
    local PATH_SOURCE=$8
    local FIRMWARE_GIT=$9
    local FILE_pip_list=${10}
    local FILE_apt_base_board=${11}
    local FILE_apt_desktop_board=${12}
    local BOARD_MODEL=${13}
    local MODULES_ENABLE=${14}
    local chip_arch=${15}

    # Output all passed-in parameters
    echo "TMP_rootfs_build=$TMP_rootfs_build"
    echo "FILE_base_rootfs=$FILE_base_rootfs"
    echo "ENTER_os_ver=$ENTER_os_ver"
    echo "FILE_apt_base=$FILE_apt_base"
    echo "FILE_apt_desktop=$FILE_apt_desktop"
    echo "ENTER_rootfs_type=$ENTER_rootfs_type"
    echo "PLACE_sf_list=$PLACE_sf_list"
    echo "PATH_SOURCE=$PATH_SOURCE"
    echo "FIRMWARE_GIT=$FIRMWARE_GIT"
    echo "FILE_pip_list=$FILE_pip_list"
    echo "FILE_apt_base_board=$FILE_apt_base_board"
    echo "FILE_apt_desktop_board=$FILE_apt_desktop_board"
    echo "BOARD_MODEL=$BOARD_MODEL"
    echo "MODULES_ENABLE=$MODULES_ENABLE"
    cleanup() {
        echo "Cleaning up..."
        if [[ -d $TMP_rootfs_build ]]; then
            run_status "umount $TMP_rootfs_build" umount_chroot $TMP_rootfs_build
        fi
        exit 1
    }
    trap cleanup SIGINT

    echo -e "\n\n------\t build rootfs \t------"

    # Prepare the base rootfs
    _download_base_rootfs $FILE_base_rootfs $TMP_rootfs_build $ENTER_os_ver $chip_arch
    qemu_bin=""
    if [ "${chip_arch}" == "arm64" ] || [ "${chip_arch}" == "aarch64" ]; then
        qemu_bin="qemu-aarch64-static"
    elif [ "${chip_arch}" == "riscv" ] || [ "${chip_arch}" == "riscv64" ]; then
        qemu_bin="qemu-riscv64-static"
    fi
    cp /usr/bin/$qemu_bin ${TMP_rootfs_build}/usr/bin/
    chmod +x ${TMP_rootfs_build}/usr/bin/$qemu_bin
    _apt_install_base_rootfs $TMP_rootfs_build $FILE_apt_base $FILE_apt_desktop $ENTER_rootfs_type $PLACE_sf_list $FILE_base_rootfs

    _pip_install "$TMP_rootfs_build" "$FILE_pip_list"
    _add_firmware "$PATH_SOURCE" "$FIRMWARE_GIT" "$TMP_rootfs_build"

    # Install board hardware support packages from local packages/ (without adding any third-party apt sources)
    local PACKAGES_DIR="$(dirname "$FILE_apt_base_board")/packages"
    _install_local_board_packages "$TMP_rootfs_build" "$PACKAGES_DIR" "$FILE_apt_base_board"

    # Set default locale, standard Debian sources, accounts, and remove forbidden components
    _configure_clean_rootfs "$TMP_rootfs_build"

    # Set driver modules to load at boot
    MODULES_LIST=$(echo ${MODULES_ENABLE} | tr ' ' '\n')
    echo "$MODULES_LIST" >${TMP_rootfs_build}/etc/modules

    cd $TMP_rootfs_build
    trap - SIGINT EXIT
}
