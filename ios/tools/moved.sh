#!/bin/sh
# moved.sh: the repository was called iDroidmony, and a runner keeps one folder for each name. What the old one has in build/ (downloads, compiled parts) comes along, once.
O=${GITHUB_WORKSPACE:-/nowhere}/../../iDroidmony/iDroidmony/build; [ -e build ] || [ ! -d "$O" ] || { mv "$O" build && echo "build/ taken over from iDroidmony"; }; mkdir -p build
