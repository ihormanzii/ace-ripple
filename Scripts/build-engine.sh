#!/bin/sh
set -eu
version=1.6.0
src=${1:-builds/outpace-$version}
mkdir -p builds/engine/licenses
if [ ! -d "$src" ]; then
    git clone --depth 1 --branch "v$version" https://github.com/outpace-stream/outpace-engine.git "$src"
fi
rev=$(git -C "$src" rev-parse --verify "refs/tags/v$version^{commit}")
test "$(git -C "$src" rev-parse HEAD)" = "$rev" || {
    echo "Unexpected Outpace commit in $src for v$version" >&2
    exit 1
}
test -z "$(git -C "$src" status --porcelain)"
echo "Building Outpace v$version ($rev)"
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-"$PWD/builds/target"}
# Keep local paths out of panic messages and embedded source locations.
export RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=$HOME=/home/build"
(cd "$src" && cargo build --locked --release -p ace-engine --bin outpace --target aarch64-apple-darwin)
cp "$CARGO_TARGET_DIR/aarch64-apple-darwin/release/outpace" builds/engine/outpace-bin
lipo builds/engine/outpace-bin -verify_arch arm64
cp "$src/LICENSE" builds/engine/licenses/
git -C "$src" archive --prefix="outpace-$version/" --format=tar.gz HEAD > builds/engine/licenses/source.tar.gz
printf '%s\n' "$version" > builds/engine/version
