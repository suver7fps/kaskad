// «Каскад» — игра с падающими блоками для терминала macOS.
// Ассемблер ARM64 (Apple Silicon), вывод через ANSI 256 цветов.
// Версия 3: ужата по размеру.
//
// Сборка:  clang -o kaskad kaskad.s
// Запуск:  ./kaskad
//
// Управление: ← → двигать, ↑ вращать, ↓ вниз, пробел — сбросить,
//             p — пауза, q — выход, r — новая игра после проигрыша,
//             m — режим: скорость растёт, постоянная, дуэль, вместе.
// Вдвоём: левый игрок — a d w s и пробел, правый — стрелки и Enter.
// Рекорды лежат в ~/.kaskad.
// Также работают wasd и hjkl.
//
// Глобальные регистры на всю программу:
//   x28 — база данных (состояние, таблицы, строки — всё в одном блоке)
//   x27 — начало буфера кадра, x20 — курсор в нём
// Внутренние процедуры не строят frame record (x29): так короче.

        .equ W, 10
        .equ H, 20
        .equ WTEAM, 16                  // ширина поля в режиме «вместе»
        .equ MAXCELLS, WTEAM*H

        // режимы
        .equ M_RISING, 0                // скорость растёт
        .equ M_STEADY, 1                // скорость постоянная
        .equ M_DUEL,   2                // двое, у каждого своё поле
        .equ M_TEAM,   3                // двое на одном широком поле
        .equ K_GARBAGE, 11              // клетка ряда, присланного соперником

        // состояние загруженного игрока и общее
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
        .equ ST_MODE,  44
        .equ ST_LAST,  48
        .equ ST_W,     56               // ширина поля
        .equ ST_PLAYER, 60              // чьи данные загружены: 0 левый, 1 правый
        .equ ST_REC,   64               // рекорд для каждого режима
        .equ ST_FD,    80               // файл с рекордами
        .equ ST_LOSER, 84
        .equ ST_WINS,  88               // победы левого и правого
        .equ ST_HELD,  96               // удерживаемые клавиши (Mac, Windows)
        .equ ST_BOARD, 112              // 0 = пусто, 1..7 = цвет
        .equ ST_VIEW,  432              // кадр для отрисовки
        .equ ST_SAVE,  752              // другой игрок: те же поля, что с 0
        .equ ST_BOARD2, 816             // и его поле
        .equ ST_VIEW2, 1136             // кадр правого поля (терминал)


        // таблицы в том же блоке (проверяются директивами .org ниже)
        .equ O_SHAPES,  1456
        .equ O_POINTS,  1512
        .equ O_KICKS,   1532
        .equ O_COLORS,  1537
        .equ O_GLYPHS,  1549
        .equ O_LINETAB, 1561            // по 22 строки: один игрок, дуэль, вместе
        .equ O_NUMTAB,  1627
        .equ O_KEYMAP,  1693
        .equ O_PFD,     1716
        .equ O_TIO_OLD, 1728
        .equ O_TIO_NEW, 1808
        .equ O_INBUF,   1888
        .equ O_STRS,    1920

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
        .equ S_REC, 33
        .equ S_KEYM, 34
        .equ S_MODE, 35                 // 35..38
        .equ S_LSCORE, 39
        .equ S_RSCORE, 40
        .equ S_PLINES, 41
        .equ S_PWINS, 42
        .equ S_KEYS2, 43                // 43..46
        .equ S_WINL, 47                 // 48 — победил правый

        .text
        .p2align 2

// ================= логика игры (одинакова в kaskad.s и mac/kaskad_mac.s) =================
//
// Второй игрок: функции всегда работают с «загруженным» игроком, а данные
// другого лежат в ST_SAVE и ST_BOARD2. swap_player меняет их местами.
// В дуэли у каждого всё своё, в режиме «вместе» общие поле, счёт и уровень.

// cells(w0=фигура, w1=поворот, w2=x, w3=y, w4=значение, x5=куда)
//   x5 = 0: проверка, w0 = 1, если фигура во что-то упирается
//   x5 ≠ 0: записать w4 в клетки фигуры (вне поля — пропустить)
collide:
        mov     x5, #0
