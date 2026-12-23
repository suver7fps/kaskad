// «Каскад» для Android: NativeActivity без строчки Java.
// Ассемблер ARM64 (AArch64, Linux/Android), сборка — ./build-android.sh.
//
// Рисует сам: пиксели пишутся прямо в буфер окна (ANativeWindow_lock),
// текст и значки — своим векторным шрифтом (font.inc): линии обводятся
// круглым пером со сглаживанием, поэтому чёткие при любом размере экрана.
// Управление: кнопки внизу экрана (← ↻ → ↓ ⤓), «‖ ПАУЗА» на панели;
// клавиатура тоже работает: стрелки, WASD, пробел, P, R, M (режим).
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
        .equ ST_MODE,  44               // 0 — скорость растёт, 1 — постоянная
        .equ ST_REC,   56               // рекорд для каждого режима
        .equ ST_FD,    264              // файл с рекордами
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
        .equ L_MODEY,  832              // кнопка режима, высота как у паузы

        .equ GBUF, 512                  // сторона буфера покрытия для символа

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
        .equ T_REC, 16
        .equ T_MODE, 17                 // 17 разгон, 18 ровно
        .equ T_MODEBTN, 19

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
        ldr     w12, [x28, #ST_MODE]    // без ускорения уровень всегда 1
        cmp     w12, #0
        csinc   w13, w13, wzr, eq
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
        ldr     w9, [x28, #ST_OVER]
        cbz     w9, 1f
        bl      commit_rec              // проигрыш: запомнить результат
1:      bl      set_last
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

// Рекорды: два числа (по режимам) в файле, который открыт всю игру.
load_rec:
        ldr     w0, [x28, #ST_FD]
        add     x1, x28, #ST_REC
        mov     x2, #8
        mov     x3, #0
        b       pread

// commit_rec(): если счёт больше рекорда этого режима — записать
commit_rec:
        stp     x19, x30, [sp, #-16]!
        bl      load_rec                // мог обновиться в другой копии игры
        add     x19, x28, #ST_REC
        ldr     w9, [x28, #ST_MODE]
        ldr     w10, [x19, w9, uxtw #2]
        ldr     w11, [x28, #ST_SCORE]
        cmp     w11, w10
        b.ls    1f
        str     w11, [x19, w9, uxtw #2]
        ldr     w0, [x28, #ST_FD]
        mov     x1, x19
        mov     x2, #8
        mov     x3, #0
        bl      pwrite
1:      ldp     x19, x30, [sp], #16
        ret

// switch_mode(): другой режим и новая игра
switch_mode:
        str     x30, [sp, #-16]!
        bl      commit_rec
        ldr     w9, [x28, #ST_MODE]
        eor     w9, w9, #1
        str     w9, [x28, #ST_MODE]
        ldr     x30, [sp], #16
        b       new_game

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
        cmp     w19, #'m'               // смена режима; в разгар игры — сначала пауза
        b.ne    22f
        ldr     w9, [x28, #ST_SCORE]
        cbz     w9, 21f
        ldp     w9, w10, [x28, #ST_OVER]
        orr     w9, w9, w10
        cbnz    w9, 21f
        mov     w19, #'p'
        b       22f
21:     bl      switch_mode
        b       9f
22:     ldp     w9, w10, [x28, #ST_OVER]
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

// blend(w0 x, w1 y, w2 покрытие 0..255, w4 цвет): смешать пиксель с тем, что под ним.
// Меняет только x9..x12 и v16..v19.
blend:
        ldr     w9, [x28, #L_SW]
        ldr     w10, [x28, #L_SH]
        cmp     w0, w9                  // беззнаково: ловит и отрицательные
        b.hs    1f
        cmp     w1, w10
        b.hs    1f
        ldr     w9, [x28, #L_STRIDE]
        ldr     x10, [x28, #O_BITS]
        madd    w9, w1, w9, w0
        add     x10, x10, w9, uxtw #2
        add     w11, w2, w2, lsr #7     // 0..256
        mov     w12, #256
        sub     w12, w12, w11
        ldr     s16, [x10]
        fmov    s17, w4
        ushll   v16.8h, v16.8b, #0
        ushll   v17.8h, v17.8b, #0
        dup     v18.8h, w11
        dup     v19.8h, w12
        mul     v16.8h, v16.8h, v19.8h
        mla     v16.8h, v17.8h, v18.8h
        shrn    v16.8b, v16.8h, #8
        str     s16, [x10]
1:      ret

// fill_round(w0 x, w1 y, w2 ширина, w3 высота, w4 цвет, w5 радиус)
fill_round:
        stp     x19, x30, [sp, #-80]!
        stp     x20, x21, [sp, #16]
        stp     x22, x23, [sp, #32]
        stp     x24, x25, [sp, #48]
        stp     x26, x27, [sp, #64]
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
        sub     w9, w22, w25            // расстояние до ближнего края, строк
        sub     w9, w9, #1
        cmp     w25, w9
        csel    w27, w25, w9, lt
        mov     w26, #0                 // отступ сплошной части в углу
2:      cmp     w27, w24
        b.ge    5f
        cmp     w26, w24
        b.ge    5f
        fmov    s0, #0.5                // покрытие = r + 0,5 − расстояние до центра дуги
        sub     w9, w24, w26
        sub     w10, w24, w27
        scvtf   s1, w9
        scvtf   s2, w10
        fsub    s1, s1, s0
        fsub    s2, s2, s0
        fmul    s1, s1, s1
        fmadd   s1, s2, s2, s1
        fsqrt   s1, s1
        scvtf   s3, w24
        fadd    s3, s3, s0
        fsub    s3, s3, s1
        mov     w9, #255
        scvtf   s0, w9
        fmul    s3, s3, s0
        fcvtns  w2, s3
        cmp     w2, #255
        b.ge    5f
        cmp     w2, #0
        b.le    4f
        mov     w4, w23                 // левый и правый край строки
        add     w0, w19, w26
        add     w1, w20, w25
        bl      blend
        add     w0, w19, w21
        sub     w0, w0, w26
        sub     w0, w0, #1
        bl      blend
4:      add     w26, w26, #1
        b       2b
5:      add     w0, w19, w26
        add     w1, w20, w25
        sub     w2, w21, w26, lsl #1
        mov     w3, #1
        mov     w4, w23
        bl      fill
        add     w25, w25, #1
        b       1b
9:      ldp     x26, x27, [sp, #64]
        ldp     x24, x25, [sp, #48]
        ldp     x22, x23, [sp, #32]
        ldp     x20, x21, [sp, #16]
        ldp     x19, x30, [sp], #80
        ret

// cell_mask(w0 сторона) -> w0: сторона угла n; в cbuf — покрытие пикселей левого
// верхнего угла n×n (шаг строки 128). Край берётся из таблицы squircle в 16 точках
// по высоте каждого пикселя. Угол для той же стороны второй раз не считается.
cell_mask:
        LA      x9, cbuf
        ldr     w10, [x9, #-16]
        cmp     w10, w0
        b.ne    1f
        ldr     w0, [x9, #-12]
        ret
1:      str     w0, [x9, #-16]
        scvtf   s0, w0                  // s0 — сторона, s1 — шаг по таблице на пиксель
        LA      x10, edge
        ldr     s1, [x10], #4           // x10 — таблица
        fdiv    s1, s1, s0
        mov     w11, #64
        scvtf   s2, w11
        fdiv    s3, s2, s1
        fcvtps  w12, s3                 // n
        cmp     w12, #128
        mov     w11, #128
        csel    w12, w12, w11, le
        str     w12, [x9, #-12]
        fmov    s4, #1.0
        movi    d5, #0
        fmov    s6, #0.25
        fmul    s6, s6, s6              // 1/16 — шаг по высоте
        fmov    s7, #0.5
        fmul    s7, s7, s6
        mov     w11, #255
        scvtf   s23, w11
        fmul    s23, s23, s6
        mov     w13, #0                 // строка
2:      mov     w14, #0                 // столбец
        add     x11, x9, x13, lsl #7
3:      scvtf   s16, w13
        fadd    s16, s16, s7            // глубина
        add     w15, w14, #1
        scvtf   s17, w15                // правый край пикселя
        movi    d18, #0
        mov     w15, #16
4:      fmul    s19, s16, s1
        fcvtzs  w16, s19
        cmp     w16, #63
        b.gt    5f                      // ниже угла край прямой
        scvtf   s20, w16
        fsub    s19, s19, s20
        add     x17, x10, x16, lsl #2
        ldp     s20, s21, [x17]
        fsub    s21, s21, s20
        fmadd   s20, s21, s19, s20
        fmsub   s20, s20, s0, s17       // сколько пикселя правее края
        fmax    s20, s20, s5
        fmin    s20, s20, s4
        fadd    s18, s18, s20
        b       6f
5:      fadd    s18, s18, s4
6:      fadd    s16, s16, s6
        subs    w15, w15, #1
        b.ne    4b
        fmul    s18, s18, s23
        fcvtns  w16, s18
        strb    w16, [x11, x14]
        add     w14, w14, #1
        cmp     w14, w12
        b.lt    3b
        add     w13, w13, #1
        cmp     w13, w12
        b.lt    2b
        mov     w0, w12
        ret

// cell(w0 x, w1 y, w2 сторона, w4 цвет): ячейка с плавными углами, как у Apple
cell:
        stp     x19, x30, [sp, #-80]!
        stp     x20, x21, [sp, #16]
        stp     x22, x23, [sp, #32]
        stp     x24, x25, [sp, #48]
        stp     x26, x27, [sp, #64]
        mov     w19, w0
        mov     w20, w1
        mov     w21, w2
        mov     w23, w4
        mov     w0, w2
        bl      cell_mask
        mov     w24, w0
        LA      x22, cbuf
        mov     w25, #0                 // строка
1:      sub     w9, w21, w25            // расстояние до ближнего края
        sub     w9, w9, #1
        cmp     w25, w9
        csel    w9, w25, w9, lt
        mov     w26, #0                 // отступ сплошной части
        cmp     w9, w24
        b.ge    4f
        add     x27, x22, x9, lsl #7
2:      ldrb    w2, [x27, x26]
        cmp     w2, #255
        b.eq    4f
        cbz     w2, 3f
        mov     w4, w23                 // левый и правый край строки
        add     w0, w19, w26
        add     w1, w20, w25
        bl      blend
        add     w0, w19, w21
        sub     w0, w0, w26
        sub     w0, w0, #1
        bl      blend
3:      add     w26, w26, #1
        cmp     w26, w24
        b.lt    2b
4:      add     w0, w19, w26
        add     w1, w20, w25
        sub     w2, w21, w26, lsl #1
        mov     w3, #1
        mov     w4, w23
        bl      fill
        add     w25, w25, #1
        cmp     w25, w21
        b.lt    1b
        ldp     x26, x27, [sp, #64]
        ldp     x24, x25, [sp, #48]
        ldp     x22, x23, [sp, #32]
        ldp     x20, x21, [sp, #16]
        ldp     x19, x30, [sp], #80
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

// glyph(w0 номер символа) -> x0: описание символа (см. gen_font.py)
glyph:
        LA      x9, glyphs
        ldrh    w10, [x9, w0, uxtw #1]
        add     x0, x9, x10
        ret

// draw_glyph(x0 описание, w1 x, w2 y, w3 масштаб, w4 цвет)
// Сначала в буфер покрытия обводятся все отрезки (из перекрывающихся берётся
// больший), потом буфер смешивается с кадром: стыки линий не видны.
draw_glyph:
        stp     x19, x30, [sp, #-64]!
        stp     x20, x21, [sp, #16]
        stp     x22, x23, [sp, #32]
        stp     x24, x25, [sp, #48]
        mov     w9, #45                 // больше не поместится в буфер
        cmp     w3, w9
        csel    w3, w3, w9, le
        mov     w19, w4
        add     w9, w3, w3, lsl #1      // поле вокруг: 1,5 единицы и 2 пикселя
        lsr     w9, w9, #1
        add     w9, w9, #2
        sub     w20, w1, w9             // угол буфера на экране
        sub     w21, w2, w9
        ldrsh   w10, [x0], #2           // ширина с просветом
        mul     w10, w10, w3
        lsr     w10, w10, #8
        add     w22, w10, w9, lsl #1    // размер буфера
        lsl     w10, w3, #3
        sub     w10, w10, w3
        add     w23, w10, w9, lsl #1
        LA      x24, gbuf

        mov     w10, #0                 // очистить нужную часть
        movi    v0.16b, #0
1:      add     x11, x24, x10, lsl #9
        mov     w12, w22
2:      str     q0, [x11], #16
        subs    w12, w12, #16
        b.gt    2b
        add     w10, w10, #1
        cmp     w10, w23
        b.lt    1b

        scvtf   s20, w9                 // s20 — поле, s21 — масштаб точек
        scvtf   s21, w3
        mov     w10, #256
        scvtf   s0, w10
        fdiv    s21, s21, s0
        ldrsh   w10, [x0], #2           // s22 — радиус пера + 0,5
        scvtf   s22, w10
        fmul    s22, s22, s21
        fmov    s23, #0.5
        fadd    s22, s22, s23
        mov     w10, #255
        scvtf   s24, w10
        movi    d25, #0

3:      ldrsh   w25, [x0], #2           // ломаная: число точек
        cbz     w25, 8f
        ldrsh   w9, [x0], #2
        ldrsh   w10, [x0], #2
        scvtf   s0, w9
        scvtf   s1, w10
        fmadd   s0, s0, s21, s20
        fmadd   s1, s1, s21, s20
4:      subs    w25, w25, #1
        b.eq    3b
        ldrsh   w9, [x0], #2            // отрезок s0, s1 → s2, s3
        ldrsh   w10, [x0], #2
        scvtf   s2, w9
        scvtf   s3, w10
        fmadd   s2, s2, s21, s20
        fmadd   s3, s3, s21, s20
        fmin    s4, s0, s2              // прямоугольник вокруг него, в границах буфера
        fsub    s4, s4, s22
        fcvtms  w9, s4
        fmax    s4, s0, s2
        fadd    s4, s4, s22
        fcvtps  w10, s4
        fmin    s4, s1, s3
        fsub    s4, s4, s22
        fcvtms  w11, s4
        fmax    s4, s1, s3
        fadd    s4, s4, s22
        fcvtps  w12, s4
        cmp     w9, #0
        csel    w9, w9, wzr, ge
        cmp     w11, #0
        csel    w11, w11, wzr, ge
        cmp     w10, w22
        csel    w10, w10, w22, le
        cmp     w12, w23
        csel    w12, w12, w23, le
        fsub    s5, s2, s0              // направление и 1 / длина²
        fsub    s6, s3, s1
        fmul    s7, s5, s5
        fmadd   s7, s6, s6, s7
        fcmp    s7, #0.0
        fmov    s16, #1.0
        fcsel   s7, s16, s7, eq         // точка: отрезок нулевой длины
        fdiv    s7, s16, s7
5:      cmp     w11, w12
        b.ge    7f
        add     x13, x24, x11, lsl #9
        add     x13, x13, w9, uxtw
        scvtf   s17, w11
        fadd    s17, s17, s23
        fsub    s17, s17, s1
        mov     w14, w9
6:      cmp     w14, w10
        b.ge    61f
        scvtf   s18, w14
        fadd    s18, s18, s23
        fsub    s18, s18, s0
        fmul    s19, s18, s5            // ближайшая точка отрезка, 0..1
        fmadd   s19, s17, s6, s19
        fmul    s19, s19, s7
        fmax    s19, s19, s25
        fmin    s19, s19, s16
        fmsub   s26, s19, s5, s18
        fmsub   s27, s19, s6, s17
        fmul    s26, s26, s26
        fmadd   s26, s27, s27, s26
        fsqrt   s26, s26
        fsub    s26, s22, s26           // покрытие 0..1
        fmax    s26, s26, s25
        fmin    s26, s26, s16
        fmul    s26, s26, s24
        fcvtns  w15, s26
        ldrb    w16, [x13]
        cmp     w15, w16
        csel    w15, w15, w16, hi
        strb    w15, [x13], #1
        add     w14, w14, #1
        b       6b
61:     add     w11, w11, #1
        b       5b
7:      fmov    s0, s2
        fmov    s1, s3
        b       4b

8:      mov     w25, #0                 // буфер — на экран
        mov     w4, w19
81:     add     x13, x24, x25, lsl #9
        mov     w14, #0
82:     ldrb    w2, [x13], #1
        cbz     w2, 83f
        add     w0, w20, w14
        add     w1, w21, w25
        bl      blend
83:     add     w14, w14, #1
        cmp     w14, w22
        b.lt    82b
        add     w25, w25, #1
        cmp     w25, w23
        b.lt    81b
        ldp     x24, x25, [sp, #48]
        ldp     x22, x23, [sp, #32]
        ldp     x20, x21, [sp, #16]
        ldp     x19, x30, [sp], #64
        ret

// draw_str(x0 строка, w1 x, w2 y, w3 масштаб, w4 цвет)
draw_str:
        stp     x19, x30, [sp, #-64]!
        stp     x20, x21, [sp, #16]
        stp     x22, x23, [sp, #32]
        str     x24, [sp, #48]
        mov     x19, x0
        lsl     w20, w1, #8             // x в 1/256 пикселя
        mov     w21, w2
        mov     w22, w3
        mov     w23, w4
1:      ldrb    w0, [x19], #1
        cmp     w0, #0xFF
        b.eq    9f
        bl      glyph
        ldrsh   w24, [x0]               // ширина с просветом
        asr     w1, w20, #8
        mov     w2, w21
        mov     w3, w22
        mov     w4, w23
        bl      draw_glyph
        madd    w20, w24, w22, w20
        b       1b
9:      ldr     x24, [sp, #48]
        ldp     x22, x23, [sp, #32]
        ldp     x20, x21, [sp, #16]
        ldp     x19, x30, [sp], #64
        ret

// draw_center(x0 строка, w1 центр x, w2 y, w3 масштаб, w4 цвет)
draw_center:
        mov     x13, x0
        mov     x14, x0
        mov     x15, x30
        mov     w12, #-256              // просвет после последней буквы не считается
1:      ldrb    w0, [x14], #1
        cmp     w0, #0xFF
        b.eq    2f
        bl      glyph
        ldrsh   w11, [x0]
        add     w12, w12, w11
        b       1b
2:      mul     w12, w12, w3
        sub     w1, w1, w12, asr #9
        mov     x0, x13
        mov     x30, x15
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
        add     w9, w8, w8, lsr #1      // кнопка паузы: высота 1,5 клетки
        str     w9, [x28, #L_PAUSEH]
        mov     w10, #H
        madd    w10, w8, w10, w13
        sub     w10, w10, w9
        str     w10, [x28, #L_PAUSEY]
        sub     w10, w10, w9            // над ней — кнопка режима
        sub     w10, w10, w8, lsr #2
        str     w10, [x28, #L_MODEY]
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
        lsr     w5, w2, #1
        bl      fill_round
        b       4f
3:      mov     w9, #14                 // блок: зазор и скругление
        udiv    w9, w21, w9
        add     w9, w9, #1
        add     w0, w0, w9
        add     w1, w1, w9
        sub     w2, w21, w9, lsl #1
        adrp    x10, colors
        add     x10, x10, :lo12:colors
        ldr     w4, [x10, w27, uxtw #2]
        bl      cell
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
        adrp    x11, colors
        add     x11, x11, :lo12:colors
        ldr     w4, [x11, w26, uxtw #2]
        bl      cell
6:      add     w21, w21, #1
        cmp     w21, #8
        b.lt    5b

        ldr     w0, [x28, #ST_MODE]     // режим — под заголовком
        add     w0, w0, #T_MODE
        mov     w1, w22
        add     w2, w20, w25
        mov     w3, w24
        COL     w4, K_DIM
        bl      label
        mov     w0, #T_REC              // рекорд
        mov     w1, w22
        mov     w9, #29
        mul     w2, w25, w9
        add     w2, w20, w2, lsr #1
        mov     w3, w24
        COL     w4, K_DIM
        bl      label
        add     x9, x28, #ST_REC
        ldr     w10, [x28, #ST_MODE]
        ldr     w0, [x9, w10, uxtw #2]
        bl      num_str
        mov     w1, w22
        mov     w9, #31
        mul     w2, w25, w9
        add     w2, w20, w2, lsr #1
        mov     w3, w24
        COL     w4, K_BRIGHT
        bl      draw_str

        mov     w0, w22                 // кнопка режима
        ldr     w1, [x28, #L_MODEY]
        mov     w2, w23
        ldr     w3, [x28, #L_PAUSEH]
        COL     w4, K_BTN
        ldr     w5, [x28, #L_C]
        lsr     w5, w5, #1
        bl      fill_round
        mov     w0, #T_MODEBTN
        bl      str_nth
        add     w1, w22, w23, lsr #1
        ldr     w2, [x28, #L_MODEY]
        ldr     w3, [x28, #L_PAUSEH]
        mov     w9, #7
        msub    w3, w24, w9, w3
        add     w2, w2, w3, lsr #1
        mov     w3, w24
        COL     w4, K_BTNTXT
        bl      draw_center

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
        ldr     w9, [x28, #L_PX]        // кнопка режима — в любом состоянии
        cmp     w0, w9
        b.lt    10f
        ldr     w9, [x28, #L_MODEY]
        ldr     w10, [x28, #L_PAUSEH]
        sub     w9, w1, w9
        cmp     w9, w10                 // беззнаково: ловит и «выше»
        b.hs    10f
        mov     w0, #'m'
        ret
10:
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
        bl      commit_rec              // процесс могут закрыть без предупреждения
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
        ldr     x19, [x0, #32]          // internalDataPath

        ldr     w9, [x28, #ST_RNG]      // первая игра (процесс может жить дольше окна)
        cbnz    w9, 1f
        bl      now_ms
        eor     x0, x0, x0, lsr #32
        orr     w0, w0, #1
        str     w0, [x28, #ST_RNG]
        mov     w20, #-1                // файл с рекордами в папке приложения
        mov     x0, x19
        bl      chdir
        cbnz    w0, 2f
        LA      x0, recfile
        mov     w1, #0x42               // O_RDWR | O_CREAT
        mov     w2, #0600
        bl      open
        mov     w20, w0
2:      str     w20, [x28, #ST_FD]
        bl      load_rec
        bl      new_game

1:      ldr     w9, [x28, #ST_SCORE]    // Android может пересоздать окно сразу после
        cbnz    w9, 3f                  // запуска: нетронутую партию не держим на паузе
        str     wzr, [x28, #ST_PAUSE]
        bl      set_last
3:      bl      ALooper_forThread       // таймер 60 Гц через timerfd в цикле событий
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
        .byte   29, 'a', 32, 'd', 47, 's', 51, 'w', 44, 'p', 46, 'r', 41, 'm'
        .byte   0xFF
        .org    L_SW
        .space  L_MODEY + 4 - L_SW

        .section .rodata
recfile: .asciz "records"
btnact: .ascii  "awds "                 // кнопки: ← ↻ → ↓ ⤓

        .include "font.inc"

        .bss
        .p2align 4
        .space  16                      // сторона ячейки и угла в cbuf
cbuf:   .space  128*128                 // покрытие пикселей угла ячейки
gbuf:   .space  GBUF*GBUF               // покрытие пикселей символа, 0..255
