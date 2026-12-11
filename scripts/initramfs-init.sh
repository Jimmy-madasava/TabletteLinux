#!/bin/busybox sh
/bin/busybox --install -s /bin
mkdir -p /proc /sys /dev /tmp /mnt/data /newroot
mount -t proc proc /proc; mount -t sysfs sys /sys; mount -t devtmpfs dev /dev
echo 3 > /proc/sys/kernel/printk
exec </dev/tty0 >/dev/tty0 2>&1
echo "== rk3288 kiosk initramfs =="

debugshell() {
  echo "!! $1"; echo "debug shell on this screen and on USB serial (ttyGS0)"
  ( for i in 1 2 3 4 5 6 7 8 9 10; do [ -c /dev/ttyGS0 ] && break; sleep 1; done
    while true; do setsid sh -c 'exec sh </dev/ttyGS0 >/dev/ttyGS0 2>&1'; sleep 1; done ) &
  exec setsid sh
}

# wait for eMMC
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ -b /dev/mmcblk0 ] && break; sleep 1; done
[ -b /dev/mmcblk0 ] || debugshell "no /dev/mmcblk0"

# Rockchip parameter block (PARM) lives at LBA 0x2000. Its mtdparts give partition
# offsets relative to LBA 0x2000. Works on any tablet of the family (layout differs).
dd if=/dev/mmcblk0 of=/tmp/parm bs=512 skip=8192 count=32 2>/dev/null
HEX=$(tr '\000-\037\177-\377' ' ' < /tmp/parm | grep -o '@0x[0-9A-Fa-f]*(userdata)' | head -n1 | sed 's/@\(0x[0-9A-Fa-f]*\)(userdata)/\1/')
[ -n "$HEX" ] || debugshell "cannot find userdata in PARM block"
START=$(( HEX + 8192 ))
echo "userdata starts at sector $START"

modprobe loop 2>/dev/null
[ -b /dev/loop0 ] || mknod /dev/loop0 b 7 0
losetup -o $(( START * 512 )) /dev/loop0 /dev/mmcblk0 || debugshell "losetup userdata failed"
mount -t ext4 -o rw,noatime /dev/loop0 /mnt/data || debugshell "cannot mount userdata (ext4)"
[ -f /mnt/data/linux/debian.img ] || debugshell "/data/linux/debian.img not found"

[ -b /dev/loop1 ] || mknod /dev/loop1 b 7 1
losetup /dev/loop1 /mnt/data/linux/debian.img || debugshell "losetup debian.img failed"
mount -t ext4 -o rw,noatime /dev/loop1 /newroot || debugshell "cannot mount debian.img"
[ -e /newroot/lib/systemd/systemd ] || debugshell "no systemd in debian.img"

# per-unit firmware (Bluetooth patch taken from the tablet'"'"'s own Android) must exist BEFORE the kernel
# initialises the controller, i.e. before systemd starts: copy it into the new root now
mkdir -p /newroot/lib/firmware/brcm
cp /mnt/data/linux/firmware/*.hcd /newroot/lib/firmware/brcm/ 2>/dev/null
mkdir -p /newroot/data /newroot/proc /newroot/sys /newroot/dev
mount --move /mnt/data /newroot/data 2>/dev/null || true
umount /proc /sys 2>/dev/null
mount --move /dev /newroot/dev 2>/dev/null
exec switch_root /newroot /sbin/init
