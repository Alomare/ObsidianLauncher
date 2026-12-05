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
# LUAJIT_X86=1 builds a 32-bit x86 compiler with the C library linked in (needs gcc-multilib), for the
# arm64 packages: LuaJIT 2.0 has no arm64 build, so an emulator (FEX, qemu) starts this one with no x86
# libraries around. 32-bit, because the 64-bit LuaJIT 2.0 needs memory below 2 GB, which qemu doesn't give.
if [ "${LUAJIT_X86:-}" = 1 ]; then
  make -C "$src" clean
  make -C "$src" -j"$(nproc)" BUILDMODE=static CC="gcc -m32" LDFLAGS=-static
else
  make -C "$src" -j"$(nproc)" BUILDMODE=static
fi
mkdir -p "$out/lua/jit"
cp "$src/src/luajit" "$out/"
cp "$src"/src/jit/*.lua "$out/lua/jit/"
echo "LuaJIT 2.0 is ready in $out"
