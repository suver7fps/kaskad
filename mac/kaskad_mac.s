// «Каскад» для Mac: приложение с собственным окном.
// Ассемблер ARM64, окно и рисование — Cocoa и Core Graphics,
// вызовы Objective-C идут напрямую через objc_msgSend.
//
// Сборка: ./build-mac.sh  (получится Kaskad.app)
//
// Управление: ← → двигать, ↑ вращать, ↓ вниз, пробел — сбросить,
//             P — пауза, Q — выход, R — новая игра после проигрыша.
//
// Логика игры та же, что в терминальной версии (kaskad.s).
// x28 — база блока данных (состояние, таблицы, строки).
// В обработчиках, которые вызывает AppKit, x28 и другие сохраняемые
// регистры запоминаются на входе и восстанавливаются на выходе.

        .equ W, 10
        .equ H, 20

        .equ ST_P,     0
        .equ ST_R,     4
        .equ ST_X,     8
        .equ ST_Y,     12
        .equ ST_NEXT,  16
        .equ ST_SCORE, 20
        .equ ST_LINES, 24
        .equ ST_LEVEL, 28
        .equ ST_RNG,   32
        .equ ST_OVER,  36
        .equ ST_PAUSE, 40
        .equ ST_LAST,  48
        .equ ST_BOARD, 64
        .equ ST_VIEW,  272

        // блок данных (проверяется директивами .org)
        .equ O_SHAPES,   480
        .equ O_POINTS,   536
        .equ O_KICKS,    556
        .equ O_KEYTAB,   564
        .equ O_RGB,      600
        .equ O_STYLES,   648
        .equ O_K,        680            // double 1/255, double 1/60
        .equ O_WEIGHTS,  696            // 3 double
        .equ O_SELS,     720            // 32 селектора
        .equ O_CLS,      976            // 10 классов
        .equ O_ATTRS,    1056           // 7 словарей атрибутов текста
        .equ O_APP,      1112
        .equ O_NUMBUF,   1120
        .equ O_SELNAMES, 1136
        .equ O_CLSNAMES, 2000
        .equ O_TEXTS,    2160

        .equ NSEL, 32
        .equ NCLS, 9                    // + KView, создаётся сами

        // селекторы
        .equ S_SHARED, 0
        .equ S_POLICY, 1
        .equ S_ALLOC, 2
        .equ S_INITWIN, 3
        .equ S_TITLE, 4
        .equ S_INITFRAME, 5
        .equ S_SETVIEW, 6
        .equ S_CENTER, 7
        .equ S_SHOW, 8
        .equ S_DELEGATE, 9
        .equ S_TIMER, 10
        .equ S_ACTIVATE, 11
        .equ S_RUN, 12
        .equ S_UTF8, 13
        .equ S_DRAWAT, 14
        .equ S_CURCTX, 15
        .equ S_CGCTX, 16
        .equ S_KEYCODE, 17
        .equ S_NEEDDRAW, 18
        .equ S_TERMINATE, 19
        .equ S_MONOFONT, 20
        .equ S_COLOR, 21
        .equ S_DICT, 22
        .equ S_RETAIN, 23
        .equ S_DRAWRECT, 24
        .equ S_KEYDOWN, 25
        .equ S_FIRSTRESP, 26
        .equ S_FLIPPED, 27
        .equ S_TICK, 28
        .equ S_LASTWIN, 29
        .equ S_MAKEFIRST, 30
        .equ S_SYSFONT, 31

        // классы
        .equ C_APP, 0
        .equ C_WINDOW, 1
        .equ C_STRING, 2
        .equ C_GCTX, 3
        .equ C_TIMER, 4
        .equ C_FONT, 5
        .equ C_COLOR, 6
        .equ C_DICT, 7
        .equ C_VIEW, 8
        .equ C_KVIEW, 9

        // цвета (номер в таблице RGB)
        .equ K_BG, 0
        .equ K_GHOST, 8
        .equ K_DOT, 9
        .equ K_BORDER, 10

        // строки в блоке texts
        .equ T_TITLE, 1
        .equ T_SCORE, 2
        .equ T_LEVEL, 3
        .equ T_LINES, 4
        .equ T_NEXT, 5
        .equ T_OVER, 6
        .equ T_RESTART, 7
        .equ T_PAUSE, 8
        .equ T_HELP, 9                  // 9..14
        .equ T_TDRAW, 15
        .equ T_TV, 16
        .equ T_TC, 17
        .equ T_TC1, 18
        .equ T_KVIEW, 19
        .equ T_HELPD, 20                // 20..25

        // геометрия окна
        .equ CELL, 28
        .equ OX, 32
        .equ OY, 32
        .equ SX, 352
        .equ WIN_W, 530
        .equ WIN_H, 624

        .macro SEL reg, n
        ldr     \reg, [x28, #O_SELS + \n * 8]
        .endm
        .macro CLS reg, n
        ldr     \reg, [x28, #O_CLS + \n * 8]
        .endm

        // вход и выход обработчиков, которые вызывает AppKit
        .macro ENTER
        stp     x29, x30, [sp, #-96]!
        mov     x29, sp
        stp     x19, x20, [sp, #16]
        stp     x21, x22, [sp, #32]
        stp     x23, x24, [sp, #48]
        stp     x25, x26, [sp, #64]
        stp     x27, x28, [sp, #80]
        adrp    x28, data@PAGE
        add     x28, x28, data@PAGEOFF
        .endm
        .macro LEAVE
        ldp     x27, x28, [sp, #80]
        ldp     x25, x26, [sp, #64]
        ldp     x23, x24, [sp, #48]
        ldp     x21, x22, [sp, #32]
        ldp     x19, x20, [sp, #16]
        ldp     x29, x30, [sp], #96
        ret
        .endm

        .text
        .p2align 2

// ================= логика игры (как в kaskad.s) =================

collide:
        mov     x5, #0
cells:
        add     x9, x28, #O_SHAPES
        add     w10, w1, w0, lsl #2
        ldrh    w10, [x9, w10, uxtw #1]
        add     x6, x28, #ST_BOARD
        mov     w11, #0
1:      lsr     w12, w10, w11
        tbz     w12, #0, 8f
        and     w13, w11, #3
        add     w13, w13, w2
        lsr     w14, w11, #2
        add     w14, w14, w3
        cmp     w13, #W
        b.hs    7f
        cmp     w14, #H
        b.ge    7f
        tbnz    w14, #31, 8f
        mov     w15, #W
        madd    w15, w14, w15, w13
        cbz     x5, 6f
        strb    w4, [x5, w15, uxtw]
        b       8f
6:      ldrb    w15, [x6, w15, uxtw]
        cbnz    w15, 9f
8:      add     w11, w11, #1
        cmp     w11, #16
        b.lt    1b
        mov     w0, #0
        ret
7:      cbnz    x5, 8b
9:      mov     w0, #1
        ret

cur:
        ldp     w0, w1, [x28, #ST_P]
        ldp     w2, w3, [x28, #ST_X]
        ret

rand7:
        ldr     w9, [x28, #ST_RNG]
        eor     w9, w9, w9, lsl #13
        eor     w9, w9, w9, lsr #17
        eor     w9, w9, w9, lsl #5
        str     w9, [x28, #ST_RNG]
        mov     w10, #7
        udiv    w11, w9, w10
        msub    w0, w11, w10, w9
        ret

now_ns:
        mov     w0, #6                  // CLOCK_MONOTONIC
        b       _clock_gettime_nsec_np

set_last:
        str     x30, [sp, #-16]!
        bl      now_ns
        str     x0, [x28, #ST_LAST]
        ldr     x30, [sp], #16
        ret

copy8:
        ldr     x9, [x1], #8
        str     x9, [x0], #8
        subs    w2, w2, #1
        b.ne    copy8
        ret

spawn:
        str     x30, [sp, #-16]!
        ldr     w0, [x28, #ST_NEXT]
        mov     w1, #0
        mov     w2, #3
        mov     w3, #0
        stp     w0, w1, [x28, #ST_P]
        stp     w2, w3, [x28, #ST_X]
        bl      collide
        str     w0, [x28, #ST_OVER]
        bl      rand7
        str     w0, [x28, #ST_NEXT]
        ldr     x30, [sp], #16
        ret

try_move:
        stp     x19, x30, [sp, #-32]!
        stp     x20, x21, [sp, #16]
        ldp     w9, w10, [x28, #ST_R]
        ldr     w11, [x28, #ST_Y]
        add     w9, w9, w0
        and     w19, w9, #3
        add     w20, w10, w1
        add     w21, w11, w2
        ldr     w0, [x28, #ST_P]
        mov     w1, w19
        mov     w2, w20
        mov     w3, w21
        bl      collide
        cbnz    w0, 1f
        stp     w19, w20, [x28, #ST_R]
        str     w21, [x28, #ST_Y]
1:      eor     w0, w0, #1
        ldp     x20, x21, [sp, #16]
        ldp     x19, x30, [sp], #32
        ret

rotate:
        stp     x19, x30, [sp, #-32]!
        str     x20, [sp, #16]
        add     x19, x28, #O_KICKS
        mov     w20, #5
1:      ldrsb   w1, [x19], #1
        mov     w0, #1
        mov     w2, #0
        bl      try_move
        cbnz    w0, 2f
        subs    w20, w20, #1
        b.ne    1b
2:      ldr     x20, [sp, #16]
        ldp     x19, x30, [sp], #32
        ret

clear_lines:
        mov     w9, #H-1
        mov     w10, #0
        add     x15, x28, #ST_BOARD
        add     x13, x15, #W
1:      tbnz    w9, #31, 5f
        mov     w11, #W
        umaddl  x14, w9, w11, x15
2:      ldrb    w16, [x14], #1
        cbz     w16, 4f
        subs    w11, w11, #1
        b.ne    2b
        add     w10, w10, #1
3:      ldurb   w16, [x14, #-11]
        strb    w16, [x14, #-1]!
        cmp     x14, x13
        b.hi    3b
        str     xzr, [x15]
        strh    wzr, [x15, #8]
        b       1b
4:      sub     w9, w9, #1
        b       1b
5:      cbz     w10, 9f
        ldp     w11, w14, [x28, #ST_LINES]
        add     w11, w11, w10
        add     x12, x28, #O_POINTS
        ldr     w13, [x12, w10, uxtw #2]
        mul     w13, w13, w14
        ldr     w12, [x28, #ST_SCORE]
        add     w12, w12, w13
        str     w12, [x28, #ST_SCORE]
        mov     w12, #10
        udiv    w13, w11, w12
        add     w13, w13, #1
        stp     w11, w13, [x28, #ST_LINES]
9:      ret

lock_piece:
        str     x30, [sp, #-16]!
        bl      cur
        add     w4, w0, #1
        add     x5, x28, #ST_BOARD
        bl      cells
        bl      clear_lines
        bl      spawn
        ldr     x30, [sp], #16
        b       set_last

new_game:
        str     x30, [sp, #-16]!
        add     x9, x28, #ST_BOARD
        mov     w10, #W*H/8
1:      str     xzr, [x9], #8
        subs    w10, w10, #1
        b.ne    1b
        stp     wzr, wzr, [x28, #ST_SCORE]
        mov     w9, #1
        str     w9, [x28, #ST_LEVEL]
        str     wzr, [x28, #ST_PAUSE]
        bl      rand7
        str     w0, [x28, #ST_NEXT]
        bl      spawn
        ldr     x30, [sp], #16
        b       set_last

// build_view(): VIEW = поле + тень (8) + текущая фигура
build_view:
        stp     x19, x30, [sp, #-16]!
        add     x0, x28, #ST_VIEW
        add     x1, x28, #ST_BOARD
        mov     w2, #W*H/8
        bl      copy8
        ldr     w9, [x28, #ST_OVER]
        cbnz    w9, 9f
        ldr     w19, [x28, #ST_Y]
1:      bl      cur
        add     w3, w19, #1
        bl      collide
        cbnz    w0, 2f
        add     w19, w19, #1
        b       1b
2:      bl      cur
        mov     w3, w19
        mov     w4, #K_GHOST
        add     x5, x28, #ST_VIEW
        bl      cells
        bl      cur
        add     w4, w0, #1
        add     x5, x28, #ST_VIEW
        bl      cells
9:      ldp     x19, x30, [sp], #16
        ret

// ================= вспомогательное =================

// str_nth(w0) -> x0: N-я строка блока texts (с 1)
str_nth:
        add     x9, x28, #O_TEXTS
1:      subs    w0, w0, #1
        b.eq    2f
3:      ldrb    w10, [x9], #1
        cbnz    w10, 3b
        b       1b
2:      mov     x0, x9
        ret

// emit_num(w0): десятичное число в [x20]; w1..w3 не трогает
emit_num:
        sub     sp, sp, #16
        mov     x9, sp
        mov     w10, #0
        mov     w11, #10
1:      udiv    w12, w0, w11
        msub    w13, w12, w11, w0
        add     w13, w13, #'0'
        strb    w13, [x9, w10, uxtw]
        add     w10, w10, #1
        mov     w0, w12
        cbnz    w0, 1b
2:      sub     w10, w10, #1
        ldrb    w13, [x9, w10, uxtw]
        strb    w13, [x20], #1
        cbnz    w10, 2b
        add     sp, sp, #16
        ret

// rgb(w0 = номер цвета) -> d0..d3 = r, g, b, 1.0
rgb:
        add     x9, x28, #O_RGB
        add     x9, x9, w0, uxtw
        add     x9, x9, w0, uxtw #1
        ldr     d7, [x28, #O_K]
        ldrb    w10, [x9]
        ucvtf   d0, w10
        fmul    d0, d0, d7
        ldrb    w10, [x9, #1]
        ucvtf   d1, w10
        fmul    d1, d1, d7
        ldrb    w10, [x9, #2]
        ucvtf   d2, w10
        fmul    d2, d2, d7
        fmov    d3, #1.0
        ret

// irect(w0 x, w1 y, w2 ширина, w3 высота) -> d0..d3
irect:
        scvtf   d0, w0
        scvtf   d1, w1
        scvtf   d2, w2
        scvtf   d3, w3
        ret

// Рисование: x21 — текущий CGContext (задаёт imp_draw)
set_fill:
        str     x30, [sp, #-16]!
        bl      rgb
        mov     x0, x21
        ldr     x30, [sp], #16
        b       _CGContextSetRGBFillColor

fill_rect:
        mov     x0, x21
        b       _CGContextFillRect

// add_round(d0..d3 = прямоугольник, d4 = радиус): добавить контур
add_round:
        stp     x19, x30, [sp, #-16]!
        fmov    d5, d4
        mov     x0, #0
        bl      _CGPathCreateWithRoundedRect
        mov     x19, x0
        mov     x0, x21
        mov     x1, x19
        bl      _CGContextAddPath
        mov     x0, x19
        ldp     x19, x30, [sp], #16
        b       _CGPathRelease

// text(x0 = UTF-8 строка, w1 x, w2 y, w3 стиль)
text:
        stp     x19, x30, [sp, #-32]!
        stp     x20, x22, [sp, #16]
        mov     w19, w1
        mov     w20, w2
        mov     w22, w3
        mov     x2, x0
        CLS     x0, C_STRING
        SEL     x1, S_UTF8
        bl      _objc_msgSend
        SEL     x1, S_DRAWAT
        scvtf   d0, w19
        scvtf   d1, w20
        add     x9, x28, #O_ATTRS
        ldr     x2, [x9, w22, uxtw #3]
        bl      _objc_msgSend
        ldp     x20, x22, [sp, #16]
        ldp     x19, x30, [sp], #32
        ret

// label(w0 = номер строки texts, w1 x, w2 y, w3 стиль)
label:
        str     x30, [sp, #-16]!
        bl      str_nth
        ldr     x30, [sp], #16
        b       text

// numtext(w0 = число, w1 x, w2 y, w3 стиль)
numtext:
        stp     x20, x30, [sp, #-16]!
        add     x20, x28, #O_NUMBUF
        bl      emit_num
        strb    wzr, [x20]
        add     x0, x28, #O_NUMBUF
        ldp     x20, x30, [sp], #16
        b       text

// redraw(x19 = вид): [self setNeedsDisplay:YES]
redraw:
        mov     x0, x19
        SEL     x1, S_NEEDDRAW
        mov     w2, #1
        b       _objc_msgSend

// ================= обработчики AppKit =================

imp_yes:                                // acceptsFirstResponder, isFlipped, …
        mov     w0, #1
        ret

// drawRect: — нарисовать весь кадр
imp_draw:
        ENTER
        CLS     x0, C_GCTX
        SEL     x1, S_CURCTX
        bl      _objc_msgSend
        SEL     x1, S_CGCTX
        bl      _objc_msgSend
        mov     x21, x0

        mov     w0, #K_BG               // фон
        bl      set_fill
        mov     w0, #0
        mov     w1, #0
        mov     w2, #2000
        mov     w3, #2000
        bl      irect
        bl      fill_rect

        bl      build_view

        mov     w0, #K_BORDER           // рамка стакана
        bl      rgb
        mov     x0, x21
        bl      _CGContextSetRGBStrokeColor
        mov     x0, x21
        fmov    d0, #1.5
        bl      _CGContextSetLineWidth
        mov     w0, #OX-10
        mov     w1, #OY-10
        mov     w2, #W*CELL+20
        mov     w3, #H*CELL+20
        bl      irect
        fmov    d4, #10.0
        bl      add_round
        mov     x0, x21
        bl      _CGContextStrokePath

        add     x22, x28, #ST_VIEW      // клетки
        mov     w23, #0
1:      mov     w24, #0
2:      ldrb    w25, [x22], #1
        mov     w9, #CELL
        mov     w10, #OX
        madd    w26, w24, w9, w10
        mov     w10, #OY
        madd    w27, w23, w9, w10
        cbnz    w25, 3f
        mov     w0, #K_DOT              // пустая клетка — точка
        bl      set_fill
        add     w0, w26, #CELL/2-1
        add     w1, w27, #CELL/2-1
        mov     w2, #2
        mov     w3, #2
        bl      irect
        bl      fill_rect
        b       4f
3:      mov     w0, w25                 // блок или тень
        bl      set_fill
        add     w0, w26, #2
        add     w1, w27, #2
        mov     w2, #CELL-4
        mov     w3, #CELL-4
        bl      irect
        fmov    d4, #5.0
        bl      add_round
        mov     x0, x21
        bl      _CGContextFillPath
4:      add     w24, w24, #1
        cmp     w24, #W
        b.lt    2b
        add     w23, w23, #1
        cmp     w23, #H
        b.lt    1b

        mov     w0, #T_TITLE            // правая панель
        mov     w1, #SX
        mov     w2, #24
        mov     w3, #4
        bl      label
        mov     w0, #T_SCORE
        mov     w1, #SX
        mov     w2, #76
        mov     w3, #0
        bl      label
        ldr     w0, [x28, #ST_SCORE]
        mov     w1, #SX
        mov     w2, #94
        mov     w3, #1
        bl      numtext
        mov     w0, #T_LEVEL
        mov     w1, #SX
        mov     w2, #150
        mov     w3, #0
        bl      label
        ldr     w0, [x28, #ST_LEVEL]
        mov     w1, #SX
        mov     w2, #168
        mov     w3, #2
        bl      numtext
        mov     w0, #T_LINES
        mov     w1, #SX+84
        mov     w2, #150
        mov     w3, #0
        bl      label
        ldr     w0, [x28, #ST_LINES]
        mov     w1, #SX+84
        mov     w2, #168
        mov     w3, #2
        bl      numtext

        mov     w0, #K_BORDER           // рамка «далее» (цвет линии заново:
        bl      rgb                     //  рисование текста его меняет)
        mov     x0, x21
        bl      _CGContextSetRGBStrokeColor
        mov     w0, #SX
        mov     w1, #220
        mov     w2, #144
        mov     w3, #104
        bl      irect
        fmov    d4, #10.0
        bl      add_round
        mov     x0, x21
        bl      _CGContextStrokePath
        mov     w0, #T_NEXT
        mov     w1, #SX+14
        mov     w2, #228
        mov     w3, #0
        bl      label

        add     x9, x28, #O_SHAPES      // превью следующей фигуры
        ldr     w25, [x28, #ST_NEXT]
        add     x9, x9, w25, uxtw #3
        ldrh    w24, [x9]
        lsr     w12, w24, #4
        tst     w24, #0xF
        csel    w24, w24, w12, ne
        add     w25, w25, #1
        mov     w23, #0
5:      lsr     w9, w24, w23
        tbz     w9, #0, 6f
        mov     w0, w25
        bl      set_fill
        and     w9, w23, #3
        mov     w10, #22
        mov     w11, #SX+28
        madd    w0, w9, w10, w11
        lsr     w9, w23, #2
        mov     w11, #258
        madd    w1, w9, w10, w11
        mov     w2, #20
        mov     w3, #20
        bl      irect
        fmov    d4, #4.0
        bl      add_round
        mov     x0, x21
        bl      _CGContextFillPath
6:      add     w23, w23, #1
        cmp     w23, #8
        b.lt    5b

        ldp     w9, w10, [x28, #ST_OVER]  // состояние
        cbz     w9, 7f
        mov     w0, #T_OVER
        mov     w1, #SX
        mov     w2, #350
        mov     w3, #5
        bl      label
        mov     w0, #T_RESTART
        mov     w1, #SX
        mov     w2, #376
        mov     w3, #0
        bl      label
        b       8f
7:      cbz     w10, 8f
        mov     w0, #T_PAUSE
        mov     w1, #SX
        mov     w2, #350
        mov     w3, #6
        bl      label

8:      mov     w23, #0                 // подсказки
9:      mov     w9, #22
        mov     w10, #470
        madd    w24, w23, w9, w10
        add     w0, w23, #T_HELP
        mov     w1, #SX
        mov     w2, w24
        mov     w3, #3
        bl      label
        add     w0, w23, #T_HELPD
        mov     w1, #SX+72
        mov     w2, w24
        mov     w3, #3
        bl      label
        add     w23, w23, #1
        cmp     w23, #6
        b.lt    9b
        LEAVE

// keyDown: — клавиши
imp_key:
        ENTER
        mov     x19, x0
        mov     x0, x2
        SEL     x1, S_KEYCODE
        bl      _objc_msgSend
        and     w24, w0, #0xFFFF
        add     x9, x28, #O_KEYTAB      // код клавиши → действие
1:      ldrb    w10, [x9], #2
        cmp     w10, #0xFF
        b.eq    99f
        cmp     w10, w24
        b.ne    1b
        ldurb   w24, [x9, #-1]
        cmp     w24, #'q'
        b.ne    2f
        ldr     x0, [x28, #O_APP]
        SEL     x1, S_TERMINATE
        mov     x2, #0
        bl      _objc_msgSend
        b       99f
2:      ldp     w9, w10, [x28, #ST_OVER]
        cbz     w9, 3f
        cmp     w24, #'r'
        b.ne    99f
        bl      new_game
        b       98f
3:      cmp     w24, #'p'
        b.ne    4f
        eor     w10, w10, #1
        str     w10, [x28, #ST_PAUSE]
        bl      set_last
        b       98f
4:      cbnz    w10, 99f
        mov     w0, #0
        mov     w2, #0
        cmp     w24, #'a'
        mov     w1, #-1
        b.eq    5f
        cmp     w24, #'d'
        mov     w1, #1
        b.eq    5f
        cmp     w24, #'w'
        b.ne    6f
        bl      rotate
        b       98f
5:      bl      try_move
        b       98f
6:      mov     w25, #1                 // ↓: одна клетка, +1
        mov     w26, #0
        cmp     w24, #'s'
        b.eq    7f
        cmp     w24, #' '               // пробел: до дна, +2 за клетку
        b.ne    99f
        mov     w25, #2
        mov     w26, #1
7:      mov     w0, #0
        mov     w1, #0
        mov     w2, #1
        bl      try_move
        cbz     w0, 8f
        ldr     w9, [x28, #ST_SCORE]
        add     w9, w9, w25
        str     w9, [x28, #ST_SCORE]
        cbnz    w26, 7b
        bl      set_last
        b       98f
8:      bl      lock_piece
98:     bl      redraw
99:     LEAVE

// tick: — таймер 60 раз в секунду: шаг вниз, когда пора
imp_tick:
        ENTER
        mov     x19, x0
        ldp     w9, w10, [x28, #ST_OVER]
        orr     w9, w9, w10
        cbnz    w9, 99f
        ldr     w9, [x28, #ST_LEVEL]    // 800 − 70·(уровень−1) мс, ≥ 100
        mov     w10, #870
        mov     w11, #70
        msub    w25, w9, w11, w10
        mov     w10, #100
        cmp     w25, w10
        csel    w25, w25, w10, gt
        bl      now_ns
        ldr     x9, [x28, #ST_LAST]
        sub     x9, x0, x9
        mov     x10, #16960
        movk    x10, #15, lsl #16
        udiv    x9, x9, x10
        cmp     w9, w25
        b.lt    99f
        mov     w0, #0
        mov     w1, #0
        mov     w2, #1
        bl      try_move
        cbnz    w0, 1f
        bl      lock_piece
        b       2f
1:      bl      set_last
2:      bl      redraw
99:     LEAVE

// ================= запуск =================

        .macro ADDM selidx, imp, typeidx
        mov     w0, #\typeidx
        bl      str_nth
        mov     x3, x0
        mov     x0, x19
        SEL     x1, \selidx
        adr     x2, \imp
        bl      _class_addMethod
        .endm

        .globl  _main
_main:
        adrp    x28, data@PAGE
        add     x28, x28, data@PAGEOFF
        bl      _objc_autoreleasePoolPush

        add     x19, x28, #O_SELNAMES   // селекторы
        add     x20, x28, #O_SELS
        mov     w21, #NSEL
1:      mov     x0, x19
        bl      _sel_registerName
        str     x0, [x20], #8
2:      ldrb    w9, [x19], #1
        cbnz    w9, 2b
        subs    w21, w21, #1
        b.ne    1b

        add     x19, x28, #O_CLSNAMES   // классы
        add     x20, x28, #O_CLS
        mov     w21, #NCLS
3:      mov     x0, x19
        bl      _objc_getClass
        str     x0, [x20], #8
4:      ldrb    w9, [x19], #1
        cbnz    w9, 4b
        subs    w21, w21, #1
        b.ne    3b

        CLS     x0, C_VIEW              // свой класс вида: KView : NSView
        mov     w0, #T_KVIEW
        bl      str_nth
        mov     x1, x0
        CLS     x0, C_VIEW
        mov     x2, #0
        bl      _objc_allocateClassPair
        mov     x19, x0
        ADDM    S_DRAWRECT, imp_draw, T_TDRAW
        ADDM    S_KEYDOWN, imp_key, T_TV
        ADDM    S_TICK, imp_tick, T_TV
        ADDM    S_FIRSTRESP, imp_yes, T_TC
        ADDM    S_FLIPPED, imp_yes, T_TC
        ADDM    S_LASTWIN, imp_yes, T_TC1
        mov     x0, x19
        bl      _objc_registerClassPair
        str     x19, [x28, #O_CLS + C_KVIEW * 8]

        mov     w23, #0                 // словари атрибутов для 7 стилей текста
5:      add     x24, x28, #O_STYLES
        add     x24, x24, w23, uxtw #2
        ldrb    w9, [x24]
        scvtf   d0, w9                  // размер
        ldrb    w10, [x24, #1]
        add     x11, x28, #O_WEIGHTS
        ldr     d1, [x11, w10, uxtw #3] // насыщенность
        ldrb    w10, [x24, #2]
        mov     w12, #S_SYSFONT
        mov     w13, #S_MONOFONT
        cmp     w10, #0
        csel    w12, w12, w13, eq
        add     x11, x28, #O_SELS
        ldr     x1, [x11, w12, uxtw #3]
        CLS     x0, C_FONT
        bl      _objc_msgSend
        mov     x25, x0
        ldrb    w0, [x24, #3]
        bl      rgb
        CLS     x0, C_COLOR
        SEL     x1, S_COLOR
        bl      _objc_msgSend
        mov     x26, x0
        sub     sp, sp, #32
        stp     x25, x26, [sp]          // значения
        adrp    x9, _NSFontAttributeName@GOTPAGE
        ldr     x9, [x9, _NSFontAttributeName@GOTPAGEOFF]
        ldr     x9, [x9]
        adrp    x10, _NSForegroundColorAttributeName@GOTPAGE
        ldr     x10, [x10, _NSForegroundColorAttributeName@GOTPAGEOFF]
        ldr     x10, [x10]
        stp     x9, x10, [sp, #16]      // ключи
        CLS     x0, C_DICT
        SEL     x1, S_DICT
        mov     x2, sp
        add     x3, sp, #16
        mov     x4, #2
        bl      _objc_msgSend
        add     sp, sp, #32
        SEL     x1, S_RETAIN
        bl      _objc_msgSend
        add     x9, x28, #O_ATTRS
        str     x0, [x9, w23, uxtw #3]
        add     w23, w23, #1
        cmp     w23, #7
        b.lt    5b

        bl      now_ns                  // игра
        eor     x0, x0, x0, lsr #32
        orr     w0, w0, #1
        str     w0, [x28, #ST_RNG]
        bl      new_game

        CLS     x0, C_APP               // приложение
        SEL     x1, S_SHARED
        bl      _objc_msgSend
        str     x0, [x28, #O_APP]
        mov     x20, x0
        SEL     x1, S_POLICY            // обычное приложение с иконкой в Dock
        mov     x2, #0
        bl      _objc_msgSend

        CLS     x0, C_WINDOW            // окно
        SEL     x1, S_ALLOC
        bl      _objc_msgSend
        mov     x19, x0
        mov     w0, #0
        mov     w1, #0
        mov     w2, #WIN_W
        mov     w3, #WIN_H
        bl      irect
        mov     x0, x19
        SEL     x1, S_INITWIN
        mov     x2, #7                  // заголовок, закрыть, свернуть
        mov     x3, #2                  // буферизованное
        mov     x4, #0
        bl      _objc_msgSend
        mov     x21, x0
        mov     w0, #T_TITLE
        bl      str_nth
        mov     x2, x0
        CLS     x0, C_STRING
        SEL     x1, S_UTF8
        bl      _objc_msgSend
        mov     x2, x0
        mov     x0, x21
        SEL     x1, S_TITLE
        bl      _objc_msgSend

        CLS     x0, C_KVIEW             // вид
        SEL     x1, S_ALLOC
        bl      _objc_msgSend
        mov     x19, x0
        mov     w0, #0
        mov     w1, #0
        mov     w2, #WIN_W
        mov     w3, #WIN_H
        bl      irect
        mov     x0, x19
        SEL     x1, S_INITFRAME
        bl      _objc_msgSend
        mov     x22, x0

        mov     x0, x21
        SEL     x1, S_SETVIEW
        mov     x2, x22
        bl      _objc_msgSend
        mov     x0, x21
        SEL     x1, S_MAKEFIRST
        mov     x2, x22
        bl      _objc_msgSend
        mov     x0, x21
        SEL     x1, S_CENTER
        bl      _objc_msgSend
        mov     x0, x21
        SEL     x1, S_SHOW
        mov     x2, #0
        bl      _objc_msgSend
        mov     x0, x20
        SEL     x1, S_DELEGATE          // закрыли окно — выход
        mov     x2, x22
        bl      _objc_msgSend

        CLS     x0, C_TIMER             // таймер 60 Гц
        SEL     x1, S_TIMER
        ldr     d0, [x28, #O_K + 8]
        mov     x2, x22
        SEL     x3, S_TICK
        mov     x4, #0
        mov     x5, #1
        bl      _objc_msgSend

        mov     x0, x20
        SEL     x1, S_ACTIVATE
        mov     x2, #1
        bl      _objc_msgSend
        mov     x0, x20
        SEL     x1, S_RUN
        bl      _objc_msgSend
        mov     w0, #0
        bl      _exit

// ================= данные =================
        .section __DATA,__data
        .p2align 4
data:   .space  480                     // состояние

        .org    O_SHAPES
        .hword 0x00f0, 0x4444, 0x0f00, 0x2222
        .hword 0x0066, 0x0066, 0x0066, 0x0066
        .hword 0x0072, 0x0262, 0x0270, 0x0232
        .hword 0x0036, 0x0462, 0x0360, 0x0231
        .hword 0x0063, 0x0264, 0x0630, 0x0132
        .hword 0x0071, 0x0226, 0x0470, 0x0322
        .hword 0x0074, 0x0622, 0x0170, 0x0223
        .org    O_POINTS
        .long   0, 100, 300, 500, 800
        .org    O_KICKS
        .byte   0, -1, 1, -2, 2
        .org    O_KEYTAB                // код клавиши macOS → действие
        .byte   123, 'a', 124, 'd', 125, 's', 126, 'w', 49, ' '
        .byte   35, 'p', 12, 'q', 15, 'r', 0, 'a', 2, 'd', 1, 's', 13, 'w'
        .byte   0xFF
        .org    O_RGB
        .byte   27, 29, 35              // 0 фон
        .byte   124, 196, 216           // 1..7 фигуры
        .byte   230, 200, 122
        .byte   196, 154, 224
        .byte   156, 207, 138
        .byte   232, 138, 138
        .byte   138, 164, 232
        .byte   232, 168, 122
        .byte   44, 48, 58              // 8 тень
        .byte   52, 57, 68              // 9 точка в пустой клетке
        .byte   58, 63, 75              // 10 рамки
        .byte   107, 114, 128           // 11 подписи
        .byte   229, 231, 235           // 12 яркий текст
        .byte   88, 94, 110             // 13 подсказки
        .byte   232, 138, 138           // 14 красный
        .byte   230, 200, 122           // 15 жёлтый
        .org    O_STYLES                // размер, насыщенность, моно?, цвет
        .byte   13, 0, 0, 11            // 0 подпись
        .byte   28, 1, 1, 12            // 1 счёт
        .byte   18, 1, 1, 12            // 2 уровень и линии
        .byte   12, 0, 0, 13            // 3 подсказки
        .byte   20, 2, 0, 12            // 4 заголовок
        .byte   15, 2, 0, 14            // 5 «игра окончена»
        .byte   15, 2, 0, 15            // 6 «пауза»
        .org    O_K
        .double 0.00392156862745098     // 1/255
        .double 0.016666666666666666    // 1/60
        .org    O_WEIGHTS
        .double 0.0, 0.23, 0.3
        .org    O_SELNAMES
        .asciz  "sharedApplication"
        .asciz  "setActivationPolicy:"
        .asciz  "alloc"
        .asciz  "initWithContentRect:styleMask:backing:defer:"
        .asciz  "setTitle:"
        .asciz  "initWithFrame:"
        .asciz  "setContentView:"
        .asciz  "center"
        .asciz  "makeKeyAndOrderFront:"
        .asciz  "setDelegate:"
        .asciz  "scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:"
        .asciz  "activateIgnoringOtherApps:"
        .asciz  "run"
        .asciz  "stringWithUTF8String:"
        .asciz  "drawAtPoint:withAttributes:"
        .asciz  "currentContext"
        .asciz  "CGContext"
        .asciz  "keyCode"
        .asciz  "setNeedsDisplay:"
        .asciz  "terminate:"
        .asciz  "monospacedSystemFontOfSize:weight:"
        .asciz  "colorWithSRGBRed:green:blue:alpha:"
        .asciz  "dictionaryWithObjects:forKeys:count:"
        .asciz  "retain"
        .asciz  "drawRect:"
        .asciz  "keyDown:"
        .asciz  "acceptsFirstResponder"
        .asciz  "isFlipped"
        .asciz  "tick:"
        .asciz  "applicationShouldTerminateAfterLastWindowClosed:"
        .asciz  "makeFirstResponder:"
        .asciz  "systemFontOfSize:weight:"
        .org    O_CLSNAMES
        .asciz  "NSApplication"
        .asciz  "NSWindow"
        .asciz  "NSString"
        .asciz  "NSGraphicsContext"
        .asciz  "NSTimer"
        .asciz  "NSFont"
        .asciz  "NSColor"
        .asciz  "NSDictionary"
        .asciz  "NSView"
        .org    O_TEXTS
        .asciz  "Каскад"                        // 1
        .asciz  "счёт"                          // 2
        .asciz  "уровень"                       // 3
        .asciz  "линии"                         // 4
        .asciz  "далее"                         // 5
        .asciz  "игра окончена"                 // 6
        .asciz  "R — начать заново"             // 7
        .asciz  "пауза"                         // 8
        .asciz  "← →  A D"                       // 9..14 клавиши
        .asciz  "↑  W"
        .asciz  "↓  S"
        .asciz  "пробел"
        .asciz  "P"
        .asciz  "Q"
        .asciz  "v@:{CGRect={CGPoint=dd}{CGSize=dd}}"  // 15
        .asciz  "v@:@"                          // 16
        .asciz  "c@:"                           // 17
        .asciz  "c@:@"                          // 18
        .asciz  "KView"                         // 19
        .asciz  "двигать"                       // 20..25 что делают
        .asciz  "вращать"
        .asciz  "вниз"
        .asciz  "сбросить"
        .asciz  "пауза"
        .asciz  "выход"
