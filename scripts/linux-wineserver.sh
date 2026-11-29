#!/usr/bin/env bash
# Builds the wineserver scripts/play-wine.sh uses: Wine 11.22's server with its per-process
# memory views kept in an rbtree (Wine bug 60868; upstream commits 6a4b432 and 3217449 of
# 2026-11-25, backported to 11.22 in scripts/linux/wine-11.22-server-views-rbtree.patch).
# The title maps hundreds of thousands of views; the stock server walks all of them on every map
# and unmap and keeps a core busy. Only the server is built; the protocol is unchanged, so it
# works with the distribution's Wine 11.22 client. Not needed once Wine 11.23 is installed.
#   scripts/linux-wineserver.sh [destination directory, default ~/victory-data/wine-server]
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
dest="${1:-$HOME/victory-data/wine-server}"
work="${PLAY_SRC:-$HOME/victory-data/src}"
version=11.22

client="$(wine --version 2>/dev/null || true)"
[[ "$client" == "wine-$version" ]] || echo "warning: the installed Wine is '$client', this server is $version" >&2

mkdir -p "$work" "$dest"
cd "$work"
[[ -f wine-$version.tar.xz ]] || curl -fL -o "wine-$version.tar.xz" "https://dl.winehq.org/wine/source/11.x/wine-$version.tar.xz"
rm -rf "wine-$version"
tar xf "wine-$version.tar.xz"
cd "wine-$version"
patch -p1 < "$repo/scripts/linux/wine-11.22-server-views-rbtree.patch"
./configure --enable-win64 --without-x --without-freetype --without-wayland --disable-tests --without-mingw > configure.log
grep -q '^#define HAVE_MEMFD_CREATE 1' include/config.h \
    || echo "warning: no memfd_create: the server maps through files on disk (slow)" >&2
make -j"$(nproc)" server/wineserver > make.log
install -m 755 server/wineserver "$dest/wineserver"
echo "installed $dest/wineserver"
