// «Каскад» для Mac: приложение с собственным окном.
// Ассемблер ARM64, окно и рисование — Cocoa и Core Graphics,
// вызовы Objective-C идут напрямую через objc_msgSend.
//
// Сборка: ./build-mac.sh  (получится Kaskad.app)
//
// Управление: ← → двигать, ↑ вращать, ↓ вниз, пробел — сбросить,
//             P — пауза, Q — выход, R — новая игра после проигрыша,
//             M — режим: скорость растёт, постоянная, дуэль, вместе.
// Вдвоём: левый игрок — A D W S и пробел, правый — стрелки и Enter.
// Рекорды лежат в ~/.kaskad (общие с терминальной версией).
//
// Логика игры та же, что в терминальной версии (kaskad.s).
// x28 — база блока данных (состояние, таблицы, строки).
// В обработчиках, которые вызывает AppKit, x28 и другие сохраняемые
// регистры запоминаются на входе и восстанавливаются на выходе.
//
// Размеры в коде — для окна обычного размера; imp_draw растягивает рисунок
// под настоящий размер окна и ставит посередине.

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

        // блок данных (проверяется директивами .org)
        .equ O_SHAPES,   1136
        .equ O_POINTS,   1192
        .equ O_KICKS,    1212
        .equ O_KEYTAB,   1220
        .equ O_RGB,      1256
        .equ O_STYLES,   1304
        .equ O_K,        1336           // double 1/255, double 1/60
        .equ O_WEIGHTS,  1352           // 3 double
        .equ O_SELS,     1376           // 45 селекторов
        .equ O_CLS,      1736           // 10 классов
        .equ O_ATTRS,    1816           // 7 словарей атрибутов текста
        .equ O_APP,      1872
        .equ O_NUMBUF,   1880
        .equ O_HOLD,     1896           // клавиши с повтором
        .equ O_PANEL,    1904           // что писать на панели
        .equ O_PANEL2,   1948           // то же для дуэли
        .equ O_SELNAMES, 2024
        .equ O_CLSNAMES, 3136
        .equ O_TEXTS,    3296

        .equ NSEL, 45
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
        .equ S_KEYUP, 32
        .equ S_REPEAT, 33
        .equ S_MODS, 34
        .equ S_WINDOW, 35
        .equ S_SETSIZE, 36
        .equ S_RESIGN, 37
        .equ S_FLAGS, 38
        .equ S_BOUNDS, 39
        .equ S_MINSIZE, 40
        .equ S_STYLE, 41
        .equ S_ZOOMED, 42
        .equ S_SCREEN, 43
        .equ S_VISIBLE, 44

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
        .equ T_HELP, 9                  // 9..15
        .equ T_TDRAW, 16
        .equ T_TV, 17
        .equ T_TC, 18
        .equ T_TC1, 19
        .equ T_KVIEW, 20
        .equ T_HELPD, 21                // 21..27
        .equ T_REC, 28
        .equ T_MODE, 29                 // 29..32
        .equ T_SWITCH, 33
        .equ T_WILLTERM, 34
        .equ T_HOME, 35
        .equ T_FILE, 36
        .equ T_LSCORE, 37
        .equ T_RSCORE, 38
        .equ T_WINS, 39
        .equ T_WINL, 40                 // 41 — победил правый
        .equ T_KEYSL, 42                // 42..45
        .equ T_KEYSR, 46                // 46..49

        // геометрия окна
        .equ CELL, 28
        .equ OX, 32
        .equ OY, 32
        .equ GAP, 40                    // между полем и тем, что правее
        .equ WIN_H, 624
        .equ MIN_W, 300                 // меньше окно не сжать
        .equ MIN_H, 330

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

