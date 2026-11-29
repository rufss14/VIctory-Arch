#!/usr/bin/env bash
# Builds the userptr shim renderer port 1 needs on RADV under Wine
# (scripts/linux/userptr-anyshim.c) into ~/victory-data/lib. play-wine.sh preloads it.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$HOME/victory-data/lib/userptr-anyshim.so}"
mkdir -p "$(dirname "$out")"
cc -O2 -Wall -Wextra -shared -fPIC -I/usr/include/libdrm -o "$out" "$repo/scripts/linux/userptr-anyshim.c" -ldl
echo "$out"
