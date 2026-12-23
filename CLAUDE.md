# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

«Каскад» (kaskad) is an original falling-block game written entirely in assembly, with one hand-written source per platform. Comments and UI text are in Russian. Small binary size is a goal.

## Build

```bash
clang -o kaskad kaskad.s        # terminal version, macOS ARM64
python3 make-paste.py           # kaskad-paste.txt, from kaskad.s
./mac/build-mac.sh              # mac/Kaskad.app (Cocoa, ad-hoc signed)
./win/build-win.sh              # win/kaskad.exe (needs: brew install mingw-w64)
./android/build-android.sh      # android/kaskad.apk (Android SDK, platform 36, NDK, JDK; no Gradle)
```

`build-android.sh` picks the newest installed NDK and build-tools; override with `ANDROID_HOME` / `ANDROID_NDK`. It signs with `~/.android/debug.keystore`, creating it if missing.

## Test

Only the Windows version has automated tests:

```bash
cd win/test && python3 test.py ../kaskad.exe   # game scenario, about seven minutes
python3 dpi.py ../kaskad.exe                   # display scaling and window resizing, seconds
```

`sim.py` interprets the machine code of the built exe (disassembled with mingw `objdump`) against stubbed Win32 and GDI+ calls. It also checks stack alignment, callee-saved registers and leaked GDI objects. `test.py` is one linear scenario (gravity, keys, pause, 1–4 line clears, record and mode, held keys, duel, team, random games, quit) and writes rendered frames as `*.svg` to the current directory. The interpreter supports only the instructions and Win32 functions the game uses, so a new one must be added to `sim.py`. The exe has also been run by hand on Windows 11 ARM (x64 emulation, 100–175% scaling), not on an x64 PC.

Android is checked by hand in an emulator:

```bash
adb install -r android/kaskad.apk
adb shell am start -n local.kaskad.game/android.app.NativeActivity
adb shell input keyevent 62     # space = hard drop
```

## Architecture

The four sources (`kaskad.s`, `mac/kaskad_mac.s`, `win/kaskad_win.s`, `android/kaskad_android.s`) share no code. The game logic is duplicated with the same routine names (`cells`/`collide`, `try_move`, `rotate`, `clear_lines`, `lock_piece`, `spawn`, `new_game`), so a rule change must be made in all four. The block headed «логика игры» is kept identical in `kaskad.s` and `mac/kaskad_mac.s`; edit both together. Android has only the two single-player modes and keeps its own smaller state layout. `kaskad-paste.txt` is a fifth copy: a paste-into-Terminal script embedding `kaskad.s` with comments and extra whitespace stripped. Regenerate it with `make-paste.py` whenever `kaskad.s` changes.

**Data block.** State, tables and strings live in one block labelled `data`, addressed from a base register held throughout: `x28` on ARM64, `r15` on x86-64. The `ST_*` state offsets are the same in the terminal, Mac and Windows versions and differ on Android; the `O_*` offsets differ per file. `ST_LAST` holds nanoseconds in the two macOS versions and milliseconds on Windows and Android. `.equ` offsets and the `.org` directives in the data section must agree. `.org` catches a table that overruns the next offset, but nothing checks that a table's reader uses the right size.

**Entry points from the OS** (AppKit methods, `WndProc`, NativeActivity callbacks) must save callee-saved registers and reload the base register before touching state.

**Shapes and board.** A piece is four 16-bit masks (one per rotation), bit = row*4+col. Board cells are 0 for empty, 1–7 for piece colors; 8 marks the ghost and appears only in `ST_VIEW`, which `build_view` composes from board, ghost and current piece for drawing; 11 is a garbage cell sent by the opponent. The board is `ST_W` cells wide: 10, or 16 in team mode.

