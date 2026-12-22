#!/bin/sh
# Собирает kaskad.exe для Windows x64 (нужен mingw-w64: brew install mingw-w64).
set -e
cd "$(dirname "$0")"
x86_64-w64-mingw32-gcc -nostdlib -Wl,-e,start -Wl,--subsystem,windows -s \
    -o kaskad.exe kaskad_win.s -lkernel32 -luser32 -lgdi32
echo "Готово: $(pwd)/kaskad.exe ($(wc -c < kaskad.exe) байт)"
