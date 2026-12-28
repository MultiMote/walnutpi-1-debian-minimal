# WalnutPi clean headless build

This repository is a trimmed, cleaned-up derivative of
[`walnutpi/walnutpi-build`](https://github.com/walnutpi/walnutpi-build).
It builds a **headless (no desktop) Debian 12 bookworm image** for the
**WalnutPi ZeroW / 1B / CM1 (H618)** board, using the `walnutpi-1b` board
profile. The ZeroW uses the same image family as the 1B.

## What is different from the upstream build

- Only the `walnutpi-1b` board and the `debian12` profile are kept.
- Only the headless `server` rootfs type is supported.
- Board/hardware support packages are vendored as `.deb` files in
  `board/walnutpi-1b/debian12/packages/` and installed locally. The image
  does **not** add `apt.walnutpi.com` to its apt sources.
- The final image uses the standard Debian bookworm repositories:
  - `http://deb.debian.org/debian` (`bookworm`, `bookworm-updates`)
  - `http://security.debian.org/debian-security` (`bookworm-security`)
- The default locale is `en_US.UTF-8`; only the English locale is generated.
- The following legacy components are excluded and actively verified absent:
  - `map_device.service` and `/usr/lib/walnutpi/service/map_device`
  - `/etc/udev/rules.d/99-dev-pi.rules` (from `wpi-user`)
  - `map-device` and `wpi-user` packages
- No desktop environment, X11, LightDM, Qt, browser, or Chinese font packages
  are installed.
- The image boots to `multi-user.target` with SSH enabled. Default credentials
  match the original image: `root` / `root` and `pi` / `pi` (`pi` has
  passwordless sudo).

## Included hardware support

The vendored packages provide board-specific support without any third-party
apt source, including:

- Bluetooth (`bluez`, `hcitools`, `service-aw859-bluetooth`)
- Audio configuration (`conf-h616-audio`)
- Thermal trip configuration (`service-h616-conf-thermal-trip`)
- Display selection (`set-lcd`, `set-device`)
- Partition resize (`service-resize-part`)
- Framebuffer console handling (`service-disable-fbcon`)
- eMMC/SD handling (`service-w1b-dis-mmc2`, `initramfs-tools-hook`)
- Wi-Fi stability (`disable-wifi-random`)

Temporary build tools (`gcc`, `make`, `libc6-dev`) are installed only while
building packages such as `hcitools` and `set-lcd`, then purged before the
final image is assembled.

## Requirements

- Debian/Ubuntu host with root privileges (or use `docker.sh`)
- Network access to GitHub and `deb.debian.org` for boot, kernel, firmware,
  and the Debian base rootfs
- Host packages: `whiptail`, `bc`, `wget`, `gpg`, `debootstrap`, `qemu-user-static`,
  `kpartx`, `parted`, `dosfstools`, `device-tree-compiler`, `u-boot-tools`,
  `gcc-aarch64-linux-gnu`, `python3`, `python3-dev`, `python3-setuptools`,
  `libssl-dev`, `libelf-dev`, `libncurses-dev`, `dwarves`, and the usual
  kernel build dependencies

Install the host dependencies on Debian/Ubuntu:

```shell
sudo apt update
sudo apt install -y \
  whiptail bc wget gpg debootstrap qemu-user-static kpartx parted \
  dosfstools device-tree-compiler u-boot-tools gcc-aarch64-linux-gnu \
  gcc-arm-none-eabi cmake debian-archive-keyring curl git bison flex swig \
  libssl-dev libelf-dev libncurses-dev dwarves make build-essential gawk \
  python3 python3-dev python3-setuptools xz-utils
```

## Build

Interactive build:

```shell
sudo ./build.sh
```

Fully specified build:

```shell
sudo ./build.sh -b walnutpi-1b -v debian12 -t server
```

To skip rebuilding boot/kernel when their outputs already exist:

```shell
sudo ./build.sh -b walnutpi-1b -v debian12 -t server skip-boot skip-kernel
```

Using the provided Docker environment:

```shell
sudo ./docker.sh ./build.sh -b walnutpi-1b -v debian12 -t server
```

Individual stages:

| Script | Purpose | Output |
| --- | --- | --- |
| `./scripts/boot/build.sh` | Build bootloader and boot packages | `output/walnutpi-1b/boot/` |
| `./scripts/kernel/build.sh` | Build kernel, modules, DTB, and headers packages | `output/walnutpi-1b/kernel/` |
| `./scripts/rootfs/build.sh` | Build the clean Debian rootfs tarball | `output/walnutpi-1b/rootfs_debian12_server.tar.gz` |
| `./scripts/image/build.sh` | Assemble the final `.img` | `output/` |

## Layout

- `board/walnutpi-1b/board.conf` — board, kernel, bootloader, and image version
- `board/walnutpi-1b/debian12/apt-base` — minimal runtime package list
- `board/walnutpi-1b/debian12/wpi-base` — vendored hardware `.deb` list
- `board/walnutpi-1b/debian12/apt-del` — build-time-only packages to purge
- `board/walnutpi-1b/debian12/packages/` — vendored hardware `.deb` files
- `scripts/rootfs/__gen.sh` — rootfs generation and clean-image configuration
- `scripts/image/__make_prepare.sh` — boot/kernel package staging and final cleanup
