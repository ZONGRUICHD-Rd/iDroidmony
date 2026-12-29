#!/bin/sh
# engine.sh: the engine that runs the guest's ARM code nearly as it is: WindowsiOS (https://github.com/ammaarreshi/WindowsiOS, GPL-2.0-or-later), made from Henge (https://github.com/Leviidev/Henge), with the board and devices beside this file.
#   sh ios/engine/engine.sh OUT          the test program for Linux on ARM (linux/main.c); CC= names another compiler
set -e; H=$(cd "$(dirname "$0")" && pwd); O=$1; COMMIT=0071d6975287fd720b9046dfd3bd80b6f2aa765e; mkdir -p "$O/o"; O=$(cd "$O" && pwd); U=$O/src
if [ ! -d "$U" ]; then rm -rf "$O/git" "$U.new"; git init -q "$O/git"; git -C "$O/git" fetch -q --depth 1 https://github.com/ammaarreshi/WindowsiOS.git $COMMIT; mkdir "$U.new"; git -C "$O/git" archive $COMMIT core devices host LICENSE | tar -xf - -C "$U.new"; patch -s -p1 -d "$U.new" < "$H/engine.patch"; mv "$U.new" "$U"; rm -rf "$O/git"; fi
CC="${CC:-clang} -std=gnu11 -D_GNU_SOURCE -O2 -g -fno-strict-aliasing -march=armv8.2-a+crypto+fp16 -I$H/linux -I$U/core -I$U/host -I$U/devices -I$H"
sed -E 's/([^A-Za-z0-9])_(hv_[a-z_]+)/\1\2/g; s/^_(hv_[a-z_]+)/\1/' "$U/host/enter.S" > "$O/o/enter.S" # Apple's names begin with _
for i in core/classify core/operands core/translate core/dispatch core/mmu core/memop core/exception core/sysreg core/machine devices/gicv3 devices/pcie devices/pl011 devices/pl031 devices/timer devices/virtio devices/virtio_net; do X=; [ $i != core/mmu ] || X=-mgeneral-regs-only; $CC $X -w -c "$U/$i.c" -o "$O/o/$(basename $i).o"; done
! nm "$O/o/mmu.o" | grep ' U ' | grep -E 'mem(set|cpy|move)$' || { echo "core/mmu.c calls what uses the guest's vector registers"; exit 1; }
for i in board blk console gpu tree linux/net linux/main linux/jit; do $CC -Wall -c "$H/$i.c" -o "$O/o/dm_$(basename $i).o"; done
$CC -o "$O/dvm" "$O"/o/*.o "$O/o/enter.S" -lpthread -latomic; ls -la "$O/dvm"
