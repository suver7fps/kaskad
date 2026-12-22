# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

«Каскад» (kaskad) is an original falling-block game written entirely in assembly, with one hand-written source per platform. Comments and UI text are in Russian. Small binary size is a goal.

## Build

```bash
clang -o kaskad kaskad.s        # terminal version, macOS ARM64
./mac/build-mac.sh              # mac/Kaskad.app (Cocoa, ad-hoc signed)
./win/build-win.sh              # win/kaskad.exe (needs: brew install mingw-w64)
./android/build-android.sh      # android/kaskad.apk (Android SDK, platform 36, NDK, JDK; no Gradle)
```

`build-android.sh` picks the newest installed NDK and build-tools; override with `ANDROID_HOME` / `ANDROID_NDK`. It signs with `~/.android/debug.keystore`, creating it if missing.

## Test

Only the Windows version has an automated test:

```bash
cd win/test && python3 test.py ../kaskad.exe
```

`sim.py` interprets the machine code of the built exe (disassembled with mingw `objdump`) against stubbed Win32 calls. It also checks stack alignment, callee-saved registers and leaked GDI objects. `test.py` is one linear scenario (gravity, keys, pause, 1–4 line clears, random games, quit) and writes rendered frames as `*.svg` to the current directory; a run takes a little over a minute. The interpreter supports only the instructions and Win32 functions the game uses, so a new one must be added to `sim.py`. The exe has not been run on real Windows.

Android is checked by hand in an emulator:

```bash
adb install -r android/kaskad.apk
adb shell am start -n local.kaskad.game/android.app.NativeActivity
adb shell input keyevent 62     # space = hard drop
```

## Architecture

The four sources (`kaskad.s`, `mac/kaskad_mac.s`, `win/kaskad_win.s`, `android/kaskad_android.s`) share no code. The game logic is duplicated with the same routine names (`cells`/`collide`, `try_move`, `rotate`, `clear_lines`, `lock_piece`, `spawn`, `new_game`), so a rule change must be made in all four. `kaskad-paste.txt` is a fifth copy: a paste-into-Terminal script embedding `kaskad.s` with comments and extra whitespace stripped. No script generates it; update it whenever `kaskad.s` changes.

**Data block.** State, tables and strings live in one block labelled `data`, addressed from a base register held throughout: `x28` on ARM64, `r15` on x86-64. The `ST_*` state offsets and `O_SHAPES`/`O_POINTS`/`O_KICKS` are the same in all versions; the other `O_*` offsets differ per file. `ST_LAST` holds nanoseconds in the two macOS versions and milliseconds on Windows and Android. `.equ` offsets and the `.org` directives in the data section must agree. `.org` catches a table that overruns the next offset, but nothing checks that a table's reader uses the right size.

**Entry points from the OS** (AppKit methods, `WndProc`, NativeActivity callbacks) must save callee-saved registers and reload the base register before touching state.

**Shapes and board.** A piece is four 16-bit masks (one per rotation), bit = row*4+col. Board cells are 0 for empty, 1–7 for piece colors; 8 marks the ghost and appears only in `ST_VIEW`, which is composed from board, ghost and current piece for drawing (`build_view`; inline in the renderer in `kaskad.s`).

**Strings** are looked up by 1-based position in a sequential list, so inserting one shifts the `S_*`/`T_*` constants after it. Windows strings are UTF-16 `.short` values with the text in a trailing comment.

**Platform layers:**
- Terminal: raw termios plus ANSI 256-color output built in a frame buffer.
- Mac: Objective-C classes created at runtime, all calls through `objc_msgSend`. Drawing an `NSString` changes the Core Graphics stroke color, so set it again before stroking.
- Windows: Win32 and GDI with no C runtime (`-nostdlib`, entry `start`), drawn to a memory DC and copied with `BitBlt`.
- Android: NativeActivity with no Java. Pixels are written directly into the `ANativeWindow` buffer, `layout` computes geometry from the window size, and a `timerfd` on the main looper drives the game. Text uses a 5×7 bitmap font: `font.inc` is generated from `gen_font.py` (glyphs, strings and colors) on every build, so edit the Python file.

**ARM64 offset limits.** `ldp`/`stp` reach only 252 bytes for `w` registers and 504 for `x`, so fields further into the data block need separate `ldr`/`str`.
