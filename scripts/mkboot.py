#!/usr/bin/env python3
"""Build a Rockchip Android boot image (zImage + initramfs + RSCE holding the dtb).

Standalone: no vendor image needed. The RK3288 vendor loader checks an `id` in the
header, a SHA-1 over kernel, ramdisk, second (each followed by its size) and then
tags_addr, page_size, hdr[40:48], name, cmdline. Verified bit-exact against two
original images (reverse-engineered from the loader's verification routine).

usage: mkboot.py zImage rk-kernel.dtb initramfs.cpio.gz out.img
"""
import hashlib, struct, sys

PS = 16384
KERNEL_ADDR, RAMDISK_ADDR, SECOND_ADDR, TAGS_ADDR = 0x60408000, 0x62000000, 0x60F00000, 0x60088000

def rsce(dtb: bytes) -> bytes:
    hdr = bytearray(512)
    hdr[0:4] = b'RSCE'
    hdr[8:12] = bytes([1, 1, 1, 0])          # header blocks, table offset, entry blocks
    hdr[12:16] = struct.pack('<I', 1)        # one entry
    ent = bytearray(512)
    ent[0:4] = b'ENTR'; ent[4:4 + len('rk-kernel.dtb')] = b'rk-kernel.dtb'
    ent[260:268] = struct.pack('<II', 2, len(dtb))   # data starts at block 2
    pad = (-len(dtb)) % 512
    return bytes(hdr) + bytes(ent) + dtb + b'\0' * pad

def main(zimage, dtb, initrd, out):
    k, r, s = open(zimage, 'rb').read(), open(initrd, 'rb').read(), rsce(open(dtb, 'rb').read())
    # the RK loader mis-handles sizes that are not sector aligned: pad (the kernel ignores zero padding after a gzip cpio)
    k += b'\0' * ((-len(k)) % 512); r += b'\0' * ((-len(r)) % 512)
    h = bytearray(PS)
    h[0:8] = b'ANDROID!'
    h[8:44] = struct.pack('<9I', len(k), KERNEL_ADDR, len(r), RAMDISK_ADDR, len(s), SECOND_ADDR, TAGS_ADDR, PS, 0)
    sha = hashlib.sha1()
    for b, off in ((k, 8), (r, 16), (s, 24)):
        sha.update(b); sha.update(h[off:off + 4])
    for a, b2 in ((32, 36), (36, 40), (40, 48), (48, 64), (64, 576)):
        sha.update(h[a:b2])
    h[576:608] = sha.digest().ljust(32, b'\0')
    pad = lambda b: b + b'\0' * ((-len(b)) % PS)
    open(out, 'wb').write(bytes(h) + pad(k) + pad(r) + pad(s))
    print(f'wrote {out}: kernel={len(k)} ramdisk={len(r)} rsce={len(s)}')

if __name__ == '__main__':
    if len(sys.argv) != 5: sys.exit(__doc__)
    main(*sys.argv[1:])
