#!/bin/sh
# Собирает kaskad.exe для Windows x64 (нужен mingw-w64: brew install mingw-w64).
set -e
cd "$(dirname "$0")"
RES="$(mktemp -d)"
trap 'rm -rf "$RES"' EXIT
x86_64-w64-mingw32-windres -O coff -o "$RES/res.o" kaskad.rc    # манифест: масштаб экрана
x86_64-w64-mingw32-gcc -nostdlib -Wl,-e,start -Wl,--subsystem,windows -s \
    -o kaskad.exe kaskad_win.s "$RES/res.o" -lkernel32 -luser32 -lgdi32 -ladvapi32 -lgdiplus
echo "Готово: $(pwd)/kaskad.exe ($(wc -c < kaskad.exe) байт)"