**Two players** (terminal, Mac, Windows). `ST_MODE` 2 is a duel on two boards, 3 is a team on one wide board. Game routines always act on the loaded player; the other one is parked in `ST_SAVE` (same field offsets) and, in a duel, `ST_BOARD2`. `swap_player` exchanges them and must be called in pairs, so that `ST_PLAYER` is 0 between events. In a duel, clearing n lines sends n−1 garbage rows, and both players get the same piece sequence because they start from the same `ST_RNG`; nothing else may draw from it (`garbage` picks its hole from the clock). In team mode pieces pass through each other; `unstick` lifts a piece when the board changes under it. Action codes with bit 7 set belong to the right player (arrows, Enter). Mac and Windows ignore system key repeat and repeat held keys themselves (`ST_HELD`, `hold`), since the OS repeats only the last key pressed; a terminal cannot do this.

**Mode and records.** `ST_MODE` 1 is the constant-speed mode: `clear_lines` keeps the level at 1, which fixes both speed and score multiplier. `ST_REC` holds one record per mode (the duel's slot is unused). `commit_rec` re-reads the stored values, then writes it if the current score is higher; it runs on game over, quit and mode switch (and on `onPause` on Android). Storage is 16 bytes (8 on Android; shorter files from older versions still load): `~/.kaskad`, shared by the terminal and Mac versions; the registry value `HKCU\Software\Kaskad\Records`; `records` in the app's files directory on Android. When running the macOS versions for testing, set `HOME` to a temporary folder so the user's records are not touched. Pressing M mid-game only pauses; a second M switches mode and starts a new game.

**Strings** are looked up by 1-based position in a sequential list, so inserting one shifts the `S_*`/`T_*` constants after it. Windows strings are UTF-16 `.short` values with the text in a trailing comment.

**Side panel** on Mac and Windows is table-driven: `O_PANEL` and `O_PANEL2` (duel) list labels and state fields with their positions.

**Window size** (Mac, Windows). The window is freely resizable and the game scales to fit. A mode switch changes the game's width, so the window is resized to it at the current scale, unless it is maximized or full screen.

**Cell shape.** Cells have Apple-style continuous corners, radius 22.5% of the side. Mac and Windows hold the same table `squircle` (15 Bézier points of one corner, unit square centered at 0) and rotate it for the other corners (`add_cell`, `cell_px`). Android has no path renderer: `gen_font.py` computes the curve as an inset table from `RAD`, and `cell_mask` turns it into a cached coverage mask. Changing the radius means changing all three.

**Platform layers:**
- Terminal: raw termios plus ANSI 256-color output built in a frame buffer.
- Mac: Objective-C classes created at runtime, all calls through `objc_msgSend`. Drawing an `NSString` changes the Core Graphics stroke color, so set it again before stroking. `imp_draw` scales and centers the context with the factor from `fit` (multiples of 1/56, so cells stay whole pixels on Retina).
- Windows: Win32 with no C runtime (`-nostdlib`, entry `start`). Shapes are antialiased by GDI+, text is GDI; both draw into one DIB section, which is copied with `BitBlt`. GDI+ must draw through a bitmap over the DIB's pixels (`GdipCreateBitmapFromScan0`): through the DC a frame took about 15 ms instead of 3. `kaskad.manifest` makes the process per-monitor DPI aware. Coordinates in the code are for 100% scaling and `sc` converts them to pixels; `O_SCALE` is the cell size in whole pixels, picked by `fit` from the client size on every paint, and the game is centered in the window: `SetViewportOrgEx` offsets the text, a GDI+ bitmap starting inside the DIB offsets the shapes.
- Android: NativeActivity with no Java. Pixels are written directly into the `ANativeWindow` buffer, `layout` computes geometry from the window size, and a `timerfd` on the main looper drives the game. Text and button icons use a vector stroke font: `font.inc` is generated from `gen_font.py` (glyph polylines, strings and colors) on every build, so edit the Python file; `python3 gen_font.py --svg > font.svg` previews it. `draw_glyph` strokes the polylines with a round pen into the coverage buffer `gbuf`, then blends that into the frame. Glyph widths vary, and the scale is pixels per 1/7 of the capital height.

**ARM64 offset limits.** `ldp`/`stp` reach only 252 bytes for `w` registers and 504 for `x`, so fields further into the data block need separate `ldr`/`str`.
