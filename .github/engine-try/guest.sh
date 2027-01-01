#!/bin/sh
# guest.sh OUT [COMMIT]: what the machine needs besides a firmware, as ios/mac.sh takes it: out of release 0.2.2, with the first file system that lies in ios/guest/made here (or did in COMMIT).
set -e; cd "$(dirname "$0")/../.."; O=$1; REL=$(sed -n 's/.*REL=\([0-9.]*\);.*/\1/p' ios/mac.sh | head -1); SUM=$(sed -n 's/.*SUM=\([0-9a-f]\{64\}\).*/\1/p' ios/mac.sh | head -1); I=$HOME/release-$REL.ipa
echo "$SUM  $I" | sha256sum -c - > /dev/null 2>&1 || { curl -sSfL --retry 5 -o "$I" "https://github.com/ZONGRUICHD-Rd/Droidmony/releases/download/ios-v$REL/Droidmony-iOS-$REL-unsigned.ipa"; echo "$SUM  $I" | sha256sum -c -; }
rm -rf "$O"; mkdir -p "$O"; python3 -I - "$I" "$O" <<'P'
import sys, zipfile
z = zipfile.ZipFile(sys.argv[1]); A = 'Payload/Droidmony.app/guest/'
for n in ('kernel', 'guest.erofs', 'data.sparse'): open(sys.argv[2] + '/' + n, 'wb').write(z.read(A + n))
P
if [ -n "$2" ]; then git fetch -q --depth 1 origin "$2"; git show FETCH_HEAD:ios/guest/made/initrd > "$O/initrd"; else cp ios/guest/made/initrd "$O/initrd"; fi; ls -la "$O"
