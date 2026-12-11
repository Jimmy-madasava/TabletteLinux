#!/bin/bash
# Combine kernel + rootfs into the two deliverables (run as root).
#   dist/boot-linux.img   -> goes into the tablet's `recovery` partition
#   dist/debian.img.zst   -> goes to /data/linux/debian.img on the tablet's userdata
set -euo pipefail
DIST=${DIST:-$PWD/dist}; ROOT=${ROOT:?path to built rootfs dir}
KVER=${KVER:-6.6.164}
HERE=$(cd "$(dirname "$0")" && pwd)
# /lib is a symlink to usr/lib in Debian: never let tar replace it, and never keep the builder uid
tar --keep-directory-symlink --no-same-owner --no-same-permissions -C "$ROOT" -xzf "$DIST/modules.tar.gz"
chown -R 0:0 "$ROOT/usr/lib/modules" 2>/dev/null || true
[ -L "$ROOT/lib" ] || { echo "ERROR: /lib is not a symlink anymore"; exit 1; }
# initramfs: static busybox (from the rootfs, armhf) + our init
W=$(mktemp -d); mkdir -p $W/{bin,proc,sys,dev,tmp,mnt,newroot}
cp "$ROOT/bin/busybox" $W/bin/busybox
cp "$HERE/initramfs-init.sh" $W/init; chmod +x $W/init
( cd $W && find . | cpio -o -H newc 2>/dev/null | gzip -9 ) > "$DIST/initramfs.cpio.gz"
python3 "$HERE/mkboot.py" "$DIST/zImage" "$DIST/rk3288-aio.dtb" "$DIST/initramfs.cpio.gz" "$DIST/boot-linux.img"
# ext4 image with 30% headroom
MB=$(( $(du -sm "$ROOT" | cut -f1) * 13 / 10 + 512 ))   # grown to 6G on the tablet at first boot (grow-rootfs.service)
truncate -s ${MB}M "$DIST/debian.img"
mke2fs -q -t ext4 -L debian -d "$ROOT" "$DIST/debian.img"
zstd -T0 -19 -f "$DIST/debian.img" -o "$DIST/debian.img.zst"
rm -f "$DIST/debian.img"
( cd "$DIST" && sha256sum boot-linux.img debian.img.zst > SHA256SUMS )
ls -l "$DIST"/boot-linux.img "$DIST"/debian.img.zst; cat "$DIST/SHA256SUMS"
