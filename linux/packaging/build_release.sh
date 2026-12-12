#!/usr/bin/env bash
# Builds the Linux release and the tarball for GitHub releases.
#
#   linux/packaging/build_release.sh
#
# Needs Flutter and the Linux desktop build tools:
#   sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libpulse-dev
# Result in build/linux-release/:
#   saq-listener-<version>-linux-x64.tar.gz   (the release asset)
#   saq-listener-linux-x64.tar.gz             (same file, for a permanent
#                                              releases/latest/download link)
# Set FLUTTER to use a Flutter other than the one on the PATH.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"
flutter="${FLUTTER:-flutter}"

# version from pubspec.yaml (without the build number)
version="$(sed -nE 's/^version:[[:space:]]*([0-9.]+).*/\1/p' pubspec.yaml | head -1)"
[ -n "$version" ] || { echo "No version in pubspec.yaml" >&2; exit 1; }
echo "SAQ Listener $version"

"$flutter" build linux --release

name="saq-listener-$version-linux-x64"
out="$root/build/linux-release"
stage="$out/$name"
rm -rf "$stage"
mkdir -p "$stage"
cp -a build/linux/x64/release/bundle/. "$stage/"
cp linux/packaging/install.sh linux/packaging/uninstall.sh "$stage/"
cp LICENSE "$stage/LICENSE.txt"
chmod 755 "$stage/saq_listener" "$stage/install.sh" "$stage/uninstall.sh"

tar -C "$out" --owner=0 --group=0 -czf "$out/$name.tar.gz" "$name"
cp "$out/$name.tar.gz" "$out/saq-listener-linux-x64.tar.gz"
rm -rf "$stage"
sha256sum "$out/$name.tar.gz"
