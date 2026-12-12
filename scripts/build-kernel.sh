#!/bin/bash
# Cross-compile Linux for the RK3288 AIO tablet. Output in $OUT (default ./dist).
set -euo pipefail
KVER=${KVER:-6.6.164}
OUT=${OUT:-$PWD/dist}; mkdir -p "$OUT"
REPO=$PWD
[ -f linux-$KVER.tar.xz ] || curl -fsSL -o linux-$KVER.tar.xz https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-$KVER.tar.xz
[ -d linux-$KVER ] || tar xf linux-$KVER.tar.xz
cd linux-$KVER
# local kernel patches (kernel/patches/*.patch), applied once
for p in "$REPO"/kernel/patches/*.patch; do
  [ -e "$p" ] || continue
  if patch -p1 -R --dry-run -s < "$p" >/dev/null 2>&1; then echo "patch already applied: $(basename "$p")"
  else patch -p1 -N -s < "$p" || { echo "patch FAILED: $p"; exit 1; }; echo "applied: $(basename "$p")"; fi
done
cp "$REPO/dts/rk3288-aio.dts" arch/arm/boot/dts/rockchip/
grep -q rk3288-aio arch/arm/boot/dts/rockchip/Makefile || \
  sed -i 's/rk3288-evb-act8846.dtb/rk3288-evb-act8846.dtb \\\n\t\t\t\t\t\t\t\trk3288-aio.dtb/' arch/arm/boot/dts/rockchip/Makefile
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-
make multi_v7_defconfig
cat "$REPO/kernel/aio.config" >> .config
make olddefconfig
make -j"$(nproc)" zImage dtbs modules
rm -rf "$OUT/modroot"; make modules_install INSTALL_MOD_PATH="$OUT/modroot" >/dev/null
cp arch/arm/boot/zImage arch/arm/boot/dts/rockchip/rk3288-aio.dtb .config "$OUT/"
tar --owner=0 --group=0 -C "$OUT/modroot" -czf "$OUT/modules.tar.gz" .
echo "kernel $KVER built into $OUT"