cells:
        add     x9, x28, #O_SHAPES
        add     w10, w1, w0, lsl #2
        ldrh    w10, [x9, w10, uxtw #1]
        add     x6, x28, #ST_BOARD
        ldr     w16, [x28, #ST_W]
        mov     w11, #0
1:      lsr     w12, w10, w11
        tbz     w12, #0, 8f
        and     w13, w11, #3
        add     w13, w13, w2            // столбец
        lsr     w14, w11, #2
        add     w14, w14, w3            // строка
        cmp     w13, w16                // беззнаково: ловит и x < 0
        b.hs    7f
        cmp     w14, #H
        b.ge    7f
        tbnz    w14, #31, 8f            // выше стакана — можно
        madd    w15, w14, w16, w13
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
        mov     w0, #6                  // CLOCK_MONOTONIC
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

zero8:                                  // обнулить w2 слов по 8 байт с x0
        str     xzr, [x0], #8
        subs    w2, w2, #1
        b.ne    zero8
        ret

swap4:                                  // обменять w11 слов по 4 байта
        ldr     w12, [x9]
        ldr     w13, [x10]
        str     w13, [x9], #4
        str     w12, [x10], #4
        subs    w11, w11, #1
        b.ne    swap4
        ret

// swap_player(): загрузить другого игрока
swap_player:
        str     x30, [sp, #-16]!
        ldr     w14, [x28, #ST_MODE]
        mov     x9, x28
        add     x10, x28, #ST_SAVE
        cmp     w14, #M_DUEL            // вместе: фигура и «далее»,
        mov     w11, #5                 // дуэль: ещё счёт, линии, уровень, ГСЧ
        mov     w12, #9
        csel    w11, w12, w11, eq
        bl      swap4
        add     x9, x28, #ST_LAST
        add     x10, x28, #ST_SAVE+ST_LAST
        mov     w11, #2
        bl      swap4
        cmp     w14, #M_DUEL
        b.ne    1f
        add     x9, x28, #ST_BOARD
        add     x10, x28, #ST_BOARD2
        mov     w11, #MAXCELLS/4
        bl      swap4
1:      ldr     w9, [x28, #ST_PLAYER]
        eor     w9, w9, #1
        str     w9, [x28, #ST_PLAYER]
        ldr     x30, [sp], #16
        ret

spawn:
        str     x30, [sp, #-16]!
        ldr     w0, [x28, #ST_NEXT]
        mov     w1, #0
        mov     w2, #3
        mov     w3, #0
        ldp     w9, w10, [x28, #ST_W]   // ширина, игрок
        cmp     w9, #W
        b.eq    1f
        mov     w9, #2                  // вместе: у каждого своя половина
        add     w2, w9, w10, lsl #3
1:      stp     w0, w1, [x28, #ST_P]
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

// clear_lines() -> w0: убрать заполненные строки, начислить очки
clear_lines:
        mov     w9, #H-1                // строка
        mov     w0, #0                  // сколько убрано
        ldr     w17, [x28, #ST_W]
        add     x15, x28, #ST_BOARD
        add     x13, x15, x17
1:      tbnz    w9, #31, 5f
        mov     w11, w17
        umaddl  x14, w9, w17, x15       // начало строки
2:      ldrb    w16, [x14], #1
        cbz     w16, 4f
        subs    w11, w11, #1
        b.ne    2b
        add     w0, w0, #1              // полная: всё выше — на строку вниз
3:      sub     x14, x14, #1
        cmp     x14, x13
        b.lo    33f
        sub     x12, x14, x17
        ldrb    w16, [x12]
        strb    w16, [x14]
        b       3b
33:     strb    wzr, [x14], #-1         // верхняя строка — пустая
        cmp     x14, x15
        b.hs    33b
        b       1b                      // ту же строку ещё раз
4:      sub     w9, w9, #1
        b       1b
5:      cbz     w0, 9f
        ldp     w11, w14, [x28, #ST_LINES]   // линии, уровень
        add     w11, w11, w0
        add     x12, x28, #O_POINTS
        ldr     w13, [x12, w0, uxtw #2]
        mul     w13, w13, w14
        ldr     w12, [x28, #ST_SCORE]
        add     w12, w12, w13
        str     w12, [x28, #ST_SCORE]
        mov     w12, #10
        udiv    w13, w11, w12
        add     w13, w13, #1
        ldr     w12, [x28, #ST_MODE]    // без ускорения уровень всегда 1
        cmp     w12, #M_STEADY
        csinc   w13, w13, wzr, ne
        stp     w11, w13, [x28, #ST_LINES]
9:      ret

// garbage(w0 = n): поднять поле на n рядов, снизу — серые ряды с дырой
garbage:
        ldr     x9, [x28, #ST_LAST]     // дыра — по часам: ГСЧ трогать нельзя,
        mov     x10, #10                // иначе разойдутся фигуры игроков
        udiv    x11, x9, x10
        msub    x11, x11, x10, x9
        add     x12, x28, #ST_BOARD
        mov     w13, #W
        umaddl  x13, w0, w13, x12
        add     x14, x12, #W*H
1:      cmp     x13, x14
        b.hs    2f
        ldrb    w15, [x13], #1
        strb    w15, [x12], #1
        b       1b
2:      mov     w10, #0                 // столбец
3:      cmp     w10, w11
        mov     w15, #K_GARBAGE
        csel    w15, wzr, w15, eq
        strb    w15, [x12], #1
        add     w10, w10, #1
        cmp     w10, #W
        b.lt    3b
        cmp     x12, x14
        b.lo    2b
        ret

// unstick(): если под фигурой изменилось поле — поднять её до свободного места
unstick:
        str     x30, [sp, #-16]!
1:      bl      cur
        bl      collide
        cbz     w0, 2f
        ldr     w9, [x28, #ST_Y]
        sub     w9, w9, #1
        str     w9, [x28, #ST_Y]
        b       1b
2:      ldr     x30, [sp], #16
        ret

lock_piece:
        stp     x19, x30, [sp, #-16]!
        bl      cur
        add     w4, w0, #1
        add     x5, x28, #ST_BOARD
        bl      cells
        bl      clear_lines
        mov     w19, w0
        ldr     w9, [x28, #ST_MODE]
        cmp     w9, #M_DUEL
        b.lo    2f
        bl      swap_player             // последствия для другого игрока
        ldr     w9, [x28, #ST_MODE]
        cmp     w9, #M_DUEL
        b.ne    1f
        subs    w0, w19, #1             // дуэль: 2, 3, 4 линии → 1, 2, 3 ряда
        b.le    1f
        bl      garbage
1:      bl      unstick
        bl      swap_player
2:      bl      spawn
        ldr     w9, [x28, #ST_OVER]
        cbz     w9, 3f
        ldr     w9, [x28, #ST_PLAYER]   // проиграл тот, кому некуда ставить
        str     w9, [x28, #ST_LOSER]
        eor     w9, w9, #1
        add     x10, x28, #ST_WINS
        ldr     w11, [x10, w9, uxtw #2]
        add     w11, w11, #1
        str     w11, [x10, w9, uxtw #2]
        bl      commit_rec
3:      ldp     x19, x30, [sp], #16
        b       set_last

new_player:
        str     x30, [sp, #-16]!
        stp     wzr, wzr, [x28, #ST_SCORE]   // счёт, линии
        mov     w9, #1
        str     w9, [x28, #ST_LEVEL]
        bl      rand7
        str     w0, [x28, #ST_NEXT]
        bl      spawn
        ldr     x30, [sp], #16
        b       set_last

new_game:
        str     x30, [sp, #-16]!
        ldr     w9, [x28, #ST_MODE]
        cmp     w9, #M_TEAM
        mov     w10, #W
        mov     w11, #WTEAM
        csel    w10, w11, w10, eq
        stp     w10, wzr, [x28, #ST_W]  // ширина, игрок
        add     x0, x28, #ST_BOARD      // поле, кадр, второй игрок, его поле
        mov     w2, #(ST_BOARD2+MAXCELLS-ST_BOARD)/8
        bl      zero8
        str     xzr, [x28, #ST_HELD]
        str     wzr, [x28, #ST_PAUSE]
        ldr     w9, [x28, #ST_RNG]      // в дуэли фигуры у обоих одинаковые
        str     w9, [x28, #ST_SAVE+ST_RNG]
        bl      new_player
        ldr     w9, [x28, #ST_MODE]
        cmp     w9, #M_DUEL
        b.lo    1f
        bl      swap_player
        bl      new_player
        bl      swap_player
1:      ldr     x30, [sp], #16
        ret

// put_ghost(): тень — куда упадёт фигура; put_cur(): сама фигура
put_ghost:
        stp     x19, x30, [sp, #-16]!
        ldr     w19, [x28, #ST_Y]
1:      bl      cur
        add     w3, w19, #1
        bl      collide
        cbnz    w0, 2f
        add     w19, w19, #1
        b       1b
2:      bl      cur
        mov     w3, w19
        mov     w4, #8
        add     x5, x28, #ST_VIEW
        ldp     x19, x30, [sp], #16
        b       cells

put_cur:
        str     x30, [sp, #-16]!
        bl      cur
        add     w4, w0, #1
        add     x5, x28, #ST_VIEW
        ldr     x30, [sp], #16
        b       cells

// build_view(): VIEW = поле + тени + текущие фигуры
build_view:
        stp     x19, x30, [sp, #-16]!
        add     x0, x28, #ST_VIEW
        add     x1, x28, #ST_BOARD
        mov     w2, #MAXCELLS/8
        bl      copy8
        ldr     w9, [x28, #ST_OVER]
        cbnz    w9, 9f
        ldr     w19, [x28, #ST_MODE]
        cmp     w19, #M_TEAM
        b.eq    1f
        bl      put_ghost
        bl      put_cur
        b       9f
1:      bl      put_ghost               // вместе: сначала обе тени
        bl      swap_player
        bl      put_ghost
        bl      put_cur
        bl      swap_player
        bl      put_cur
9:      ldp     x19, x30, [sp], #16
        ret

// Рекорды: по числу на режим в файле, который открыт всю игру (у дуэли — нет).
load_rec:
        ldr     w0, [x28, #ST_FD]
        add     x1, x28, #ST_REC
        mov     x2, #16
        mov     x3, #0
        b       _pread

// commit_rec(): если счёт больше рекорда этого режима — записать
commit_rec:
        stp     x19, x30, [sp, #-16]!
        ldr     w9, [x28, #ST_MODE]
        cmp     w9, #M_DUEL
        b.eq    1f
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
        mov     x2, #16
        mov     x3, #0
        bl      _pwrite
1:      ldp     x19, x30, [sp], #16
        ret

// switch_mode(): следующий режим и новая игра
switch_mode:
        str     x30, [sp, #-16]!
        bl      commit_rec
        ldr     w9, [x28, #ST_MODE]
        add     w9, w9, #1
        and     w9, w9, #3
        str     w9, [x28, #ST_MODE]
        str     xzr, [x28, #ST_WINS]
        ldr     x30, [sp], #16
        b       new_game

// action(w0 = 'a' 'd' 'w' 's' ' '): ход загруженного игрока
action:
        stp     x19, x30, [sp, #-32]!
        str     x20, [sp, #16]
        mov     w9, w0
        mov     w0, #0
        mov     w2, #0
        cmp     w9, #'a'
        mov     w1, #-1
        b.eq    1f
        cmp     w9, #'d'
        mov     w1, #1
        b.eq    1f
        cmp     w9, #'w'
        b.ne    2f
        bl      rotate
        b       9f
1:      bl      try_move
        b       9f
2:      mov     w19, #1                 // ↓: одна клетка, +1 очко
        cmp     w9, #'s'
        b.eq    3f
        cmp     w9, #' '                // пробел: до дна, +2 за клетку
        b.ne    9f
        mov     w19, #2
3:      mov     w0, #0
        mov     w1, #0
        mov     w2, #1
        bl      try_move
        cbz     w0, 4f
        ldr     w9, [x28, #ST_SCORE]
        add     w9, w9, w19
        str     w9, [x28, #ST_SCORE]
        tbnz    w19, #1, 3b
        bl      set_last
        b       9f
4:      bl      lock_piece
9:      ldr     x20, [sp, #16]
        ldp     x19, x30, [sp], #32
        ret

// key(w0 = действие): бит 7 — клавиша правого игрока (в одиночной игре не важен)
key:
        stp     x19, x30, [sp, #-16]!
        mov     w19, w0
        ldp     w9, w10, [x28, #ST_OVER]
        cmp     w19, #'m'               // смена режима; в разгар игры — сначала пауза
        b.ne    2f
        ldr     w11, [x28, #ST_SCORE]
        ldr     w12, [x28, #ST_SAVE+ST_SCORE]
        orr     w11, w11, w12
        cbz     w11, 1f
        orr     w11, w9, w10
        cbnz    w11, 1f
        mov     w19, #'p'
        b       2f
1:      bl      switch_mode
        b       9f
2:      cbz     w9, 3f
        cmp     w19, #'r'
        b.ne    9f
        bl      new_game
        b       9f
3:      cmp     w19, #'p'
        b.ne    4f
        eor     w10, w10, #1
        str     w10, [x28, #ST_PAUSE]
        bl      set_last
        b       9f
4:      cbnz    w10, 9f
        ldr     w9, [x28, #ST_MODE]
        cmp     w9, #M_DUEL
        b.lo    5f
        tbz     w19, #7, 5f
        bl      swap_player
        and     w0, w19, #0x7f
        bl      action
        bl      swap_player
        b       9f
5:      and     w0, w19, #0x7f
        bl      action
9:      ldp     x19, x30, [sp], #16
        ret

// gravity() -> w0 = 1, если фигура загруженного игрока сдвинулась
gravity:
        stp     x19, x30, [sp, #-16]!
        ldr     w9, [x28, #ST_LEVEL]    // шаг: 800 − 70·(уровень−1) мс, ≥ 100
        mov     w10, #870
        mov     w11, #70
        msub    w19, w9, w11, w10
        mov     w10, #100
        cmp     w19, w10
        csel    w19, w19, w10, gt
        bl      now_ns
        ldr     x9, [x28, #ST_LAST]
        sub     x9, x0, x9
        mov     x10, #16960             // 1 000 000 нс в мс
        movk    x10, #15, lsl #16
        udiv    x9, x9, x10
        mov     w0, #0
        cmp     x9, w19, uxtw
        b.lt    9f
        mov     w1, #0
        mov     w2, #1
        bl      try_move
        cbnz    w0, 1f
        bl      lock_piece
        b       2f
1:      bl      set_last
2:      mov     w0, #1
9:      ldp     x19, x30, [sp], #16
        ret

// ticks() -> w0 = 1, если надо перерисовать: ход времени для всех игроков
ticks:
        stp     x19, x30, [sp, #-16]!
        mov     w19, #0
        ldp     w9, w10, [x28, #ST_OVER]
        orr     w9, w9, w10
        cbnz    w9, 9f
        bl      gravity
        mov     w19, w0
        ldr     w9, [x28, #ST_OVER]
        cbnz    w9, 9f
        ldr     w9, [x28, #ST_MODE]
        cmp     w9, #M_DUEL
        b.lo    9f
        bl      swap_player
        bl      gravity
        orr     w19, w19, w0
        bl      swap_player
9:      mov     w0, w19
        ldp     x19, x30, [sp], #16
        ret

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

// frame_row(w23 = строка экрана, x0 = кадр): край или строка стакана
frame_row:
        stp     x19, x30, [sp, #-32]!
        stp     x21, x24, [sp, #16]
        ldr     w19, [x28, #ST_W]
        sub     w9, w23, #1
        umaddl  x24, w9, w19, x0
        cmp     w9, #H
        b.lo    2f
        cmp     w23, #0                 // верх или низ стакана
        mov     w0, #S_TL
        mov     w9, #S_BL
        csel    w21, w0, w9, eq
        mov     w0, w21
        bl      emit_nth
        lsl     w19, w19, #1
        add     w19, w19, #2
1:      mov     w0, #S_DASH
        bl      emit_nth
        subs    w19, w19, #1
        b.ne    1b
        add     w0, w21, #1
        b       4f
2:      mov     w0, #S_LB
        bl      emit_nth
3:      ldrb    w0, [x24], #1
        bl      emit_cell
        subs    w19, w19, #1
        b.ne    3b
        mov     w0, #S_RB
4:      ldp     x21, x24, [sp, #16]
        ldp     x19, x30, [sp], #32
        b       emit_nth

// side(w0 = строка экрана): надпись из linetab, число из numtab,
// режим, превью следующих фигур и строка состояния
side:
        stp     x19, x30, [sp, #-32]!
        stp     x21, x22, [sp, #16]
        mov     w19, w0
        ldr     w9, [x28, #ST_MODE]     // набор таблиц: 0, 0, 1, 2
        subs    w9, w9, #1
        csel    w9, w9, wzr, gt
        mov     w10, #H+2
        madd    w22, w9, w10, w19
        add     x9, x28, #O_LINETAB
        ldrb    w0, [x9, w22, uxtw]
        bl      emit_nth
        add     x9, x28, #O_NUMTAB
        ldrb    w9, [x9, w22, uxtw]
        cbz     w9, 2f
        cmp     w9, #ST_REC/4           // рекорд — свой у каждого режима
        b.ne    1f
        ldr     w10, [x28, #ST_MODE]
        add     w9, w9, w10
1:      ldr     w0, [x28, x9, lsl #2]
        bl      emit_num
2:      ldr     w9, [x28, #ST_MODE]
        add     w0, w9, #S_MODE
        cmp     w19, #1                 // строка режима
        b.eq    8f
        cmp     w19, #H                 // строка состояния
        b.eq    6f
        sub     w11, w19, #9            // превью: строки 9–10 и у второго 11–12
        ldr     w22, [x28, #ST_NEXT]
        cmp     w11, #1
        b.ls    3f
        cmp     w9, #M_DUEL
        b.lo    9f
        ldr     w22, [x28, #ST_SAVE+ST_NEXT]
        sub     w11, w11, #2
        cmp     w11, #1
        b.hi    9f
3:      add     x9, x28, #O_SHAPES
        add     x9, x9, w22, uxtw #3
        ldrh    w21, [x9]
        lsr     w12, w21, #4            // у палки верхняя строка пустая
        tst     w21, #0xF
        csel    w21, w21, w12, ne
        lsl     w11, w11, #2
        lsr     w21, w21, w11
        mov     w19, #4
4:      add     w0, w22, #1
        mov     w10, #9
        tst     w21, #1
        csel    w0, w0, w10, ne
        bl      emit_cell
        lsr     w21, w21, #1
        subs    w19, w19, #1
        b.ne    4b
        mov     w0, #S_NBR
        b       8f
6:      ldp     w10, w11, [x28, #ST_OVER]
        cbz     w10, 7f
        mov     w0, #S_OVER
        cmp     w9, #M_DUEL
        b.ne    8f
        ldr     w10, [x28, #ST_LOSER]
        mov     w0, #S_WINL+1
        sub     w0, w0, w10
        b       8f
7:      mov     w0, #S_PAUSE
        cbz     w11, 9f
8:      bl      emit_nth
9:      ldp     x21, x22, [sp, #16]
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
        str     x23, [sp, #16]
        ldr     w19, [x28, #ST_MODE]
        cmp     w19, #M_DUEL
        b.ne    1f
        bl      swap_player             // дуэль: кадр правого игрока — отдельно
        bl      build_view
        add     x0, x28, #ST_VIEW2
        add     x1, x28, #ST_VIEW
        mov     w2, #MAXCELLS/8
        bl      copy8
        bl      swap_player
1:      bl      build_view
        mov     x20, x27
        mov     w0, #S_HOME
        bl      emit_nth
        mov     w23, #0                 // строки экрана 0..21
2:      add     x0, x28, #ST_VIEW
        bl      frame_row
        cmp     w19, #M_DUEL
        b.ne    3f
        mov     w9, #' '
        strb    w9, [x20], #1
        add     x0, x28, #ST_VIEW2
        bl      frame_row
3:      mov     w0, w23
        bl      side
        mov     w0, #S_EOL
        bl      emit_nth
        add     w23, w23, #1
        cmp     w23, #H+2
        b.lt    2b
        ldr     x23, [sp, #16]
        ldp     x19, x30, [sp], #32
        b       flush

// open_rec(): открыть ~/.kaskad и прочитать рекорды
open_rec:
        sub     sp, sp, #32
        stp     x19, x30, [sp, #16]
        mov     w19, #-1                // нет файла — рекорд живёт до выхода
        adr     x0, s_home
        bl      _getenv
        cbz     x0, 1f
        bl      _chdir
        cbnz    w0, 1f
        adr     x0, s_file
        mov     w1, #0x202              // O_RDWR | O_CREAT
        mov     w9, #0600
        str     x9, [sp]                // права — через стек, как любой «...»
        bl      _open
        mov     w19, w0
1:      str     w19, [x28, #ST_FD]
        bl      load_rec
        ldp     x19, x30, [sp, #16]
        add     sp, sp, #32
        ret

s_home: .asciz  "HOME"
s_file: .asciz  ".kaskad"
        .p2align 2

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
        bl      open_rec
        bl      new_game

main_loop:
        bl      render
wait_key:
        mov     w25, #500               // на паузе просто ждём клавишу
        ldp     w9, w10, [x28, #ST_OVER]
        orr     w9, w9, w10
        cbnz    w9, 1f
        bl      ticks
        cbnz    w0, main_loop
        mov     w25, #10
1:      add     x0, x28, #O_PFD
        mov     w1, #1
        mov     w2, w25
        bl      _poll
        cmp     w0, #0
        b.le    wait_key
        mov     w0, #0
        mov     x1, x23
        mov     x2, #32
        bl      _read
        cmp     x0, #0
        b.le    quit
        mov     w22, w0
        mov     w21, #0

// Стрелки приходят как ESC [ A..D: ESC и «[» ничего не делают, а A..D,
// hjkl, Enter и Ctrl+C переводятся по таблице keymap.
keys:   cmp     w21, w22
        b.ge    main_loop
        ldrb    w0, [x23, w21, uxtw]
        add     w21, w21, #1
        add     x9, x28, #O_KEYMAP
1:      ldrb    w10, [x9], #2
        cbz     w10, 2f
        cmp     w10, w0
        b.ne    1b
        ldurb   w0, [x9, #-1]
2:      cmp     w0, #'q'
        b.eq    quit
        bl      key
        b       keys

quit:   bl      commit_rec
        mov     w0, #0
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
data:   .space  1456                    // состояние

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
        .org    O_COLORS                // 0 пусто, 1..7 фигуры, 8 тень, 9 пусто в превью, 11 серый ряд
        .byte   237, 116, 222, 140, 114, 174, 110, 216, 239, 0, 0, 245
        .org    O_GLYPHS
        .byte   2, 5, 5, 5, 5, 5, 5, 5, 3, 4, 4, 5
        .org    O_LINETAB               // надпись для строк экрана 0..21
        .byte   6, 0, 7, 8, S_REC, 9, 10, 0, 11, 12, 12, 14, 0, 15, 16, 17, 18, 19, S_KEYM, 0, 0, 0
        .byte   6, 0, S_LSCORE, S_PLINES, S_PWINS, S_RSCORE, S_PLINES, S_PWINS, 11, 12, 12, 12, 12, 14
        .byte   S_KEYS2, S_KEYS2+1, S_KEYS2+2, S_KEYS2+3, 19, S_KEYM, 0, 0
        .byte   6, 0, 7, 8, S_REC, 9, 10, 0, 11, 12, 12, 12, 12, 14
        .byte   S_KEYS2, S_KEYS2+1, S_KEYS2+2, S_KEYS2+3, 19, S_KEYM, 0, 0
        .org    O_NUMTAB                // поле с числом, смещение / 4 (0 = нет)
        .byte   0, 0, 0, ST_SCORE/4, ST_REC/4, ST_LEVEL/4, ST_LINES/4
        .space  15
        .byte   0, 0, ST_SCORE/4, ST_LINES/4, ST_WINS/4
        .byte   (ST_SAVE+ST_SCORE)/4, (ST_SAVE+ST_LINES)/4, ST_WINS/4+1
        .space  14
        .byte   0, 0, 0, ST_SCORE/4, ST_REC/4, ST_LEVEL/4, ST_LINES/4
        .space  15
        .org    O_KEYMAP                // пары «пришло → значит», +128 — правый игрок
        .ascii  "A\367B\363C\344D\341h\341k\367j\363l\344\n\240\003q"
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
        .asciz "   \033[38;5;243mprevious best "    // 33
        .asciz "   \033[38;5;240mm mode"            // 34
        .asciz "   \033[38;5;243mspeed rises"       // 35
        .asciz "   \033[38;5;243mspeed constant"    // 36
        .asciz "   \033[38;5;243m2 players: duel"   // 37
        .asciz "   \033[38;5;243m2 players: team"   // 38
        .asciz "   \033[38;5;243mleft  score "      // 39
        .asciz "   \033[38;5;243mright score "      // 40
        .asciz "   \033[38;5;243m      lines "      // 41
        .asciz "   \033[38;5;243m      wins  "      // 42
        .asciz "   \033[38;5;240ma d    ← →   move" // 43
        .asciz "   \033[38;5;240mw      ↑     rotate"  // 44
        .asciz "   \033[38;5;240ms      ↓     down" // 45
        .asciz "   \033[38;5;240mspace  enter drop" // 46
        .asciz "   \033[1;38;5;222mleft wins   r restart"   // 47
        .asciz "   \033[1;38;5;222mright wins  r restart"   // 48

        .zerofill __DATA,__bss,outbuf,16384,4
