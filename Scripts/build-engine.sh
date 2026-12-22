#!/bin/sh
set -eu
src=$1
rev=78caa9eebd847ffad4abe3d7522972e26dc91a3a
mkdir -p builds/engine/licenses
if [ ! -d "$src" ]; then
    git clone --depth 1 --branch v1.5.1 https://github.com/outpace-stream/outpace-engine.git "$src"
fi
test "$(git -C "$src" rev-parse HEAD)" = "$rev"
test -z "$(git -C "$src" status --porcelain)"
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-"$PWD/builds/target"}
(cd "$src" && cargo build --locked --release -p ace-engine --bin outpace --target aarch64-apple-darwin)
cp "$CARGO_TARGET_DIR/aarch64-apple-darwin/release/outpace" builds/engine/outpace-bin
lipo -verify_arch arm64 builds/engine/outpace-bin
cp "$src/LICENSE" builds/engine/licenses/
git -C "$src" archive --prefix=outpace-1.5.1/ --format=tar.gz HEAD > builds/engine/licenses/source.tar.gz
