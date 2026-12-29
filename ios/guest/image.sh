#!/bin/sh
# image.sh OUT: everything the virtual machine needs besides a firmware: OUT/kernel, OUT/initrd (the first program), OUT/guest.erofs (Droidmony's own files, the runtime), OUT/data.sparse (an empty data disk).
#   KERNEL=arch/arm64/boot/Image BUSYBOX=a static aarch64 busybox sh ios/guest/image.sh OUT     Needed: build/ (runtime, drivers, chip, gles), build/ios (host, vulkan.tu.so, vulkan.venus.so), mkfs.erofs, mke2fs, cpio, python3
set -e; cd "$(dirname "$0")/../.."; O=$1; T=build/ios/image; rm -rf "$T"; mkdir -p "$O" "$T/g/files/numbers" "$T/i/dev" "$T/i/proc" "$T/i/sys"
[ ! -f build/vulkan.tu.so ] || mv build/vulkan.tu.so "$T/turnip"; cp build/ios/vulkan.tu.so build/vulkan.tu.so; r=0; sh tools/stage.sh "$T/s" phone || r=1; rm build/vulkan.tu.so; [ ! -f "$T/turnip" ] || mv "$T/turnip" build/vulkan.tu.so; [ $r = 0 ]
for p in system chip_prod sys_prod vendor cust; do [ ! -d "$T/s/root/$p" ] || mv "$T/s/root/$p" "$T/g/files/$p"; done; mv "$T/s/root" "$T/g/files/top"
cp build/msh "$T/g/msh"; cp "${BUSYBOX:-build/ios/busybox}" "$T/g/busybox"; cp build/ios/vulkan.venus.so "$T/g/venus.so"; chmod 755 "$T/g/msh" "$T/g/busybox"; cp build/msh.entry "$T/g/files/numbers/entry"; cp runtime/calls.h "$T/g/files/numbers/calls"
chmod -R u+rwX,go+rX "$T/g"; mkfs.erofs -zlz4hc -T0 --all-root "$O/guest.erofs" "$T/g" > /dev/null
cp build/ios/host "$T/i/init"; chmod 755 "$T/i/init"; (cd "$T/i"; find . | LC_ALL=C sort | cpio -o -H newc -R 0:0 --quiet) | gzip -9n > "$O/initrd"; cp "${KERNEL:-build/ios/Image}" "$O/kernel"
# a file of 64 GB of which almost nothing is there yet; the app makes it from the list of the parts that are
rm -f "$T/data"; truncate -s 64G "$T/data"; mke2fs -q -t ext4 -O ^has_journal,^metadata_csum -E lazy_itable_init=1,nodiscard,root_owner=0:0 -m 0 -i 65536 -L data "$T/data"; tune2fs -O has_journal -J size=32 "$T/data" > /dev/null
python3 ios/guest/sparse.py "$T/data" "$O/data.sparse"; rm -rf "$T"; ls -la "$O"
