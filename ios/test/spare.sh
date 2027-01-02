#!/bin/sh
# spare.sh [EROFS]: see spare.swift
set -e; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; cd "$(dirname "$0")"; gunzip -c ext4.gz > "$T/image"; xcrun --sdk macosx swiftc -O -o "$T/test" -parse-as-library spare.swift ../App/Spare.swift; "$T/test" "$T/image" "$@"
