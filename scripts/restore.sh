#!/bin/bash
# Put the backed-up original recovery back on the connected tablet.   usage: restore.sh <emmc-serial>
set -euo pipefail
ID=${1:?usage: restore.sh <emmc-serial>}; IMG=backups/$ID/recovery.img
[ -f "$IMG" ] || { echo "no backup $IMG"; exit 1; }
( cd "backups/$ID" && shasum -a 256 -c recovery.img.sha256 )
adb wait-for-device; adb root >/dev/null 2>&1 || true; sleep 3; adb wait-for-device
SER=$(adb shell 'cat /sys/class/mmc_host/mmc0/mmc0:*/serial' | tr -d '\r\n')
[ "$SER" = "$ID" ] || { echo "connected tablet is $SER, not $ID"; exit 1; }
adb push "$IMG" /data/local/tmp/rec.img >/dev/null
adb shell "dd if=/data/local/tmp/rec.img of=/dev/block/mmcblk0p6 bs=1048576; sync; rm /data/local/tmp/rec.img" >/dev/null 2>&1
adb exec-out "dd if=/dev/block/mmcblk0p6 bs=1048576 2>/dev/null" | shasum -a 256 | cut -d' ' -f1 | grep -q "$(cut -d' ' -f1 backups/$ID/recovery.img.sha256)" && echo "recovery restored and verified"
