#!/bin/sh
# Builds the LuaJIT 2.0 compiler Obsidian uses into target/luajit (needs git, make and a C compiler).
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
src=$root/target/luajit-src
out=$root/target/luajit
# A cache can bring the folder back without a working .git; git would then act on the Obsidian repo.
if [ ! -f "$src/.git/HEAD" ]; then
  rm -rf "$src"
  git clone --quiet https://github.com/LuaJIT/LuaJIT "$src"
fi
git -C "$src" checkout --quiet 2410b57
# LUAJIT_STATIC=1 links the C library in too, for the arm64 packages: LuaJIT 2.0 has no arm64 build,
# so they carry this x86_64 one, which an emulator (FEX, qemu) starts with no x86_64 libraries around.
if [ "${LUAJIT_STATIC:-}" = 1 ]; then
  make -C "$src" clean
  make -C "$src" -j"$(nproc)" BUILDMODE=static LDFLAGS=-static
else
  make -C "$src" -j"$(nproc)" BUILDMODE=static
fi
mkdir -p "$out/lua/jit"
cp "$src/src/luajit" "$out/"
cp "$src"/src/jit/*.lua "$out/lua/jit/"
echo "LuaJIT 2.0 is ready in $out"
