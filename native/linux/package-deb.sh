#!/bin/sh
# Run in a Debian 13 amd64 checkout with the Linux build dependencies plus
# git, dpkg-dev and file. Build only committed sources; never install on the host.
set -eu
umask 022
cd "$(dirname "$0")/../.."
if [ "$(dpkg --print-architecture)" != amd64 ] || ! grep -qx '13\..*' /etc/debian_version; then
    echo 'Build this release on Debian 13 amd64.' >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
revision=$(git rev-parse --verify HEAD)
SOURCE_DATE_EPOCH=$(git show -s --format=%ct "$revision")
export SOURCE_DATE_EPOCH
src=$work/gxde-computer-use
doc=$work/doc
mkdir "$doc"
git archive --format=tar --prefix=gxde-computer-use/ -o "$work/source.tar" "$revision" -- \
    CMakeLists.txt package.json LICENSE ':(glob)*NOTICE.md' native/include native/linux
tar -xf "$work/source.tar" -C "$work"
gzip -n < "$work/source.tar" > "$doc/source.tar.gz"
cp "$src/"*NOTICE.md "$doc/NOTICE.md"
cat > "$doc/copyright" <<EOF
GXDE Computer Use Linux helper — GXDE Computer Use contributors
Source: https://github.com/jiwangyihao/dsh-computer-use-gxde/tree/$revision
The corresponding Linux source is included in source.tar.gz.
See NOTICE.md for attribution and third-party terms.

EOF
cat "$src/LICENSE" >> "$doc/copyright"
ln -s copyright "$doc/LICENSE"

export DEB_BUILD_MAINT_OPTIONS=hardening=+all
CXXFLAGS="$(dpkg-buildflags --get CPPFLAGS) $(dpkg-buildflags --get CXXFLAGS) -ffile-prefix-map=$work=."
LDFLAGS=$(dpkg-buildflags --get LDFLAGS)
export CXXFLAGS LDFLAGS
cmake -S "$src" -B "$work/build" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr \
    -DCMAKE_SKIP_RPATH=ON -DGXDE_DEB_DOCS="$doc"
cmake --build "$work/build" --parallel "${CMAKE_BUILD_PARALLEL_LEVEL:-4}" --target package
mkdir -p build-deb
set -- "$work"/build/gxde-computer-use_*_amd64.deb
cp "$1" build-deb/
cd build-deb
sha256sum "${1##*/}" | tee "${1##*/}.sha256"
printf 'Source: %s\n' "$revision"
