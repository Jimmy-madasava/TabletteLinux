#!/bin/bash
# Build the Debian bookworm armhf kiosk rootfs into $1 (run as root, needs qemu-user-static + binfmt).
set -euo pipefail
R=${1:?usage: build-rootfs.sh <dir>}
HERE=$(cd "$(dirname "$0")" && pwd)
rm -rf "$R"
debootstrap --arch=armhf --foreign --variant=minbase --components=main,non-free-firmware \
  --include=systemd,systemd-sysv,udev,dbus,kmod,libpam-systemd,network-manager,wpasupplicant,openssh-server,cage,chromium,fonts-dejavu-core,alsa-utils,bluez,ca-certificates,sudo,iproute2,iputils-ping,less,nano,curl,libgl1-mesa-dri,libegl1,seatd,rfkill,procps,e2fsprogs,xwayland,locales,tzdata,busybox-static,firmware-brcm80211,zstd \
  bookworm "$R" http://deb.debian.org/debian
cp /usr/bin/qemu-arm-static "$R/usr/bin/"
chroot "$R" /debootstrap/debootstrap --second-stage
cp -a "$HERE/overlay/." "$R/"
chroot "$R" useradd -m -s /bin/bash -G video,audio,input,render,sudo kiosk
chroot "$R" passwd -l kiosk >/dev/null
chroot "$R" passwd -l root >/dev/null
echo rk3288-kiosk > "$R/etc/hostname"
chroot "$R" systemctl enable kiosk.service first-boot-id.service fw-sync.service NetworkManager.service ssh.service serial-getty@ttyGS0.service
chroot "$R" systemctl set-default graphical.target
chroot "$R" systemctl mask getty@tty1.service
# per-unit wifi/bt firmware is synced from /data/linux/firmware at boot (fw-sync.service)
chroot "$R" apt-get clean
rm -rf "$R"/var/lib/apt/lists/* "$R"/usr/share/doc/* "$R"/usr/share/man/* "$R/usr/bin/qemu-arm-static"
du -sh "$R"
