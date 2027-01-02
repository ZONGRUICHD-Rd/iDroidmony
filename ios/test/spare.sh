#!/bin/sh
# spare.sh [EROFS]: see spare.swift
set -e; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; cd "$(dirname "$0")"; cp spare.swift "$T/main.swift"; gunzip -c ext4.gz > "$T/image"; xcrun --sdk macosx swiftc -O -o "$T/test" "$T/main.swift" ../App/Spare.swift; "$T/test" "$T/image" "$@"
