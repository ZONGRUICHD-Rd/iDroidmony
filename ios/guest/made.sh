#!/bin/sh
# made.sh: writes ios/guest/made/initrd, the machine's first file system as ios/mac.sh puts it into the app: its first program (host.cc, groups.h, chip.h, first.h, apps.h, frozen.h, image.h, pace.h, prepare.cc, screen.cc, phone.cc), and Droidmony's runtime and drivers as they are in this repository. A Mac
# can not make them without a sysroot of Linux. To be run after each change to them (or to protocol/, overlay/), after ios/guest/host.sh and ios/guest/files.sh.
#   HOST=the program, if not build/ios/host   FILES=the tree, if not build/ios/new   made.sh check: is made/initrd of the sources that are here?
set -e; cd "$(dirname "$0")/../.."; M=ios/guest/made
S=$( { cat ios/guest/host.cc ios/guest/prepare.cc ios/guest/screen.cc ios/guest/phone.cc ios/guest/host.h ios/guest/phone.h ios/guest/groups.h ios/guest/chip.h ios/guest/first.h ios/guest/apps.h ios/guest/frozen.h ios/guest/image.h ios/guest/pace.h; for f in $(find runtime drivers protocol overlay -type f ! -path '*/mesa/*' ! -path '*/vulkan/*' | LC_ALL=C sort); do echo "$f"; cat "$f"; done; } | tr -d '\r' | { sha256sum 2> /dev/null || shasum -a 256; } | cut -c1-64)
if [ "$1" = check ]; then [ "$S" = "$(tr -d '\r\n' < $M/sources)" ] || { echo "ios/guest, runtime, drivers, protocol or overlay has changed since ios/guest/made/initrd was made: run ios/guest/host.sh, ios/guest/files.sh and ios/guest/made.sh on Linux"; exit 1; }; exit 0; fi
mkdir -p $M; ${PYTHON:-python3} ios/tools/initrd.py "$M/initrd" "${HOST:-build/ios/host}" "${FILES:-build/ios/new}"; echo "$S" > $M/sources; ls -la $M
