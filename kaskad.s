// «Каскад» — игра с падающими блоками для терминала macOS.
// Ассемблер ARM64 (Apple Silicon), вывод через ANSI 256 цветов.
// Версия 3: ужата по размеру.
//
// Сборка:  clang -o kaskad kaskad.s
// Запуск:  ./kaskad
//
// Управление: ← → двигать, ↑ вращать, ↓ вниз, пробел — сбросить,
//             p — пауза, q — выход, r — новая игра после проигрыша.
// Также работают wasd и hjkl.
//
// Глобальные регистры на всю программу:
//   x28 — база данных (состояние, таблицы, строки — всё в одном блоке)
//   x27 — начало буфера кадра, x20 — курсор в нём
// Внутренние процедуры не строят frame record (x29): так короче.

        .equ W, 10
        .equ H, 20

        // поля состояния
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
        .equ ST_BOARD, 64               // 200 байт: 0 = пусто, 1..7 = цвет
        .equ ST_VIEW,  272              // 200 байт: кадр для отрисовки

        // таблицы в том же блоке (проверяются директивами .org ниже)
        .equ O_SHAPES,  480
        .equ O_POINTS,  536
        .equ O_KICKS,   556
        .equ O_COLORS,  561
        .equ O_GLYPHS,  571
        .equ O_LINETAB, 581
        .equ O_NUMTAB,  603
        .equ O_KEYMAP,  625
        .equ O_PFD,     644
        .equ O_TIO_OLD, 656
        .equ O_TIO_NEW, 736
        .equ O_INBUF,   816
        .equ O_STRS,    848

        .equ CLOCK_MONOTONIC, 6
        .equ TCSAFLUSH, 2
        .equ LFLAG_OFF, 24
        .equ VMIN_OFF,  48              // c_cc[VMIN], следом c_cc[VTIME]
        .equ RAWBITS, 0x588             // ECHO|ISIG|ICANON|IEXTEN

        // номера строк в блоке strs (считая с 1)
        .equ S_FG, 1
        .equ S_NBR, 13
        .equ S_OVER, 20
        .equ S_PAUSE, 21
        .equ S_INIT, 22
        .equ S_EXIT, 23
        .equ S_HOME, 24
        .equ S_EOL, 25
        .equ S_LB, 26
        .equ S_RB, 27
        .equ S_DASH, 28
        .equ S_TL, 29                   // S_TR = 30
        .equ S_BL, 31                   // S_BR = 32

        .text
        .p2align 2

// ---------------------------------------------------------------
// cells(w0=фигура, w1=поворот, w2=x, w3=y, w4=значение, x5=куда)
//   x5 = 0: проверка, w0 = 1, если фигура во что-то упирается
//   x5 ≠ 0: записать w4 в клетки фигуры (вне поля — пропустить)
// ---------------------------------------------------------------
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
        add     w13, w13, w2            // столбец
        lsr     w14, w11, #2
        add     w14, w14, w3            // строка
        cmp     w13, #W                 // беззнаково: ловит и x < 0
        b.hs    7f
        cmp     w14, #H
        b.ge    7f
        tbnz    w14, #31, 8f            // выше стакана — можно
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

