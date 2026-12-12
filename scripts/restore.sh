#!/bin/bash
# Put the backed-up originals back on the connected tablet (recovery, and boot if --default had been used).
#   usage: restore.sh <emmc-serial>        (tablet running Android with adb; if Linux is the default boot, run
#   `android-boot` on the tablet itself instead, since Android cannot start)
set -euo pipefail
ID=${1:?usage: restore.sh <emmc-serial>}; D=backups/$ID
[ -f "$D/recovery.img" ] || { echo "no backup $D/recovery.img"; exit 1; }
( cd "$D" && shasum -a 256 -c recovery.img.sha256 )
[ -f "$D/boot.img" ] && ( cd "$D" && shasum -a 256 -c boot.img.sha256 )
adb wait-for-device; adb root >/dev/null 2>&1 || true; sleep 3; adb wait-for-device
SER=$(adb shell 'cat /sys/class/mmc_host/mmc0/mmc0:*/serial' | tr -d '\r\n')
[ "$SER" = "$ID" ] || { echo "connected tablet is $SER, not $ID"; exit 1; }
put() {  # put <image> <partition number> <label>
  adb push "$1" /data/local/tmp/part.img >/dev/null
  adb shell "dd if=/data/local/tmp/part.img of=/dev/block/mmcblk0p$2 bs=1048576; sync; rm /data/local/tmp/part.img" >/dev/null 2>&1
  adb exec-out "dd if=/dev/block/mmcblk0p$2 bs=1048576 2>/dev/null" | shasum -a 256 | cut -d' ' -f1 | grep -q "$(shasum -a 256 "$1" | cut -d' ' -f1)" && echo "$3 restored and verified"
}
put "$D/recovery.img" 6 recovery
if [ -f "$D/boot.img" ]; then put "$D/boot.img" 5 boot; adb shell 'rm -f /data/linux/.default-boot /data/linux/android-boot.img /data/linux/android-boot.img.sha256'; fi