// open_rec(): открыть ~/.kaskad и прочитать рекорды
open_rec:
        sub     sp, sp, #32
        stp     x19, x30, [sp, #16]
        mov     w19, #-1                // нет файла — рекорд живёт до выхода
        mov     w0, #T_HOME
        bl      str_nth
        bl      _getenv
        cbz     x0, 1f
        bl      _chdir
        cbnz    w0, 1f
        mov     w0, #T_FILE
        bl      str_nth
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

// add_cell(w0 x, w1 y, w2 сторона): контур ячейки с плавными углами, как у Apple.
// Угол — 15 точек кривых Безье из таблицы squircle, остальные углы — он же,
// повёрнутый на 90°. Первые две точки лишние: контур начинается с третьей.
add_cell:
        stp     x19, x30, [sp, #-16]!
        sub     sp, sp, #960
        scvtf   d2, w2
        scvtf   d0, w0
        scvtf   d1, w1
        fmov    d5, #0.5
        fmadd   d0, d2, d5, d0          // центр
        fmadd   d1, d2, d5, d1
        mov     x9, sp
        mov     w10, #0                 // угол
1:      adrp    x11, squircle@PAGE
        add     x11, x11, squircle@PAGEOFF
        mov     w12, #15
2:      ldp     s3, s4, [x11], #8
        fcvt    d3, s3
        fcvt    d4, s4
        mov     w13, w10
3:      cbz     w13, 4f                 // поворот: (x, y) → (−y, x)
        fneg    d5, d4
        fmov    d4, d3
        fmov    d3, d5
        sub     w13, w13, #1
        b       3b
4:      fmadd   d3, d3, d2, d0
        fmadd   d4, d4, d2, d1
        stp     d3, d4, [x9], #16
        subs    w12, w12, #1
        b.ne    2b
        add     w10, w10, #1
        cmp     w10, #4
        b.lt    1b
        add     x19, sp, #48
        ldp     d0, d1, [x19, #-16]
        mov     x0, x21
        bl      _CGContextMoveToPoint
5:      ldp     d0, d1, [x19], #16
        ldp     d2, d3, [x19], #16
        ldp     d4, d5, [x19], #16
        mov     x0, x21
        bl      _CGContextAddCurveToPoint
        add     x9, sp, #960
        cmp     x19, x9
        b.lo    5b
        mov     x0, x21
        bl      _CGContextClosePath
        add     sp, sp, #960
        ldp     x19, x30, [sp], #16
        ret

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

imp_quit:                               // applicationWillTerminate:
        ENTER
        bl      commit_rec
        LEAVE

// panel_x() -> w0: x правой панели
panel_x:
        ldr     w9, [x28, #ST_W]
        mov     w10, #CELL
        mov     w11, #OX+GAP
        madd    w0, w9, w10, w11
        ldr     w9, [x28, #ST_MODE]
        cmp     w9, #M_DUEL             // в дуэли левее панели ещё одно поле
        add     w10, w0, #W*CELL+GAP
        csel    w0, w10, w0, eq
        ret

// board(w0 = x): стакан с рамкой, клетки из VIEW
board:
        stp     x19, x30, [sp, #-16]!
        mov     w19, w0
        mov     w0, #K_BORDER
        bl      rgb
        mov     x0, x21
        bl      _CGContextSetRGBStrokeColor
        ldr     w20, [x28, #ST_W]
        sub     w0, w19, #10
        mov     w1, #OY-10
        mov     w9, #CELL
        mov     w10, #20
        madd    w2, w20, w9, w10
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
        madd    w26, w24, w9, w19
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
        bl      add_cell
        mov     x0, x21
        bl      _CGContextFillPath
4:      add     w24, w24, #1
        cmp     w24, w20
        b.lt    2b
        add     w23, w23, #1
        cmp     w23, #H
        b.lt    1b
        ldp     x19, x30, [sp], #16
        ret

// preview(w0 = фигура, w1 x, w2 y, w3 = шаг клеток)
preview:
        stp     x19, x30, [sp, #-16]!
        mov     w19, w3
        mov     w26, w1
        mov     w27, w2
        add     w25, w0, #1
        add     x9, x28, #O_SHAPES
        add     x9, x9, w0, uxtw #3
        ldrh    w24, [x9]
        lsr     w12, w24, #4            // у палки верхняя строка пустая
        tst     w24, #0xF
        csel    w24, w24, w12, ne
        mov     w23, #0
1:      lsr     w9, w24, w23
        tbz     w9, #0, 2f
        mov     w0, w25
        bl      set_fill
        and     w9, w23, #3
        madd    w0, w9, w19, w26
        lsr     w9, w23, #2
        madd    w1, w9, w19, w27
        sub     w2, w19, #2
        bl      add_cell
        mov     x0, x21
        bl      _CGContextFillPath
2:      add     w23, w23, #1
        cmp     w23, #8
        b.lt    1b
        ldp     x19, x30, [sp], #16
        ret

// fit(x19 = вид) -> d0: во сколько раз растянуть рисунок, чтобы он поместился в
// окно; d1, d2 — размер вида, d3, d4 — рисунка. Кратно 1/56: клетка на экране
// Retina — целое число пикселей, поэтому все клетки одинаковы.
fit:
        stp     x20, x30, [sp, #-32]!
        mov     x0, x19
        SEL     x1, S_BOUNDS
        bl      _objc_msgSend
        stp     d2, d3, [sp, #16]
        bl      win_rect
        fmov    d4, d3
        fmov    d3, d2
        ldp     d1, d2, [sp, #16]
        fdiv    d0, d1, d3
        fdiv    d5, d2, d4
        fmin    d0, d0, d5
        mov     w9, #2*CELL
        scvtf   d5, w9
        fmul    d0, d0, d5
        frintm  d0, d0
        fdiv    d0, d0, d5
        ldp     x20, x30, [sp], #32
        ret

// drawRect: — нарисовать весь кадр
imp_draw:
        ENTER
        mov     x19, x0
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
        mov     w2, #16000
        mov     w3, #16000
        bl      irect
        bl      fill_rect
        sub     sp, sp, #16
        bl      fit                     // растянуть и поставить посередине
        str     d0, [sp]
        fmsub   d1, d3, d0, d1
        fmsub   d2, d4, d0, d2
        fmov    d5, #0.5
        fmul    d0, d1, d5
        fmul    d1, d2, d5
        frintm  d0, d0
        frintm  d1, d1
        mov     x0, x21
        bl      _CGContextTranslateCTM
        ldr     d0, [sp], #16
        fmov    d1, d0
        mov     x0, x21
        bl      _CGContextScaleCTM
        mov     x0, x21
        fmov    d0, #1.5
        bl      _CGContextSetLineWidth

        bl      build_view
        mov     w0, #OX
        bl      board
        ldr     w19, [x28, #ST_MODE]
        cmp     w19, #M_DUEL
        b.ne    1f
        bl      swap_player             // дуэль: поле правого игрока
        bl      build_view
        mov     w0, #OX+W*CELL+GAP
        bl      board
        bl      swap_player
1:      bl      panel_x
        mov     w20, w0                 // дальше w20 — x панели, w19 — режим

        add     x22, x28, #O_PANEL      // надписи и числа по таблице
        add     x9, x28, #O_PANEL2
        cmp     w19, #M_DUEL
        csel    x22, x9, x22, eq
2:      ldrb    w0, [x22], #4
        cbz     w0, 5f
        ldurb   w1, [x22, #-3]
        add     w1, w1, w20
        ldurb   w2, [x22, #-2]
        lsl     w2, w2, #1
        ldurb   w3, [x22, #-1]
        tbnz    w3, #7, 3f
        cmp     w0, #T_MODE             // название режима
        add     w9, w0, w19
        csel    w0, w9, w0, eq
        bl      label
        b       2b
3:      and     w3, w3, #0x7f
        cmp     w0, #ST_REC/4           // рекорд — свой у каждого режима
        add     w9, w0, w19
        csel    w0, w9, w0, eq
        ldr     w0, [x28, x0, lsl #2]
        bl      numtext
        b       2b

5:      mov     w0, #K_BORDER           // рамка «далее» (цвет линии заново:
        bl      rgb                     //  рисование текста его меняет)
        mov     x0, x21
        bl      _CGContextSetRGBStrokeColor
        mov     w9, #220
        mov     w10, #282
        cmp     w19, #M_DUEL
        csel    w22, w10, w9, eq        // w22 — y рамки
        mov     w0, w20
        mov     w1, w22
        mov     w2, #144
        mov     w3, #104
        bl      irect
        fmov    d4, #10.0
        bl      add_round
        mov     x0, x21
        bl      _CGContextStrokePath
        mov     w0, #T_NEXT
        add     w1, w20, #14
        add     w2, w22, #8
        mov     w3, #0
        bl      label
        ldr     w0, [x28, #ST_NEXT]
        add     w1, w20, #28
        add     w2, w22, #38
        mov     w3, #22
        cmp     w19, #M_DUEL
        b.lo    6f
        add     w1, w20, #10            // вдвоём — две фигуры помельче
        add     w2, w22, #46
        mov     w3, #15
        bl      preview
        ldr     w0, [x28, #ST_SAVE+ST_NEXT]
        add     w1, w20, #80
        add     w2, w22, #46
        mov     w3, #15
6:      bl      preview

        ldp     w9, w10, [x28, #ST_OVER]  // состояние
        cbz     w9, 7f
        mov     w0, #T_OVER
        cmp     w19, #M_DUEL
        b.ne    61f
        ldr     w9, [x28, #ST_LOSER]
        mov     w0, #T_WINL+1
        sub     w0, w0, w9
61:     mov     w3, #5
        mov     w22, #T_RESTART
        b       71f
7:      cbz     w10, 8f
        mov     w0, #T_PAUSE
        mov     w3, #6
        mov     w22, #T_SWITCH
71:     mov     w1, w20
        mov     w2, #400
        bl      label
        mov     w0, w22
        mov     w1, w20
        mov     w2, #424
        mov     w3, #0
        bl      label

8:      mov     w23, #0                 // подсказки
        mov     w22, #460
9:      add     w0, w23, #T_HELP
        mov     w25, #72
        cmp     w19, #M_DUEL
        b.lo    91f
        mov     w25, #102
        cmp     w23, #4
        b.ge    91f
        add     w0, w23, #T_KEYSR       // вдвоём: клавиши правого и левого
        add     w1, w20, #56
        mov     w2, w22
        mov     w3, #3
        bl      label
        add     w0, w23, #T_KEYSL
91:     mov     w1, w20
        mov     w2, w22
        mov     w3, #3
        bl      label
        add     w0, w23, #T_HELPD
        add     w1, w20, w25
        mov     w2, w22
        mov     w3, #3
        bl      label
        add     w22, w22, #22
        add     w23, w23, #1
        cmp     w23, #7
        b.lt    9b
        LEAVE

// event_action(x0 = NSEvent) -> w0: действие по таблице клавиш, 0 — нет такого
event_action:
        str     x30, [sp, #-16]!
        SEL     x1, S_KEYCODE
        bl      _objc_msgSend
        and     w11, w0, #0xFFFF
        mov     w0, #0
        add     x9, x28, #O_KEYTAB
1:      ldrb    w10, [x9], #2
        cmp     w10, #0xFF
        b.eq    2f
        cmp     w10, w11
        b.ne    1b
        ldurb   w0, [x9, #-1]
2:      ldr     x30, [sp], #16
        ret

// hold(w0 = действие, w1 = счётчик): отметить клавишу нажатой или (0) отпущенной.
// Системный повтор идёт только для последней клавиши, а вдвоём держат сразу
// несколько, поэтому повтор ← → ↓ ведёт сама игра.
hold:
        add     x9, x28, #O_HOLD
        mov     w10, #0
1:      ldrb    w11, [x9, w10, uxtw]
        cmp     w11, w0
        b.eq    2f
        add     w10, w10, #1
        cmp     w10, #6
        b.lt    1b
        ret
2:      add     x9, x28, #ST_HELD
        strb    w1, [x9, w10, uxtw]
        ret

// keyDown: — клавиши
imp_key:
        ENTER
        mov     x19, x0
        mov     x20, x2
        mov     x0, x2
        SEL     x1, S_REPEAT
        bl      _objc_msgSend
        tst     w0, #0xFF
        b.ne    99f
        mov     x0, x20
        bl      event_action
        mov     w24, w0
        cbz     w0, 99f
        cmp     w24, #'q'
        b.ne    1f
        ldr     x0, [x28, #O_APP]
        SEL     x1, S_TERMINATE
        mov     x2, #0
        bl      _objc_msgSend
        b       99f
1:      mov     x0, x20                 // с Cmd не играем: отпускание не придёт
        SEL     x1, S_MODS
        bl      _objc_msgSend
        tbnz    w0, #20, 99f
        ldr     w25, [x28, #ST_MODE]
        mov     w0, w24
        bl      key
        mov     w0, w24
        mov     w1, #12                 // повтор через 12 тиков (0,2 с)
        bl      hold
        ldr     w9, [x28, #ST_MODE]
        cmp     w9, w25
        b.eq    98f
        mov     x0, x19                 // сменился режим — другая ширина окна
        SEL     x1, S_WINDOW
        bl      _objc_msgSend
        mov     x20, x0
        SEL     x1, S_STYLE             // на весь экран или развёрнуто — не трогать
        bl      _objc_msgSend
        tbnz    w0, #14, 98f
        mov     x0, x20
        SEL     x1, S_ZOOMED
        bl      _objc_msgSend
        tst     w0, #0xFF
        b.ne    98f
        mov     x0, x20                 // увеличение прежнее, но не шире экрана
        SEL     x1, S_SCREEN
        bl      _objc_msgSend
        SEL     x1, S_VISIBLE
        bl      _objc_msgSend
        sub     sp, sp, #16
        str     d2, [sp]
        ldr     w9, [x28, #ST_W]        // увеличение считается для прежнего режима
        ldr     w10, [x28, #ST_MODE]
        stp     w9, w10, [sp, #8]
        mov     w11, #W
        mov     w12, #WTEAM
        cmp     w25, #M_TEAM
        csel    w11, w12, w11, eq
        str     w11, [x28, #ST_W]
        str     w25, [x28, #ST_MODE]
        bl      fit
        ldp     w9, w10, [sp, #8]
        str     w9, [x28, #ST_W]
        str     w10, [x28, #ST_MODE]
        str     d0, [sp, #8]
        bl      win_rect
        ldp     d4, d5, [sp], #16
        fmul    d0, d2, d5
        fmul    d1, d3, d5
        fcmp    d4, #0.0                // окно не на экране — ограничивать нечем
        fcsel   d4, d0, d4, eq
        fmin    d0, d0, d4
        mov     x0, x20
        SEL     x1, S_SETSIZE
        bl      _objc_msgSend
        mov     x0, x20
        SEL     x1, S_CENTER
        bl      _objc_msgSend
98:     bl      redraw
99:     LEAVE

// keyUp:
imp_keyup:
        ENTER
        mov     x0, x2
        bl      event_action
        mov     w1, #0
        bl      hold
        LEAVE

// applicationDidResignActive:, flagsChanged: — отпускание клавиш могло потеряться
imp_release:
        ENTER
        str     xzr, [x28, #ST_HELD]
        LEAVE

// win_rect() -> d0..d3: содержимое окна для текущего режима
win_rect:
        str     x30, [sp, #-16]!
        bl      panel_x
        add     w2, w0, #178
        mov     w0, #0
        mov     w1, #0
        mov     w3, #WIN_H
        ldr     x30, [sp], #16
        b       irect

// tick: — таймер 60 раз в секунду: повтор клавиш и шаг вниз, когда пора
imp_tick:
        ENTER
        mov     x19, x0
        mov     w24, #0                 // надо ли перерисовать
        mov     w23, #0
1:      add     x22, x28, #ST_HELD
        ldrb    w9, [x22, w23, uxtw]
        cbz     w9, 3f
        subs    w9, w9, #1
        b.ne    2f
        add     x9, x28, #O_HOLD
        ldrb    w0, [x9, w23, uxtw]
        bl      key
        mov     w24, #1
        mov     w9, #3                  // дальше каждые 3 тика
2:      strb    w9, [x22, w23, uxtw]
3:      add     w23, w23, #1
        cmp     w23, #6
        b.lt    1b
        bl      ticks
        orr     w24, w24, w0
        cbz     w24, 99f
        bl      redraw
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
        ADDM    S_KEYUP, imp_keyup, T_TV
        ADDM    S_RESIGN, imp_release, T_TV
        ADDM    S_FLAGS, imp_release, T_TV
        ADDM    S_FIRSTRESP, imp_yes, T_TC
        ADDM    S_FLIPPED, imp_yes, T_TC
        ADDM    S_LASTWIN, imp_yes, T_TC1
        mov     w0, #T_WILLTERM
        bl      str_nth
        bl      _sel_registerName
        mov     x20, x0
        mov     w0, #T_TV
        bl      str_nth
        mov     x3, x0
        mov     x0, x19
        mov     x1, x20
        adr     x2, imp_quit
        bl      _class_addMethod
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
        bl      open_rec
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
        bl      win_rect
        mov     x0, x19
        SEL     x1, S_INITWIN
        mov     x2, #15                 // заголовок, закрыть, свернуть, менять размер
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
        bl      win_rect
        mov     x0, x19
        SEL     x1, S_INITFRAME
        bl      _objc_msgSend
        mov     x22, x0

        mov     x0, x21
        SEL     x1, S_SETVIEW
        mov     x2, x22
        bl      _objc_msgSend
        mov     x0, x21
        SEL     x1, S_MINSIZE
        mov     w9, #MIN_W
        scvtf   d0, w9
        mov     w9, #MIN_H
        scvtf   d1, w9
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
        .section __TEXT,__const
        .p2align 2
squircle:                               // правый верхний угол; сторона = 1, центр = 0
        .float  0.156050, -0.500000, 0.156050, -0.500000, 0.156050, -0.500000
        .float  0.255089, -0.500000, 0.304608, -0.500000, 0.349265, -0.485263
        .float  0.357914, -0.483145, 0.357914, -0.483145, 0.357914, -0.483145
        .float  0.416115, -0.461962, 0.461961, -0.416115, 0.483145, -0.357914
        .float  0.500000, -0.304608, 0.500000, -0.255089, 0.500000, -0.156050
        .section __DATA,__data
        .p2align 4
data:   .space  1136                    // состояние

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
        .byte   123, 'a'|128, 124, 'd'|128, 125, 's'|128, 126, 'w'|128   // правый игрок
        .byte   36, ' '|128, 76, ' '|128, 49, ' '
        .byte   35, 'p', 12, 'q', 15, 'r', 0, 'a', 2, 'd', 1, 's', 13, 'w', 46, 'm'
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
        .org    O_HOLD
        .byte   'a', 'd', 's', 'a'|128, 'd'|128, 's'|128
        .org    O_PANEL                 // текст или поле/4, x, y/2, стиль (+128 — число)
        .byte   T_TITLE, 0, 12, 4,   T_MODE, 0, 25, 0
        .byte   T_SCORE, 0, 38, 0,   ST_SCORE/4, 0, 47, 128+1
        .byte   T_LEVEL, 0, 75, 0,   ST_LEVEL/4, 0, 84, 128+2
        .byte   T_LINES, 84, 75, 0,  ST_LINES/4, 84, 84, 128+2
        .byte   T_REC, 0, 169, 0,    ST_REC/4, 0, 178, 128+2
        .byte   0
        .org    O_PANEL2
        .byte   T_TITLE, 0, 12, 4,   T_MODE, 0, 25, 0
        .byte   T_LSCORE, 0, 38, 0,  ST_SCORE/4, 0, 46, 128+1
        .byte   T_LINES, 0, 64, 0,   ST_LINES/4, 0, 72, 128+2
        .byte   T_WINS, 84, 64, 0,   ST_WINS/4, 84, 72, 128+2
        .byte   T_RSCORE, 0, 89, 0,  (ST_SAVE+ST_SCORE)/4, 0, 97, 128+1
        .byte   T_LINES, 0, 115, 0,  (ST_SAVE+ST_LINES)/4, 0, 123, 128+2
        .byte   T_WINS, 84, 115, 0,  ST_WINS/4+1, 84, 123, 128+2
        .byte   0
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
        .asciz  "keyUp:"
        .asciz  "isARepeat"
        .asciz  "modifierFlags"
        .asciz  "window"
        .asciz  "setContentSize:"
        .asciz  "applicationDidResignActive:"
        .asciz  "flagsChanged:"
        .asciz  "bounds"
        .asciz  "setContentMinSize:"
        .asciz  "styleMask"
        .asciz  "isZoomed"
        .asciz  "screen"
        .asciz  "visibleFrame"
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
        .asciz  "← →  A D"                       // 9..15 клавиши
        .asciz  "↑  W"
        .asciz  "↓  S"
        .asciz  "пробел"
        .asciz  "P"
        .asciz  "Q"
        .asciz  "M"
        .asciz  "v@:{CGRect={CGPoint=dd}{CGSize=dd}}"  // 16
        .asciz  "v@:@"                          // 17
        .asciz  "c@:"                           // 18
        .asciz  "c@:@"                          // 19
        .asciz  "KView"                         // 20
        .asciz  "двигать"                       // 21..27 что делают
        .asciz  "вращать"
        .asciz  "вниз"
        .asciz  "сбросить"
        .asciz  "пауза"
        .asciz  "выход"
        .asciz  "режим"
        .asciz  "предыдущий рекорд"             // 28
        .asciz  "скорость растёт"               // 29
        .asciz  "скорость постоянная"           // 30
        .asciz  "двое: дуэль"                   // 31
        .asciz  "двое: вместе"                  // 32
        .asciz  "M — сменить режим"             // 33
        .asciz  "applicationWillTerminate:"     // 34
        .asciz  "HOME"                          // 35
        .asciz  ".kaskad"                       // 36
        .asciz  "левый: счёт"                   // 37
        .asciz  "правый: счёт"                  // 38
        .asciz  "победы"                        // 39
        .asciz  "победил левый"                 // 40
        .asciz  "победил правый"                // 41
        .asciz  "A D"                           // 42..45 левый игрок
        .asciz  "W"
        .asciz  "S"
        .asciz  "пробел"
        .asciz  "← →"                           // 46..49 правый игрок
        .asciz  "↑"
        .asciz  "↓"
        .asciz  "Enter"
