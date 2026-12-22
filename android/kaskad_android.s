// «Каскад» для Android: NativeActivity без строчки Java.
// Ассемблер ARM64 (AArch64, Linux/Android), сборка — ./build-android.sh.
//
// Рисует сам: пиксели пишутся прямо в буфер окна (ANativeWindow_lock),
// текст — своим пиксельным шрифтом 5×7 с кириллицей (font.inc).
// Управление: кнопки внизу экрана (← ↻ → ↓ ⤓), «‖ ПАУЗА» на панели;
// клавиатура тоже работает: стрелки, WASD, пробел, P, R.
//
// x28 — база блока данных. Всё, что вызывает Android, сохраняет
// регистры x19..x28 на входе (макрос ENTER) и восстанавливает на выходе.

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
        .equ ST_LAST,  48               // мс
        .equ ST_BOARD, 64
        .equ ST_VIEW,  272

        .equ O_SHAPES, 480
        .equ O_POINTS, 536
        .equ O_KICKS,  556
        .equ O_KEYTAB, 564
        // разметка экрана (считается в layout)
        .equ L_SW,     600
        .equ L_SH,     604
        .equ L_STRIDE, 608
        .equ L_C,      612              // размер клетки
        .equ L_BX,     616
        .equ L_BY,     620
        .equ L_PX,     624              // панель справа
        .equ L_PW,     628
        .equ L_S,      632              // масштаб шрифта
        .equ L_LH,     636              // шаг строк панели
        .equ L_BTNY,   640
        .equ L_BTNH,   644
        .equ L_BTNW,   648
        .equ L_M,      652              // поля
        .equ L_PAD,    656
        .equ L_MC,     660              // клетка превью
        .equ L_PAUSEY, 664
        .equ L_PAUSEH, 668
        .equ O_BITS,   672
        .equ O_WINDOW, 680
        .equ O_QUEUE,  688
        .equ O_LOOPER, 696
        .equ O_DIRTY,  704
        .equ O_TFD,    708
        .equ O_BUF,    712              // ANativeWindow_Buffer, 48 байт
        .equ O_ITS,    760              // itimerspec, 32 байта
        .equ O_TS,     792              // timespec
        .equ O_NUMBUF, 808
        .equ O_EVBUF,  824

        .equ K_BG, 0
        .equ K_GHOST, 8
        .equ K_DOT, 9
        .equ K_BORDER, 10
        .equ K_DIM, 11
        .equ K_BRIGHT, 12
        .equ K_RED, 14
        .equ K_YELLOW, 15
        .equ K_BTN, 16
        .equ K_BTNTXT, 17
        .equ K_PLATE, 18

        .equ T_TITLE, 1
        .equ T_SCORE, 2
        .equ T_LEVEL, 3
        .equ T_LINES, 4
        .equ T_NEXT, 5
        .equ T_OVER1, 6
        .equ T_OVER2, 7
        .equ T_OVER3, 8
        .equ T_PAUSED, 9
        .equ T_BTN, 10                  // 10..14
        .equ T_PAUSEBTN, 15

        .macro LA reg, sym
        adrp    \reg, \sym
        add     \reg, \reg, :lo12:\sym
        .endm
        .macro COL reg, n               // цвет RGBX из таблицы
        adrp    x9, colors
        add     x9, x9, :lo12:colors
        ldr     \reg, [x9, #\n * 4]
        .endm
        .macro ENTER
        stp     x29, x30, [sp, #-96]!
        mov     x29, sp
        stp     x19, x20, [sp, #16]
        stp     x21, x22, [sp, #32]
        stp     x23, x24, [sp, #48]
        stp     x25, x26, [sp, #64]
        stp     x27, x28, [sp, #80]
        LA      x28, data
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

// ================= логика игры (как в других версиях) =================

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

now_ms:                                 // -> x0
        stp     x29, x30, [sp, #-16]!
        mov     x29, sp
        mov     w0, #1                  // CLOCK_MONOTONIC
        add     x1, x28, #O_TS
        bl      clock_gettime
        ldr     x9, [x28, #O_TS]
        ldr     x10, [x28, #O_TS+8]
        mov     x11, #1000
        mul     x9, x9, x11
        mov     x11, #16960             // 1 000 000
        movk    x11, #15, lsl #16
        udiv    x10, x10, x11
        add     x0, x9, x10
        ldp     x29, x30, [sp], #16
        ret

set_last:
        stp     x29, x30, [sp, #-16]!
        mov     x29, sp
        bl      now_ms
        str     x0, [x28, #ST_LAST]
        ldp     x29, x30, [sp], #16
        ret

spawn:
        stp     x29, x30, [sp, #-16]!
        mov     x29, sp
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
        ldp     x29, x30, [sp], #16
        ret

try_move:                               // w0 dповорот, w1 dx, w2 dy -> w0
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
        stp     x29, x30, [sp, #-16]!
        mov     x29, sp
        bl      cur
        add     w4, w0, #1
        add     x5, x28, #ST_BOARD
        bl      cells
        bl      clear_lines
        bl      spawn
        bl      set_last
        ldp     x29, x30, [sp], #16
        ret

new_game:
        stp     x29, x30, [sp, #-16]!
        mov     x29, sp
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
        bl      set_last
        ldp     x29, x30, [sp], #16
        ret

build_view:
        stp     x19, x30, [sp, #-16]!
        add     x9, x28, #ST_BOARD
        add     x10, x28, #ST_VIEW
        mov     w11, #W*H/8
1:      ldr     x12, [x9], #8
        str     x12, [x10], #8
        subs    w11, w11, #1
        b.ne    1b
        ldr     w9, [x28, #ST_OVER]
        cbnz    w9, 9f
        ldr     w19, [x28, #ST_Y]
2:      bl      cur
        add     w3, w19, #1
        bl      collide
        cbnz    w0, 3f
        add     w19, w19, #1
        b       2b
3:      bl      cur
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

// do_action(w0 = 'a' 'd' 'w' 's' ' ' 'p' 'r'): действие игрока
do_action:
        stp     x19, x30, [sp, #-32]!
        stp     x20, x21, [sp, #16]
        mov     w19, w0
        mov     w9, #1
        str     w9, [x28, #O_DIRTY]
        ldp     w9, w10, [x28, #ST_OVER]
        cbz     w9, 1f
        cmp     w19, #'r'               // после проигрыша — только заново
        b.ne    9f
        bl      new_game
        b       9f
1:      cmp     w19, #'p'
        b.ne    2f
        eor     w10, w10, #1
        str     w10, [x28, #ST_PAUSE]
        bl      set_last
        b       9f
2:      cbnz    w10, 9f
        mov     w0, #0
        mov     w2, #0
        cmp     w19, #'a'
        mov     w1, #-1
        b.eq    3f
        cmp     w19, #'d'
        mov     w1, #1
        b.eq    3f
        cmp     w19, #'w'
        b.ne    4f
        bl      rotate
        b       9f
3:      bl      try_move
        b       9f
4:      mov     w20, #1                 // ↓: одна клетка, +1
        mov     w21, #0
        cmp     w19, #'s'
        b.eq    5f
        cmp     w19, #' '               // сброс: до дна, +2 за клетку
        b.ne    9f
        mov     w20, #2
        mov     w21, #1
5:      mov     w0, #0
        mov     w1, #0
        mov     w2, #1
        bl      try_move
        cbz     w0, 6f
        ldr     w9, [x28, #ST_SCORE]
        add     w9, w9, w20
        str     w9, [x28, #ST_SCORE]
        cbnz    w21, 5b
        bl      set_last
        b       9f
6:      bl      lock_piece
9:      ldp     x20, x21, [sp, #16]
        ldp     x19, x30, [sp], #32
        ret

// ================= рисование в буфер окна =================

// fill(w0 x, w1 y, w2 ширина, w3 высота, w4 цвет) — с обрезкой по экрану
fill:
        ldr     w9, [x28, #L_SW]
        ldr     w10, [x28, #L_SW+4]
        cmp     w0, #0
        b.ge    1f
        add     w2, w2, w0
        mov     w0, #0
1:      cmp     w1, #0
        b.ge    2f
        add     w3, w3, w1
        mov     w1, #0
2:      add     w11, w0, w2
        cmp     w11, w9
        b.le    3f
        sub     w2, w9, w0
3:      add     w11, w1, w3
        cmp     w11, w10
        b.le    4f
        sub     w3, w10, w1
4:      cmp     w2, #0
        b.le    9f
        cmp     w3, #0
        b.le    9f
        ldr     w12, [x28, #L_STRIDE]
        ldr     x13, [x28, #O_BITS]
        madd    w14, w1, w12, w0
        add     x13, x13, w14, uxtw #2
5:      mov     x15, x13
        mov     w16, w2
6:      str     w4, [x15], #4
        subs    w16, w16, #1
        b.ne    6b
        add     x13, x13, w12, uxtw #2
        subs    w3, w3, #1
        b.ne    5b
9:      ret

// fill_round(w0 x, w1 y, w2 ширина, w3 высота, w4 цвет, w5 радиус)
fill_round:
        stp     x19, x30, [sp, #-64]!
        stp     x20, x21, [sp, #16]
        stp     x22, x23, [sp, #32]
        stp     x24, x25, [sp, #48]
        mov     w19, w0
        mov     w20, w1
        mov     w21, w2
        mov     w22, w3
        mov     w23, w4
        mov     w24, w5
        lsr     w9, w21, #1             // радиус не больше половины стороны
        cmp     w24, w9
        csel    w24, w24, w9, le
        lsr     w9, w22, #1
        cmp     w24, w9
        csel    w24, w24, w9, le
        mov     w25, #0                 // строка
1:      cmp     w25, w22
        b.ge    9f
        mov     w9, #-1                 // расстояние до края по вертикали
        cmp     w25, w24
        b.ge    2f
        mov     w9, w25
        b       3f
2:      sub     w10, w22, w25
        sub     w10, w10, #1
        cmp     w10, w24
        b.ge    3f
        mov     w9, w10
3:      mov     w11, #0                 // отступ строки в углу
        tbnz    w9, #31, 5f
        sub     w12, w24, w9
        lsl     w12, w12, #1
        sub     w12, w12, #1
        mul     w12, w12, w12
        mul     w13, w24, w24
        lsl     w13, w13, #2
4:      cmp     w11, w24
        b.ge    5f
        sub     w14, w24, w11
        lsl     w14, w14, #1
        sub     w14, w14, #1
        madd    w14, w14, w14, w12
        cmp     w14, w13
        b.le    5f
        add     w11, w11, #1
        b       4b
5:      add     w0, w19, w11
        add     w1, w20, w25
        sub     w2, w21, w11, lsl #1
        mov     w3, #1
        mov     w4, w23
        bl      fill
        add     w25, w25, #1
        b       1b
9:      ldp     x24, x25, [sp, #48]
        ldp     x22, x23, [sp, #32]
        ldp     x20, x21, [sp, #16]
        ldp     x19, x30, [sp], #64
        ret

// str_nth(w0) -> x0: N-я строка (с 1); строки кончаются байтом 0xFF
str_nth:
        LA      x9, strs
1:      subs    w0, w0, #1
        b.eq    2f
3:      ldrb    w10, [x9], #1
        cmp     w10, #0xFF
        b.ne    3b
        b       1b
2:      mov     x0, x9
        ret

// draw_str(x0 строка, w1 x, w2 y, w3 масштаб, w4 цвет)
draw_str:
        stp     x19, x30, [sp, #-80]!
        stp     x20, x21, [sp, #16]
        stp     x22, x23, [sp, #32]
        stp     x24, x25, [sp, #48]
        stp     x26, x27, [sp, #64]
        mov     x19, x0
        mov     w20, w1
        mov     w21, w2
        mov     w22, w3
        mov     w23, w4
1:      ldrb    w24, [x19], #1
        cmp     w24, #0xFF
        b.eq    9f
        LA      x9, glyphs
        mov     w10, #7
        umaddl  x25, w24, w10, x9
        mov     w26, #0                 // строка символа
2:      mov     w27, #0                 // столбец
3:      ldrb    w9, [x25, w26, uxtw]
        mov     w10, #4
        sub     w10, w10, w27
        lsr     w9, w9, w10
        tbz     w9, #0, 4f
        madd    w0, w27, w22, w20
        madd    w1, w26, w22, w21
        mov     w2, w22
        mov     w3, w22
        mov     w4, w23
        bl      fill
4:      add     w27, w27, #1
        cmp     w27, #5
        b.lt    3b
        add     w26, w26, #1
        cmp     w26, #7
        b.lt    2b
        add     w9, w22, w22, lsl #1    // шаг 6 × масштаб
        add     w20, w20, w9, lsl #1
        b       1b
9:      ldp     x26, x27, [sp, #64]
        ldp     x24, x25, [sp, #48]
        ldp     x22, x23, [sp, #32]
        ldp     x20, x21, [sp, #16]
        ldp     x19, x30, [sp], #80
        ret

// draw_center(x0 строка, w1 центр x, w2 y, w3 масштаб, w4 цвет)
draw_center:
        mov     x9, x0
        mov     w10, #0
1:      ldrb    w11, [x9], #1
        cmp     w11, #0xFF
        b.eq    2f
        add     w10, w10, #1
        b       1b
2:      mov     w11, #6
        mul     w10, w10, w11
        sub     w10, w10, #1
        mul     w10, w10, w3
        sub     w1, w1, w10, lsr #1
        b       draw_str

// num_str(w0) -> x0: число цифрами шрифта (цифра d — символ d+1)
num_str:
        add     x9, x28, #O_NUMBUF+15
        mov     w10, #0xFF
        strb    w10, [x9]
        mov     w11, #10
1:      udiv    w12, w0, w11
        msub    w13, w12, w11, w0
        add     w13, w13, #1
        strb    w13, [x9, #-1]!
        mov     w0, w12
        cbnz    w0, 1b
        mov     x0, x9
        ret

// label(w0 номер строки, w1 x, w2 y, w3 масштаб, w4 цвет)
label:
        stp     x29, x30, [sp, #-16]!
        mov     x29, sp
        bl      str_nth
        ldp     x29, x30, [sp], #16
        b       draw_str

// layout(): разметка под размер окна
layout:
        ldr     w0, [x28, #O_BUF]   // ширина, высота
        ldr     w1, [x28, #O_BUF+4]
        ldr     w2, [x28, #O_BUF+8]     // шаг строки в пикселях
        str     w0, [x28, #L_SW]
        str     w1, [x28, #L_SW+4]
        str     w2, [x28, #L_STRIDE]
        mov     w9, #40
        udiv    w3, w0, w9              // M — поля
        str     w3, [x28, #L_M]
        mov     w9, #20
        udiv    w4, w1, w9              // отступ сверху (строка состояния)
        mov     w9, #11
        udiv    w5, w1, w9              // высота кнопок
        str     w5, [x28, #L_BTNH]
        mov     w9, #14
        udiv    w6, w1, w9
        sub     w6, w1, w6
        sub     w6, w6, w5              // кнопки — над жестовой панелью
        str     w6, [x28, #L_BTNY]
        sub     w7, w6, w3, lsl #1
        sub     w7, w7, w4              // высота под стакан
        mov     w9, #65
        mul     w8, w0, w9
        mov     w9, #1000
        udiv    w8, w8, w9              // клетка по ширине
        mov     w9, #21
        udiv    w10, w7, w9             // клетка по высоте
        cmp     w8, w10
        csel    w8, w8, w10, le
        str     w8, [x28, #L_C]
        lsr     w11, w8, #2             // отступ рамки
        str     w11, [x28, #L_PAD]
        add     w12, w3, w11
        str     w12, [x28, #L_BX]
        add     w13, w4, w11
        str     w13, [x28, #L_BY]
        mov     w9, #W
        madd    w14, w8, w9, w12
        add     w14, w14, w11
        add     w14, w14, w3            // PX
        str     w14, [x28, #L_PX]
        sub     w15, w0, w14
        sub     w15, w15, w3            // PW
        str     w15, [x28, #L_PW]
        mov     w9, #9
        udiv    w16, w8, w9
        mov     w9, #44
        udiv    w17, w15, w9
        cmp     w16, w17
        csel    w16, w16, w17, le
        mov     w9, #2
        cmp     w16, w9
        csel    w16, w16, w9, ge        // масштаб шрифта ≥ 2
        str     w16, [x28, #L_S]
        mov     w9, #9
        mul     w17, w16, w9
        str     w17, [x28, #L_LH]
        mov     w9, #6
        mul     w9, w3, w9
        sub     w9, w0, w9
        mov     w10, #5
        udiv    w9, w9, w10
        str     w9, [x28, #L_BTNW]
        lsl     w9, w8, #1              // превью: 2/3 клетки, не шире PW/5
        mov     w10, #3
        udiv    w9, w9, w10
        mov     w10, #5
        udiv    w10, w15, w10
        cmp     w9, w10
        csel    w9, w9, w10, le
        str     w9, [x28, #L_MC]
        lsl     w9, w8, #1              // кнопка паузы: высота 2 клетки
        str     w9, [x28, #L_PAUSEH]
        mov     w10, #H
        madd    w10, w8, w10, w13
        sub     w10, w10, w9
        str     w10, [x28, #L_PAUSEY]
        ret

// draw(): нарисовать кадр, если окно есть
draw:
        ENTER
        ldr     x0, [x28, #O_WINDOW]
        cbz     x0, 99f
        add     x1, x28, #O_BUF
        mov     x2, #0
        bl      ANativeWindow_lock
        tbnz    w0, #31, 99f
        ldr     x9, [x28, #O_BUF+16]
        str     x9, [x28, #O_BITS]
        bl      layout

        mov     w0, #0                  // фон
        mov     w1, #0
        ldr     w2, [x28, #L_SW]
        ldr     w3, [x28, #L_SW+4]
        COL     w4, K_BG
        bl      fill
        bl      build_view

        ldr     w19, [x28, #L_BX]  // рамка стакана: два скругления
        ldr     w20, [x28, #L_BX+4]
        ldr     w21, [x28, #L_C]
        ldr     w22, [x28, #L_PAD]
        sub     w0, w19, w22
        sub     w1, w20, w22
        mov     w9, #W
        madd    w2, w21, w9, w22
        add     w2, w2, w22
        mov     w9, #H
        madd    w3, w21, w9, w22
        add     w3, w3, w22
        COL     w4, K_BORDER
        lsl     w5, w22, #1
        bl      fill_round
        lsr     w23, w21, #4
        mov     w9, #2
        cmp     w23, w9
        csel    w23, w23, w9, ge
        sub     w0, w19, w22
        add     w0, w0, w23
        sub     w1, w20, w22
        add     w1, w1, w23
        mov     w9, #W
        madd    w2, w21, w9, w22
        add     w2, w2, w22
        sub     w2, w2, w23, lsl #1
        mov     w9, #H
        madd    w3, w21, w9, w22
        add     w3, w3, w22
        sub     w3, w3, w23, lsl #1
        COL     w4, K_BG
        lsl     w5, w22, #1
        sub     w5, w5, w23
        bl      fill_round

        add     x24, x28, #ST_VIEW      // клетки
        mov     w25, #0
1:      mov     w26, #0
2:      ldrb    w27, [x24], #1
        madd    w0, w26, w21, w19
        madd    w1, w25, w21, w20
        cbnz    w27, 3f
        lsr     w9, w21, #3             // пустая клетка — точка
        mov     w10, #2
        cmp     w9, w10
        csel    w9, w9, w10, ge
        lsr     w10, w21, #1
        sub     w10, w10, w9, lsr #1
        add     w0, w0, w10
        add     w1, w1, w10
        mov     w2, w9
        mov     w3, w9
        COL     w4, K_DOT
        bl      fill
        b       4f
3:      mov     w9, #14                 // блок: зазор и скругление
        udiv    w9, w21, w9
        add     w9, w9, #1
        add     w0, w0, w9
        add     w1, w1, w9
        sub     w2, w21, w9, lsl #1
        mov     w3, w2
        adrp    x10, colors
        add     x10, x10, :lo12:colors
        ldr     w4, [x10, w27, uxtw #2]
        mov     w10, #5
        udiv    w5, w21, w10
        bl      fill_round
4:      add     w26, w26, #1
        cmp     w26, #W
        b.lt    2b
        add     w25, w25, #1
        cmp     w25, #H
        b.lt    1b

        ldr     w22, [x28, #L_PX]  // панель: PX, PW
        ldr     w23, [x28, #L_PX+4]
        ldr     w24, [x28, #L_S]   // масштаб, шаг строк
        ldr     w25, [x28, #L_S+4]
        mov     w0, #T_TITLE
        mov     w1, w22
        mov     w2, w20
        mov     w3, w24
        COL     w4, K_BRIGHT
        bl      label
        mov     w0, #T_SCORE
        mov     w1, w22
        mov     w9, #5
        mul     w2, w25, w9
        add     w2, w20, w2, lsr #1
        mov     w3, w24
        COL     w4, K_DIM
        bl      label
        ldr     w0, [x28, #ST_SCORE]
        bl      num_str
        mov     w1, w22
        mov     w9, #7
        mul     w2, w25, w9
        add     w2, w20, w2, lsr #1
        mov     w3, w24
        COL     w4, K_BRIGHT
        bl      draw_str
        mov     w0, #T_LEVEL
        mov     w1, w22
        mov     w9, #11
        mul     w2, w25, w9
        add     w2, w20, w2, lsr #1
        mov     w3, w24
        COL     w4, K_DIM
        bl      label
        ldr     w0, [x28, #ST_LEVEL]
        bl      num_str
        mov     w1, w22
        mov     w9, #13
        mul     w2, w25, w9
        add     w2, w20, w2, lsr #1
        mov     w3, w24
        COL     w4, K_BRIGHT
        bl      draw_str
        mov     w0, #T_LINES
        mov     w1, w22
        add     w2, w20, w25, lsl #3
        mov     w3, w24
        COL     w4, K_DIM
        bl      label
        ldr     w0, [x28, #ST_LINES]
        bl      num_str
        mov     w1, w22
        mov     w9, #9
        madd    w2, w25, w9, w20
        mov     w3, w24
        COL     w4, K_BRIGHT
        bl      draw_str
        mov     w0, #T_NEXT
        mov     w1, w22
        mov     w9, #11
        madd    w2, w25, w9, w20
        mov     w3, w24
        COL     w4, K_DIM
        bl      label

        add     x9, x28, #O_SHAPES      // превью следующей фигуры
        ldr     w26, [x28, #ST_NEXT]
        add     x9, x9, w26, uxtw #3
        ldrh    w27, [x9]
        lsr     w12, w27, #4
        tst     w27, #0xF
        csel    w27, w27, w12, ne
        add     w26, w26, #1
        mov     w21, #0
5:      lsr     w9, w27, w21
        tbz     w9, #0, 6f
        ldr     w10, [x28, #L_MC]
        and     w9, w21, #3
        madd    w0, w9, w10, w22
        lsr     w9, w21, #2
        mov     w11, #12
        madd    w1, w25, w11, w20
        madd    w1, w9, w10, w1
        sub     w2, w10, #2
        mov     w3, w2
        adrp    x11, colors
        add     x11, x11, :lo12:colors
        ldr     w4, [x11, w26, uxtw #2]
        mov     w11, #5
        udiv    w5, w10, w11
        bl      fill_round
6:      add     w21, w21, #1
        cmp     w21, #8
        b.lt    5b

        mov     w0, w22                 // кнопка паузы
        ldr     w1, [x28, #L_PAUSEY]
        ldr     w3, [x28, #L_PAUSEY+4]
        mov     w2, w23
        COL     w4, K_BTN
        ldr     w5, [x28, #L_C]
        lsr     w5, w5, #1
        bl      fill_round
        mov     w0, #T_PAUSEBTN
        bl      str_nth
        add     w1, w22, w23, lsr #1
        ldr     w2, [x28, #L_PAUSEY]
        ldr     w3, [x28, #L_PAUSEY+4]
        mov     w9, #7
        msub    w3, w24, w9, w3
        add     w2, w2, w3, lsr #1
        mov     w3, w24
        COL     w4, K_BTNTXT
        bl      draw_center

        mov     w21, #0                 // кнопки внизу
7:      ldr     w9, [x28, #L_M]
        ldr     w10, [x28, #L_BTNW]
        add     w11, w9, w10
        madd    w0, w21, w11, w9
        mov     w22, w0
        ldr     w1, [x28, #L_BTNY]
        mov     w2, w10
        ldr     w3, [x28, #L_BTNH]
        COL     w4, K_BTN
        lsr     w5, w3, #2
        bl      fill_round
        add     w0, w21, #T_BTN
        bl      str_nth
        ldr     w10, [x28, #L_BTNW]
        add     w1, w22, w10, lsr #1
        ldr     w9, [x28, #L_BTNH]
        mov     w10, #14
        udiv    w3, w9, w10             // масштаб значка
        mov     w10, #7
        msub    w2, w3, w10, w9
        ldr     w10, [x28, #L_BTNY]
        add     w2, w10, w2, lsr #1
        COL     w4, K_BTNTXT
        bl      draw_center
        add     w21, w21, #1
        cmp     w21, #5
        b.lt    7b

        ldp     w9, w10, [x28, #ST_OVER] // плашка поверх стакана
        orr     w9, w9, w10
        cbz     w9, 8f
        ldr     w19, [x28, #L_BX]
        ldr     w20, [x28, #L_BX+4]
        ldr     w21, [x28, #L_C]
        add     w0, w19, w21, lsr #1
        mov     w9, #7
        madd    w1, w21, w9, w20
        mov     w9, #9
        mul     w2, w21, w9
        mov     w9, #6
        mul     w3, w21, w9
        COL     w4, K_PLATE
        lsr     w5, w21, #1
        bl      fill_round
        mov     w9, #5                  // центр стакана по x
        madd    w22, w21, w9, w19
        ldr     w9, [x28, #ST_OVER]
        cbz     w9, 71f
        mov     w0, #T_OVER1
        bl      str_nth
        mov     w1, w22
        mov     w9, #8
        madd    w2, w21, w9, w20
        mov     w3, w24
        COL     w4, K_RED
        bl      draw_center
        mov     w0, #T_OVER2
        bl      str_nth
        mov     w1, w22
        mov     w9, #10
        madd    w2, w21, w9, w20
        mov     w3, w24
        COL     w4, K_DIM
        bl      draw_center
        mov     w0, #T_OVER3
        bl      str_nth
        mov     w1, w22
        mov     w9, #11
        madd    w2, w21, w9, w20
        add     w2, w2, w21, lsr #1
        mov     w3, w24
        COL     w4, K_DIM
        bl      draw_center
        b       8f
71:     mov     w0, #T_PAUSED
        bl      str_nth
        mov     w1, w22
        mov     w9, #9
        madd    w2, w21, w9, w20
        add     w2, w2, w21, lsr #1
        add     w3, w24, w24, lsr #1
        COL     w4, K_YELLOW
        bl      draw_center

8:      ldr     x0, [x28, #O_WINDOW]
        bl      ANativeWindow_unlockAndPost
99:     LEAVE

// ================= ввод =================

// touch_action(w0 x, w1 y) -> w0 действие или 0
touch_action:
        ldp     w9, w10, [x28, #ST_OVER]
        cbz     w9, 1f
        mov     w0, #'r'                // проигрыш: касание — новая игра
        ret
1:      cbz     w10, 2f
        mov     w0, #'p'                // пауза: касание — продолжить
        ret
2:      ldr     w9, [x28, #L_PX]        // кнопка паузы
        cmp     w0, w9
        b.lt    3f
        ldr     w9, [x28, #L_PAUSEY]
        ldr     w10, [x28, #L_PAUSEY+4]
        cmp     w1, w9
        b.lt    3f
        add     w9, w9, w10
        cmp     w1, w9
        b.ge    3f
        mov     w0, #'p'
        ret
3:      ldr     w9, [x28, #L_BTNY]      // ряд кнопок
        cmp     w1, w9
        b.lt    8f
        ldr     w10, [x28, #L_BTNH]
        add     w9, w9, w10
        cmp     w1, w9
        b.ge    8f
        ldr     w9, [x28, #L_M]
        ldr     w10, [x28, #L_BTNW]
        sub     w0, w0, w9
        add     w10, w10, w9
        sdiv    w0, w0, w10
        cmp     w0, #0
        csel    w0, w0, wzr, ge
        cmp     w0, #4
        mov     w9, #4
        csel    w0, w0, w9, le
        LA      x9, btnact
        ldrb    w0, [x9, w0, uxtw]
        ret
8:      mov     w0, #0
        ret

// handle_event(x0 событие) -> w0 = 1, если обработано
handle_event:
        stp     x19, x30, [sp, #-32]!
        stp     x20, x21, [sp, #16]
        mov     x19, x0
        bl      AInputEvent_getType
        cmp     w0, #1                  // клавиша
        b.eq    1f
        cmp     w0, #2                  // касание
        b.eq    4f
        mov     w0, #0
        b       9f
1:      mov     x0, x19
        bl      AKeyEvent_getKeyCode
        add     x9, x28, #O_KEYTAB
2:      ldrb    w10, [x9], #2
        cmp     w10, #0xFF
        b.eq    3f
        cmp     w10, w0
        b.ne    2b
        ldurb   w20, [x9, #-1]
        mov     x0, x19
        bl      AKeyEvent_getAction
        cbnz    w0, 8f                  // отпускание — просто поглотить
        mov     w0, w20
        bl      do_action
        b       8f
3:      mov     w0, #0                  // «Назад» и прочее — системе
        b       9f
4:      mov     x0, x19
        bl      AMotionEvent_getAction
        and     w0, w0, #0xFF
        cmp     w0, #0                  // ACTION_DOWN
        b.ne    8f
        mov     x0, x19
        mov     x1, #0
        bl      AMotionEvent_getX
        fcvtzs  w20, s0
        mov     x0, x19
        mov     x1, #0
        bl      AMotionEvent_getY
        fcvtzs  w1, s0
        mov     w0, w20
        bl      touch_action
        cbz     w0, 8f
        bl      do_action
8:      mov     w0, #1
9:      ldp     x20, x21, [sp, #16]
        ldp     x19, x30, [sp], #32
        ret

// on_input(fd, events, data): очередь ввода готова
on_input:
        ENTER
1:      ldr     x0, [x28, #O_QUEUE]
        cbz     x0, 8f
        add     x1, x28, #O_EVBUF
        bl      AInputQueue_getEvent
        tbnz    w0, #31, 8f
        ldr     x0, [x28, #O_QUEUE]
        ldr     x1, [x28, #O_EVBUF]
        bl      AInputQueue_preDispatchEvent
        cbnz    w0, 1b
        ldr     x0, [x28, #O_EVBUF]
        bl      handle_event
        mov     w2, w0
        ldr     x0, [x28, #O_QUEUE]
        ldr     x1, [x28, #O_EVBUF]
        bl      AInputQueue_finishEvent
        b       1b
8:      ldr     w9, [x28, #O_DIRTY]
        cbz     w9, 9f
        str     wzr, [x28, #O_DIRTY]
        bl      draw
9:      mov     w0, #1
        LEAVE

// on_timer(fd, events, data): 60 раз в секунду
on_timer:
        ENTER
        ldr     w0, [x28, #O_TFD]
        add     x1, x28, #O_EVBUF
        mov     x2, #8
        bl      read
        ldp     w9, w10, [x28, #ST_OVER]
        orr     w9, w9, w10
        cbnz    w9, 8f
        ldr     w9, [x28, #ST_LEVEL]    // 800 − 70·(уровень−1) мс, ≥ 100
        mov     w10, #870
        mov     w11, #70
        msub    w19, w9, w11, w10
        mov     w10, #100
        cmp     w19, w10
        csel    w19, w19, w10, gt
        bl      now_ms
        ldr     x9, [x28, #ST_LAST]
        sub     x9, x0, x9
        cmp     x9, w19, sxtw
        b.lt    8f
        mov     w0, #0
        mov     w1, #0
        mov     w2, #1
        bl      try_move
        cbnz    w0, 1f
        bl      lock_piece
        b       2f
1:      bl      set_last
2:      mov     w9, #1
        str     w9, [x28, #O_DIRTY]
8:      ldr     w9, [x28, #O_DIRTY]
        cbz     w9, 9f
        str     wzr, [x28, #O_DIRTY]
        bl      draw
9:      mov     w0, #1
        LEAVE

// ================= жизненный цикл NativeActivity =================

cb_window_created:                      // (activity, window)
        ENTER
        str     x1, [x28, #O_WINDOW]
        mov     x0, x1
        mov     w1, #0
        mov     w2, #0
        mov     w3, #2                  // WINDOW_FORMAT_RGBX_8888
        bl      ANativeWindow_setBuffersGeometry
        bl      draw
        LEAVE

cb_window_redraw:                       // перерисовать (изменился размер и т. п.)
        ENTER
        bl      draw
        LEAVE

cb_window_destroyed:
        ENTER
        str     xzr, [x28, #O_WINDOW]
        LEAVE

cb_queue_created:                       // (activity, queue)
        ENTER
        str     x1, [x28, #O_QUEUE]
        mov     x0, x1
        ldr     x1, [x28, #O_LOOPER]
        mov     w2, #1
        adr     x3, on_input
        mov     x4, #0
        bl      AInputQueue_attachLooper
        LEAVE

cb_queue_destroyed:
        ENTER
        mov     x0, x1
        bl      AInputQueue_detachLooper
        str     xzr, [x28, #O_QUEUE]
        LEAVE

cb_pause:                               // свернули — игра на паузу
        ENTER
        ldp     w9, w10, [x28, #ST_OVER]
        orr     w9, w9, w10
        cbnz    w9, 1f
        mov     w9, #1
        str     w9, [x28, #ST_PAUSE]
1:      LEAVE

cb_destroy:                             // убрать таймер
        ENTER
        ldr     x0, [x28, #O_LOOPER]
        ldr     w1, [x28, #O_TFD]
        bl      ALooper_removeFd
        ldr     w0, [x28, #O_TFD]
        bl      close
        LEAVE

        .globl  ANativeActivity_onCreate
        .type   ANativeActivity_onCreate, %function
ANativeActivity_onCreate:               // (activity, savedState, savedStateSize)
        ENTER
        ldr     x9, [x0]                // activity->callbacks
        adr     x10, cb_pause
        str     x10, [x9, #24]
        adr     x10, cb_destroy
        str     x10, [x9, #40]
        adr     x10, cb_window_created
        str     x10, [x9, #56]
        adr     x10, cb_window_redraw
        str     x10, [x9, #64]          // onNativeWindowResized
        str     x10, [x9, #72]          // onNativeWindowRedrawNeeded
        adr     x10, cb_window_destroyed
        str     x10, [x9, #80]
        adr     x10, cb_queue_created
        str     x10, [x9, #88]
        adr     x10, cb_queue_destroyed
        str     x10, [x9, #96]

        ldr     w9, [x28, #ST_RNG]      // первая игра (процесс может жить дольше окна)
        cbnz    w9, 1f
        bl      now_ms
        eor     x0, x0, x0, lsr #32
        orr     w0, w0, #1
        str     w0, [x28, #ST_RNG]
        bl      new_game

1:      bl      ALooper_forThread       // таймер 60 Гц через timerfd в цикле событий
        str     x0, [x28, #O_LOOPER]
        mov     w0, #1                  // CLOCK_MONOTONIC
        mov     w1, #0x800              // TFD_NONBLOCK
        bl      timerfd_create
        str     w0, [x28, #O_TFD]
        mov     x9, #0x502A             // 16 666 666 нс
        movk    x9, #0xFE, lsl #16
        str     xzr, [x28, #O_ITS]
        str     x9, [x28, #O_ITS+8]
        str     xzr, [x28, #O_ITS+16]
        str     x9, [x28, #O_ITS+16+8]
        mov     w1, #0
        add     x2, x28, #O_ITS
        mov     x3, #0
        bl      timerfd_settime
        ldr     x0, [x28, #O_LOOPER]
        ldr     w1, [x28, #O_TFD]
        mov     w2, #2
        mov     w3, #1                  // ALOOPER_EVENT_INPUT
        adr     x4, on_timer
        mov     x5, #0
        bl      ALooper_addFd
        LEAVE

// ================= данные =================
        .data
        .p2align 4
data:   .space  480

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
        .org    O_KEYTAB                // код клавиши Android → действие
        .byte   21, 'a', 22, 'd', 20, 's', 19, 'w', 62, ' '
        .byte   29, 'a', 32, 'd', 47, 's', 51, 'w', 44, 'p', 46, 'r'
        .byte   0xFF
        .org    L_SW
        .space  O_EVBUF + 8 - L_SW

        .section .rodata
btnact: .ascii  "awds "                 // кнопки: ← ↻ → ↓ ⤓

        .include "font.inc"