cur:                                    // w0..w3 = фигура, поворот, x, y
        ldp     w0, w1, [x28, #ST_P]
        ldp     w2, w3, [x28, #ST_X]
        ret

rand7:                                  // xorshift32 % 7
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
        mov     w0, #CLOCK_MONOTONIC
        b       _clock_gettime_nsec_np

set_last:
        str     x30, [sp, #-16]!
        bl      now_ns
        str     x0, [x28, #ST_LAST]
        ldr     x30, [sp], #16
        ret

copy8:                                  // x0 ← x1, w2 слов по 8 байт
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
        str     w0, [x28, #ST_OVER]     // не влезла — конец игры
        bl      rand7
        str     w0, [x28, #ST_NEXT]
        ldr     x30, [sp], #16
        ret

// try_move(w0=dповорот, w1=dx, w2=dy) -> w0 = 1, если получилось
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

// rotate(): поворот со сдвигами от стенок 0, -1, +1, -2, +2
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

// clear_lines(): убрать заполненные строки, начислить очки
clear_lines:
        mov     w9, #H-1                // строка
        mov     w10, #0                 // сколько убрано
        add     x15, x28, #ST_BOARD
        add     x13, x15, #W
1:      tbnz    w9, #31, 5f
        mov     w11, #W
        umaddl  x14, w9, w11, x15       // начало строки
2:      ldrb    w16, [x14], #1
        cbz     w16, 4f
        subs    w11, w11, #1
        b.ne    2b
        add     w10, w10, #1            // полная: всё выше — на строку вниз
3:      ldurb   w16, [x14, #-11]
        strb    w16, [x14, #-1]!
        cmp     x14, x13
        b.hi    3b
        str     xzr, [x15]              // верхняя строка — пустая
        strh    wzr, [x15, #8]
        b       1b                      // ту же строку ещё раз
4:      sub     w9, w9, #1
        b       1b
5:      cbz     w10, 9f
        ldp     w11, w14, [x28, #ST_LINES]   // линии, уровень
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

// ---------------------------------------------------------------
// Вывод в буфер: x20 — курсор
// ---------------------------------------------------------------
emit:
1:      ldrb    w9, [x0], #1
        cbz     w9, 2f
        strb    w9, [x20], #1
        b       1b
2:      ret

emit_nth:                               // w0 = номер строки в strs, 0 = ничего
        cbz     w0, 3f
        add     x9, x28, #O_STRS
1:      subs    w0, w0, #1
        b.eq    2f
4:      ldrb    w10, [x9], #1
        cbnz    w10, 4b
        b       1b
2:      mov     x0, x9
        b       emit
3:      ret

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

// emit_cell(w0 = 0..9): «ESC[38;5;» + номер цвета + «m» и глиф
emit_cell:
        stp     x19, x30, [sp, #-16]!
        mov     w19, w0
        mov     w0, #S_FG
        bl      emit_nth
        add     x9, x28, #O_COLORS
        ldrb    w0, [x9, w19, uxtw]
        bl      emit_num
        add     x9, x28, #O_GLYPHS
        ldrb    w0, [x9, w19, uxtw]
        ldp     x19, x30, [sp], #16
        b       emit_nth

// border(w0 = левый угол, w1 = правый угол)
border:
        stp     x19, x30, [sp, #-32]!
        str     x21, [sp, #16]
        mov     w21, w1
        bl      emit_nth
        mov     w19, #2*W+2
1:      mov     w0, #S_DASH
        bl      emit_nth
        subs    w19, w19, #1
        b.ne    1b
        mov     w0, w21
        ldr     x21, [sp, #16]
        ldp     x19, x30, [sp], #32
        b       emit_nth

// side(w0 = строка экрана): надпись из linetab, число из numtab,
// превью следующей фигуры и строка состояния
side:
        stp     x19, x30, [sp, #-32]!
        str     x21, [sp, #16]
        mov     w19, w0
        add     x9, x28, #O_LINETAB
        ldrb    w0, [x9, w19, uxtw]
        bl      emit_nth
        add     x9, x28, #O_NUMTAB
        ldrb    w9, [x9, w19, uxtw]
        cbz     w9, 1f
        ldr     w0, [x28, x9]
        bl      emit_num
1:      sub     w11, w19, #9            // строки 9 и 10: превью
        cmp     w11, #1
        b.hi    3f
        add     x9, x28, #O_SHAPES
        ldr     w10, [x28, #ST_NEXT]
        add     x9, x9, w10, uxtw #3
        ldrh    w21, [x9]
        lsr     w12, w21, #4            // у палки верхняя строка пустая
        tst     w21, #0xF
        csel    w21, w21, w12, ne
        lsl     w11, w11, #2
        lsr     w21, w21, w11
        mov     w19, #4
2:      ldr     w0, [x28, #ST_NEXT]
        add     w0, w0, #1
        mov     w10, #9
        tst     w21, #1
        csel    w0, w0, w10, ne
        bl      emit_cell
        lsr     w21, w21, #1
        subs    w19, w19, #1
        b.ne    2b
        mov     w0, #S_NBR
        b       4f
3:      cmp     w19, #19
        b.ne    9f
        ldp     w9, w10, [x28, #ST_OVER]
        mov     w0, #S_OVER
        cbnz    w9, 4f
        mov     w0, #S_PAUSE
        cbz     w10, 9f
4:      bl      emit_nth
9:      ldr     x21, [sp, #16]
        ldp     x19, x30, [sp], #32
        ret

flush:
        mov     w0, #1
        mov     x1, x27
        sub     x2, x20, x27
        b       _write

put_nth:                                // вывести строку strs сразу
        str     x30, [sp, #-16]!
        mov     x20, x27
        bl      emit_nth
        ldr     x30, [sp], #16
        b       flush

// render(): собрать кадр и вывести одним write
render:
        stp     x19, x30, [sp, #-32]!
        stp     x23, x24, [sp, #16]
        add     x0, x28, #ST_VIEW
        add     x1, x28, #ST_BOARD
        mov     w2, #W*H/8
        bl      copy8
        ldr     w9, [x28, #ST_OVER]
        cbnz    w9, 3f
        ldr     w19, [x28, #ST_Y]       // тень: куда упадёт фигура
2:      bl      cur
        add     w3, w19, #1
        bl      collide
        cbnz    w0, 21f
        add     w19, w19, #1
        b       2b
21:     bl      cur
        mov     w3, w19
        mov     w4, #8
        add     x5, x28, #ST_VIEW
        bl      cells
        bl      cur
        add     w4, w0, #1
        add     x5, x28, #ST_VIEW
        bl      cells
3:      mov     x20, x27
        mov     w0, #S_HOME
        bl      emit_nth
        add     x24, x28, #ST_VIEW      // идём по кадру подряд
        mov     w23, #0                 // строки экрана 0..21
4:      cmp     w23, #0
        ccmp    w23, #H+1, #4, ne
        b.ne    42f
        cmp     w23, #0                 // верх или низ стакана
        mov     w0, #S_TL
        mov     w9, #S_BL
        csel    w0, w0, w9, eq
        add     w1, w0, #1
        bl      border
        b       45f
42:     mov     w0, #S_LB
        bl      emit_nth
        mov     w19, #W
43:     ldrb    w0, [x24], #1
        bl      emit_cell
        subs    w19, w19, #1
        b.ne    43b
        mov     w0, #S_RB
        bl      emit_nth
45:     mov     w0, w23
        bl      side
        mov     w0, #S_EOL
        bl      emit_nth
        add     w23, w23, #1
        cmp     w23, #H+2
        b.lt    4b
        ldp     x23, x24, [sp, #16]
        ldp     x19, x30, [sp], #32
        b       flush

new_game:
        str     x30, [sp, #-16]!
        add     x9, x28, #ST_BOARD
        mov     w10, #W*H/8
1:      str     xzr, [x9], #8
        subs    w10, w10, #1
        b.ne    1b
        stp     wzr, wzr, [x28, #ST_SCORE]   // счёт, линии
        mov     w9, #1
        str     w9, [x28, #ST_LEVEL]
        str     wzr, [x28, #ST_PAUSE]
        bl      rand7
        str     w0, [x28, #ST_NEXT]
        bl      spawn
        ldr     x30, [sp], #16
        b       set_last

// ---------------------------------------------------------------
// main не возвращается, а завершает процесс через exit:
// поэтому сохранять регистры вызывающего не нужно.
        .globl  _main
_main:
        adrp    x28, data@PAGE
        add     x28, x28, data@PAGEOFF
        adrp    x27, outbuf@PAGE
        add     x27, x27, outbuf@PAGEOFF

        mov     w0, #0                  // «сырой» режим терминала
        add     x1, x28, #O_TIO_OLD
        bl      _tcgetattr
        add     x19, x28, #O_TIO_NEW
        mov     x0, x19
        add     x1, x28, #O_TIO_OLD
        mov     w2, #9
        bl      copy8
        ldr     x12, [x19, #LFLAG_OFF]
        mov     x13, #RAWBITS
        bic     x12, x12, x13
        str     x12, [x19, #LFLAG_OFF]
        mov     w12, #1                 // VMIN = 1, VTIME = 0
        strh    w12, [x19, #VMIN_OFF]
        mov     w0, #0
        mov     w1, #TCSAFLUSH
        mov     x2, x19
        bl      _tcsetattr
        mov     w0, #S_INIT
        bl      put_nth

        bl      now_ns                  // зерно генератора
        eor     x0, x0, x0, lsr #32
        orr     w0, w0, #1
        str     w0, [x28, #ST_RNG]
        add     x23, x28, #O_INBUF
        mov     w21, #0                 // индекс и число байт ввода
        mov     w22, #0
        bl      new_game

main_loop:
        bl      render
        ldp     w9, w10, [x28, #ST_OVER]
        orr     w9, w9, w10
        mov     w25, #500               // на паузе просто ждём клавишу
        cbnz    w9, wait_key
        ldr     w9, [x28, #ST_LEVEL]    // шаг: 800 − 70·(уровень−1) мс, ≥ 100
        mov     w10, #870
        mov     w11, #70
        msub    w25, w9, w11, w10
        mov     w10, #100
        cmp     w25, w10
        csel    w25, w25, w10, gt
        bl      now_ns
        ldr     x9, [x28, #ST_LAST]
        sub     x9, x0, x9
        mov     x10, #16960             // 1 000 000 нс в мс
        movk    x10, #15, lsl #16
        udiv    x9, x9, x10
        subs    w25, w25, w9            // осталось ждать, мс
        b.gt    wait_key
        mov     w25, #0                 // пора: шаг вниз без очков
        mov     w26, #0
        b       drop
wait_key:
        add     x0, x28, #O_PFD
        mov     w1, #1
        mov     w2, w25
        bl      _poll
        cmp     w0, #0
        b.le    main_loop
        mov     w0, #0
        mov     x1, x23
        mov     x2, #32
        bl      _read
        cmp     x0, #0
        b.le    quit
        mov     w22, w0
        mov     w21, #0

// Стрелки приходят как ESC [ A..D: ESC и «[» ничего не делают,
// а A..D, hjkl и Ctrl+C переводятся по таблице keymap.
keys:   cmp     w21, w22
        b.ge    main_loop
        ldrb    w24, [x23, w21, uxtw]
        add     w21, w21, #1
        add     x9, x28, #O_KEYMAP
1:      ldrb    w10, [x9], #2
        cbz     w10, 2f
        cmp     w10, w24
        b.ne    1b
        ldurb   w24, [x9, #-1]
2:      cmp     w24, #'q'
        b.eq    quit
        ldp     w9, w10, [x28, #ST_OVER]
        cbz     w9, 3f
        cmp     w24, #'r'
        b.ne    keys
        bl      new_game
        b       keys
3:      cmp     w24, #'p'
        b.ne    4f
        eor     w10, w10, #1
        str     w10, [x28, #ST_PAUSE]
        bl      set_last
        b       keys
4:      cbnz    w10, keys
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
        b       keys
5:      bl      try_move
        b       keys
6:      mov     w25, #1                 // ↓: одна клетка, +1 очко
        mov     w26, #0
        cmp     w24, #'s'
        b.eq    drop
        cmp     w24, #' '               // пробел: до дна, +2 за клетку
        b.ne    keys
        mov     w25, #2
        mov     w26, #1
drop:   mov     w0, #0
        mov     w1, #0
        mov     w2, #1
        bl      try_move
        cbz     w0, 7f
        ldr     w9, [x28, #ST_SCORE]
        add     w9, w9, w25
        str     w9, [x28, #ST_SCORE]
        cbnz    w26, drop
        bl      set_last
        b       keys
7:      bl      lock_piece
        b       keys

quit:   mov     w0, #0
        mov     w1, #TCSAFLUSH
        add     x2, x28, #O_TIO_OLD
        bl      _tcsetattr
        mov     w0, #S_EXIT
        bl      put_nth
        mov     w0, #0
        bl      _exit

// ---------------------------------------------------------------
// Единый блок данных: состояние, таблицы и строки, база — x28.
        .section __DATA,__data
        .p2align 4
data:   .space  480                     // состояние

        .org    O_SHAPES
// 7 фигур × 4 поворота, 16 бит: бит (строка*4 + столбец)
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
        .org    O_COLORS                // 0 пусто, 1..7 фигуры, 8 тень, 9 пусто в превью
        .byte   237, 116, 222, 140, 114, 174, 110, 216, 239, 0
        .org    O_GLYPHS
        .byte   2, 5, 5, 5, 5, 5, 5, 5, 3, 4
        .org    O_LINETAB               // надпись для строк экрана 0..21
        .byte   6, 0, 7, 8, 0, 9, 10, 0, 11, 12, 12, 14, 0, 15, 16, 17, 18, 19, 0, 0, 0, 0
        .org    O_NUMTAB                // поле состояния с числом (0 = нет)
        .byte   0, 0, 0, ST_SCORE, 0, ST_LEVEL, ST_LINES, 0, 0, 0, 0
        .byte   0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        .org    O_KEYMAP                // пары «пришло → значит»
        .ascii  "AwBsCdDahakwjsld\003q"
        .byte   0
        .org    O_PFD                   // struct pollfd { fd = 0, events = POLLIN }
        .long   0
        .short  1, 0
        .org    O_TIO_OLD
        .space  80
        .org    O_TIO_NEW
        .space  80
        .org    O_INBUF
        .space  32
        .org    O_STRS
// Все строки подряд; emit_nth находит N-ю, пропуская нули.
        .asciz "\033[38;5;"                         // 1
        .asciz "m· "                                // 2 пусто
        .asciz "m░░"                                // 3 тень
        .asciz "m  "                                // 4
        .asciz "m██"                                // 5 блок
        .asciz "   \033[1;38;5;255mkaskad"          // 6
        .asciz "   \033[38;5;243mscore"             // 7
        .asciz "   \033[1;38;5;255m"                // 8
        .asciz "   \033[38;5;243mlevel "            // 9
        .asciz "   \033[38;5;243mlines "            // 10
        .asciz "   \033[38;5;237m╭─ \033[38;5;243mnext\033[38;5;237m ─────╮"  // 11
        .asciz "   \033[38;5;237m│  "               // 12
        .asciz "\033[38;5;237m  │"                 // 13
        .asciz "   \033[38;5;237m╰────────────╯"    // 14
        .asciz "   \033[38;5;240m← → a d  move"       // 15
        .asciz "   \033[38;5;240m↑ w      rotate"     // 16
        .asciz "   \033[38;5;240m↓ s      down"       // 17
        .asciz "   \033[38;5;240mspace    drop"       // 18
        .asciz "   \033[38;5;240mp pause  q quit"   // 19
        .asciz "   \033[1;38;5;174mgame over  r restart"  // 20
        .asciz "   \033[1;38;5;222mpaused"          // 21
        .asciz "\033[?1049h\033[?25l\033[2J"        // 22
        .asciz "\033[0m\033[?25h\033[?1049l"        // 23
        .asciz "\033[H"                             // 24
        .asciz "\033[0m\033[K\r\n"                  // 25
        .asciz "\033[38;5;237m│ "                   // 26
        .asciz "\033[38;5;237m │"                   // 27
        .asciz "─"                                  // 28
        .asciz "\033[38;5;237m╭"                    // 29
        .asciz "╮"                                  // 30
        .asciz "\033[38;5;237m╰"                    // 31
        .asciz "╯"                                  // 32

        .zerofill __DATA,__bss,outbuf,16384,4
