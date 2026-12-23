# «Каскад» для Windows: приложение с собственным окном.
# Ассемблер x86-64 (синтаксис Intel, GNU as), окно — Win32.
# Фигуры и рамки рисует GDI+ (со сглаживанием), текст — GDI.
#
# Сборка (на Mac с mingw-w64): ./build-win.sh  -> kaskad.exe
#
# Управление: ← → или A D — двигать, ↑ или W — вращать, ↓ или S — вниз,
#             пробел — сбросить, P — пауза, Q — выход, R — заново,
#             M — режим: скорость растёт, постоянная, дуэль, вместе.
# Вдвоём: левый игрок — A D W S и пробел, правый — стрелки и Enter.
#
# Логика игры та же, что в версиях для macOS, переписана под x86-64.
# r15 — база блока данных, r14 — контекст рисования (в WM_PAINT).
#
# Размеры в коде — для масштаба экрана 100 %. В пиксели их переводит sc:
# O_SCALE — размер клетки в пикселях, всегда целый, поэтому клетки одинаковы.
# Его подбирает fit под размер окна; рисунок стоит посередине окна.
# Соглашение Win64: аргументы rcx, rdx, r8, r9, затем стек;
# перед вызовом — 32 байта «теневого» места и выравнивание стека на 16.

        .intel_syntax noprefix

        .equ W, 10
        .equ H, 20
        .equ WTEAM, 16                  # ширина поля в режиме «вместе»
        .equ MAXCELLS, WTEAM*H

        # режимы
        .equ M_RISING, 0                # скорость растёт
        .equ M_STEADY, 1                # скорость постоянная
        .equ M_DUEL,   2                # двое, у каждого своё поле
        .equ M_TEAM,   3                # двое на одном широком поле
        .equ K_GARBAGE, 11              # клетка ряда, присланного соперником

        # состояние загруженного игрока и общее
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
        .equ ST_LAST,  48               # мс, GetTickCount64
        .equ ST_W,     56               # ширина поля
        .equ ST_PLAYER, 60              # чьи данные загружены: 0 левый, 1 правый
        .equ ST_REC,   64               # рекорд для каждого режима
        .equ ST_LOSER, 84
        .equ ST_WINS,  88               # победы левого и правого
        .equ ST_HELD,  96               # удерживаемые клавиши (Mac, Windows)
        .equ ST_BOARD, 112              # 0 = пусто, 1..7 = цвет
        .equ ST_VIEW,  432              # кадр для отрисовки
        .equ ST_SAVE,  752              # другой игрок: те же поля, что с 0
        .equ ST_BOARD2, 816             # и его поле

        .equ O_SHAPES,    1136
        .equ O_POINTS,    1192
        .equ O_KICKS,     1212
        .equ O_KEYTAB,    1220
        .equ O_RGB,       1256
        .equ O_STYLES,    1304
        .equ O_WEIGHTS,   1332
        .equ O_COLREF,    1344
        .equ O_GFX,       1408          # GDI+: холст текущего кадра
        .equ O_PATH,      1416          # контур, кисть
        .equ O_FILL,      1424
        .equ O_TOKEN,     1432
        .equ O_SCALE,     1440          # размер клетки в пикселях
        .equ O_DPI,       1444          # точек на дюйм у экрана с окном
        .equ O_FONTS,     1448
        .equ O_NUMBUF,    1504
        .equ O_HOLD,      1536          # клавиши с повтором
        .equ O_PANEL,     1544          # что писать на панели
        .equ O_PANEL2,    1588          # то же для дуэли
        .equ O_TEXTS,     1664

        .equ K_BG, 0
        .equ K_GHOST, 8
        .equ K_DOT, 9
        .equ K_BORDER, 10

        .equ T_TITLE, 1
        .equ T_SCORE, 2
        .equ T_LEVEL, 3
        .equ T_LINES, 4
        .equ T_NEXT, 5
        .equ T_OVER, 6
        .equ T_RESTART, 7
        .equ T_PAUSE, 8
        .equ T_HELP, 9                  # 9..15 клавиши
        .equ T_HELPD, 16                # 16..22 что делают
        .equ T_FACE_UI, 23
        .equ T_FACE_MONO, 24
        .equ T_CLASS, 25
        .equ T_REC, 26
        .equ T_MODE, 27                 # 27..30
        .equ T_SWITCH, 31
        .equ T_REGKEY, 32
        .equ T_REGVAL, 33
        .equ T_LSCORE, 34
        .equ T_RSCORE, 35
        .equ T_WINS, 36
        .equ T_WINL, 37                 # 38 — победил правый
        .equ T_KEYSL, 39                # 39..42
        .equ T_KEYSR, 43                # 43..46
        .equ T_USER32, 47

        .equ CELL, 28
        .equ OX, 32
        .equ OY, 32
        .equ GAP, 40                    # между полем и тем, что правее
        .equ WIN_H, 624
        .equ PANEL_W, 178               # от панели до правого края окна
        .equ WSTYLE, 0x00CF0000         # обычное окно: размер можно менять
        .equ MIN_W, 300                 # меньше окно не сжать
        .equ MIN_H, 360

        .text

# ================= логика игры =================
#
# Второй игрок: функции всегда работают с «загруженным» игроком, а данные
# другого лежат в ST_SAVE и ST_BOARD2. swap_player меняет их местами.
# В дуэли у каждого всё своё, в режиме «вместе» общие поле, счёт и уровень.

# cells(ecx фигура, edx поворот, r8d x, r9d y, r10d значение, r11 куда)
#   r11 = 0: проверка, eax = 1, если фигура упирается
collide:
        xor     r11d, r11d
cells:
        push    rbx
        lea     eax, [rdx+rcx*4]
        movzx   ecx, word ptr [r15+O_SHAPES+rax*2]
        xor     edx, edx
1:      bt      ecx, edx
        jnc     8f
        mov     eax, edx
        and     eax, 3
        add     eax, r8d                # столбец
        mov     ebx, edx
        shr     ebx, 2
        add     ebx, r9d                # строка
        cmp     eax, [r15+ST_W]         # беззнаково: ловит и x < 0
        jae     7f
        cmp     ebx, H
        jge     7f
        test    ebx, ebx
        js      8f                      # выше стакана — можно
        imul    ebx, [r15+ST_W]
        add     ebx, eax
        test    r11, r11
        jz      6f
        mov     [r11+rbx], r10b
        jmp     8f
6:      cmp     byte ptr [r15+ST_BOARD+rbx], 0
        jne     9f
8:      inc     edx
        cmp     edx, 16
        jl      1b
        xor     eax, eax
        pop     rbx
        ret
7:      test    r11, r11
        jnz     8b
9:      mov     eax, 1
        pop     rbx
        ret

cur:
        mov     ecx, [r15+ST_P]
        mov     edx, [r15+ST_R]
        mov     r8d, [r15+ST_X]
        mov     r9d, [r15+ST_Y]
        ret

rand7:
        mov     eax, [r15+ST_RNG]
        mov     edx, eax
        shl     edx, 13
        xor     eax, edx
        mov     edx, eax
        shr     edx, 17
        xor     eax, edx
        mov     edx, eax
        shl     edx, 5
        xor     eax, edx
        mov     [r15+ST_RNG], eax
        xor     edx, edx
        mov     ecx, 7
        div     ecx
        mov     eax, edx
        ret

set_last:
        sub     rsp, 40
        call    GetTickCount64
        mov     [r15+ST_LAST], rax
        add     rsp, 40
        ret

# swap4(rcx, rdx, r8d): обменять r8d слов по 4 байта
swap4:
        mov     eax, [rcx]
        mov     r9d, [rdx]
        mov     [rcx], r9d
        mov     [rdx], eax
        add     rcx, 4
        add     rdx, 4
        dec     r8d
        jnz     swap4
        ret

# swap_player(): загрузить другого игрока
swap_player:
        mov     r10d, [r15+ST_MODE]
        mov     rcx, r15
        lea     rdx, [r15+ST_SAVE]
        mov     r8d, 5                  # вместе: фигура и «далее»,
        cmp     r10d, M_DUEL            # дуэль: ещё счёт, линии, уровень, ГСЧ
        jne     1f
        mov     r8d, 9
1:      call    swap4
        lea     rcx, [r15+ST_LAST]
        lea     rdx, [r15+ST_SAVE+ST_LAST]
        mov     r8d, 2
        call    swap4
        cmp     r10d, M_DUEL
        jne     2f
        lea     rcx, [r15+ST_BOARD]
        lea     rdx, [r15+ST_BOARD2]
        mov     r8d, MAXCELLS/4
        call    swap4
2:      xor     dword ptr [r15+ST_PLAYER], 1
        ret

spawn:
        sub     rsp, 40
        mov     ecx, [r15+ST_NEXT]
        xor     edx, edx
        mov     r8d, 3
        xor     r9d, r9d
        cmp     dword ptr [r15+ST_W], W
        je      1f
        mov     eax, [r15+ST_PLAYER]    # вместе: у каждого своя половина
        lea     r8d, [rax*8+2]
1:      mov     [r15+ST_P], ecx
        mov     [r15+ST_R], edx
        mov     [r15+ST_X], r8d
        mov     [r15+ST_Y], r9d
        call    collide
        mov     [r15+ST_OVER], eax      # не влезла — конец игры
        call    rand7
        mov     [r15+ST_NEXT], eax
        add     rsp, 40
        ret

# try_move(ecx dповорот, edx dx, r8d dy) -> eax = 1, если получилось
try_move:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     ebx, [r15+ST_R]
        add     ebx, ecx
        and     ebx, 3
        mov     esi, [r15+ST_X]
        add     esi, edx
        mov     edi, [r15+ST_Y]
        add     edi, r8d
        mov     ecx, [r15+ST_P]
        mov     edx, ebx
        mov     r8d, esi
        mov     r9d, edi
        call    collide
        test    eax, eax
        jnz     1f
        mov     [r15+ST_R], ebx
        mov     [r15+ST_X], esi
        mov     [r15+ST_Y], edi
1:      xor     eax, 1
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

# rotate(): поворот со сдвигами от стенок 0, -1, +1, -2, +2
rotate:
        push    rbx
        push    rsi
        sub     rsp, 40
        lea     rbx, [r15+O_KICKS]
        mov     esi, 5
1:      movsx   edx, byte ptr [rbx]
        inc     rbx
        mov     ecx, 1
        xor     r8d, r8d
        call    try_move
        test    eax, eax
        jnz     2f
        dec     esi
        jnz     1b
2:      add     rsp, 40
        pop     rsi
        pop     rbx
        ret

# clear_lines() -> eax: убрать заполненные строки, начислить очки
clear_lines:
        push    rbx
        push    rsi
        push    rdi
        mov     r10d, [r15+ST_W]
        mov     ecx, H-1                # строка
        xor     esi, esi                # сколько убрано
        lea     rdi, [r15+ST_BOARD]
        lea     r9, [rdi+r10]
1:      test    ecx, ecx
        js      5f
        mov     eax, ecx
        imul    eax, r10d
        lea     rdx, [rdi+rax]
        mov     r8d, r10d
2:      cmp     byte ptr [rdx], 0
        je      4f                      # есть дыра
        inc     rdx
        dec     r8d
        jnz     2b
        inc     esi                     # полная: всё выше — на строку вниз
3:      dec     rdx
        cmp     rdx, r9
        jb      33f
        mov     r11, rdx
        sub     r11, r10
        mov     al, [r11]
        mov     [rdx], al
        jmp     3b
33:     mov     byte ptr [rdx], 0       # верхняя строка — пустая
        dec     rdx
        cmp     rdx, rdi
        jae     33b
        jmp     1b                      # ту же строку ещё раз
4:      dec     ecx
        jmp     1b
5:      test    esi, esi
        jz      9f
        mov     eax, [r15+ST_LINES]
        add     eax, esi
        mov     [r15+ST_LINES], eax
        mov     r8d, [r15+O_POINTS+rsi*4]
        imul    r8d, [r15+ST_LEVEL]
        add     [r15+ST_SCORE], r8d
        xor     edx, edx
        mov     r9d, 10
        div     r9d
        inc     eax
        cmp     dword ptr [r15+ST_MODE], M_STEADY
        jne     6f
        mov     eax, 1                  # без ускорения уровень всегда 1
6:      mov     [r15+ST_LEVEL], eax
9:      mov     eax, esi
        pop     rdi
        pop     rsi
        pop     rbx
        ret

# garbage(ecx = n): поднять поле на n рядов, снизу — серые ряды с дырой
garbage:
        mov     eax, [r15+ST_LAST]      # дыра — по часам: ГСЧ трогать нельзя,
        xor     edx, edx                # иначе разойдутся фигуры игроков
        mov     r8d, 10
        div     r8d
        lea     r9, [r15+ST_BOARD]
        lea     r10, [r15+ST_BOARD+W*H]
        imul    ecx, ecx, W
        add     rcx, r9
1:      cmp     rcx, r10
        jae     2f
        mov     al, [rcx]
        mov     [r9], al
        inc     rcx
        inc     r9
        jmp     1b
2:      xor     r8d, r8d                # столбец
3:      mov     eax, K_GARBAGE
        cmp     r8d, edx
        jne     4f
        xor     eax, eax
4:      mov     [r9], al
        inc     r9
        inc     r8d
        cmp     r8d, W
        jl      3b
        cmp     r9, r10
        jb      2b
        ret

# unstick(): если под фигурой изменилось поле — поднять её до свободного места
unstick:
        call    cur
        call    collide
        test    eax, eax
        jz      1f
        dec     dword ptr [r15+ST_Y]
        jmp     unstick
1:      ret

lock_piece:
        push    rbx
        sub     rsp, 32
        call    cur
        lea     r10d, [rcx+1]
        lea     r11, [r15+ST_BOARD]
        call    cells
        call    clear_lines
        mov     ebx, eax
        cmp     dword ptr [r15+ST_MODE], M_DUEL
        jb      2f
        call    swap_player             # последствия для другого игрока
        cmp     dword ptr [r15+ST_MODE], M_DUEL
        jne     1f
        mov     ecx, ebx                # дуэль: 2, 3, 4 линии → 1, 2, 3 ряда
        dec     ecx
        jle     1f
        call    garbage
1:      call    unstick
        call    swap_player
2:      call    spawn
        cmp     dword ptr [r15+ST_OVER], 0
        je      3f
        mov     eax, [r15+ST_PLAYER]    # проиграл тот, кому некуда ставить
        mov     [r15+ST_LOSER], eax
        xor     eax, 1
        inc     dword ptr [r15+ST_WINS+rax*4]
        call    commit_rec
3:      call    set_last
        add     rsp, 32
        pop     rbx
        ret

new_player:
        sub     rsp, 40
        mov     dword ptr [r15+ST_SCORE], 0
        mov     dword ptr [r15+ST_LINES], 0
        mov     dword ptr [r15+ST_LEVEL], 1
        call    rand7
        mov     [r15+ST_NEXT], eax
        call    spawn
        call    set_last
        add     rsp, 40
        ret

new_game:
        sub     rsp, 40
        lea     rax, [r15+ST_BOARD]     # поле, кадр, второй игрок, его поле
        mov     ecx, (ST_BOARD2+MAXCELLS-ST_BOARD)/8
1:      mov     qword ptr [rax], 0
        add     rax, 8
        dec     ecx
        jnz     1b
        mov     eax, W
        cmp     dword ptr [r15+ST_MODE], M_TEAM
        jne     2f
        mov     eax, WTEAM
2:      mov     [r15+ST_W], eax
        mov     dword ptr [r15+ST_PLAYER], 0
        mov     dword ptr [r15+ST_PAUSE], 0
        mov     qword ptr [r15+ST_HELD], 0
        mov     eax, [r15+ST_RNG]       # в дуэли фигуры у обоих одинаковые
        mov     [r15+ST_SAVE+ST_RNG], eax
        call    new_player
        cmp     dword ptr [r15+ST_MODE], M_DUEL
        jb      3f
        call    swap_player
        call    new_player
        call    swap_player
3:      add     rsp, 40
        ret

# Рекорды: по числу на режим в реестре, HKCU\Software\Kaskad (у дуэли — нет).
load_rec:
        sub     rsp, 72
        mov     ecx, T_REGVAL
        call    str_nth
        mov     r8, rax
        mov     ecx, T_REGKEY
        call    str_nth
        mov     rdx, rax
        mov     rcx, -0x7FFFFFFF        # HKEY_CURRENT_USER
        mov     r9d, 8                  # RRF_RT_REG_BINARY
        mov     qword ptr [rsp+32], 0
        lea     rax, [r15+ST_REC]
        mov     [rsp+40], rax
        lea     rax, [rsp+64]
        mov     dword ptr [rax], 16
        mov     [rsp+48], rax
        call    RegGetValueW
        add     rsp, 72
        ret

# commit_rec(): если счёт больше рекорда этого режима — записать
commit_rec:
        push    rbx
        sub     rsp, 48
        cmp     dword ptr [r15+ST_MODE], M_DUEL
        je      1f
        call    load_rec                # мог обновиться в другой копии игры
        mov     ebx, [r15+ST_MODE]
        mov     eax, [r15+ST_SCORE]
        cmp     eax, [r15+ST_REC+rbx*4]
        jbe     1f
        mov     [r15+ST_REC+rbx*4], eax
        mov     ecx, T_REGVAL
        call    str_nth
        mov     r8, rax
        mov     ecx, T_REGKEY
        call    str_nth
        mov     rdx, rax
        mov     rcx, -0x7FFFFFFF        # HKEY_CURRENT_USER
        mov     r9d, 3                  # REG_BINARY
        lea     rax, [r15+ST_REC]
        mov     [rsp+32], rax
        mov     qword ptr [rsp+40], 16
        call    RegSetKeyValueW
1:      add     rsp, 48
        pop     rbx
        ret

# switch_mode(): следующий режим и новая игра
switch_mode:
        sub     rsp, 40
        call    commit_rec
        mov     eax, [r15+ST_MODE]
        inc     eax
        and     eax, 3
        mov     [r15+ST_MODE], eax
        mov     qword ptr [r15+ST_WINS], 0
        call    new_game
        add     rsp, 40
        ret

# put_ghost(): тень — куда упадёт фигура; put_cur(): сама фигура
put_ghost:
        push    rbx
        mov     ebx, [r15+ST_Y]
1:      call    cur
        lea     r9d, [rbx+1]
        call    collide
        test    eax, eax
        jnz     2f
        inc     ebx
        jmp     1b
2:      call    cur
        mov     r9d, ebx
        mov     r10d, K_GHOST
        lea     r11, [r15+ST_VIEW]
        call    cells
        pop     rbx
        ret

put_cur:
        call    cur
        lea     r10d, [rcx+1]
        lea     r11, [r15+ST_VIEW]
        jmp     cells

# build_view(): VIEW = поле + тени + текущие фигуры
build_view:
        xor     eax, eax
1:      mov     rdx, [r15+ST_BOARD+rax*8]
        mov     [r15+ST_VIEW+rax*8], rdx
        inc     eax
        cmp     eax, MAXCELLS/8
        jl      1b
        cmp     dword ptr [r15+ST_OVER], 0
        jne     9f
        call    put_ghost
        cmp     dword ptr [r15+ST_MODE], M_TEAM
        jne     2f
        call    swap_player             # вместе: сначала обе тени
        call    put_ghost
        call    put_cur
        call    swap_player
2:      call    put_cur
9:      ret

# action(ecx = 'a' 'd' 'w' 's' ' '): ход загруженного игрока
action:
        push    rbx
        sub     rsp, 32
        mov     eax, ecx
        xor     ecx, ecx
        xor     r8d, r8d
        mov     edx, -1
        cmp     eax, 'a'
        je      1f
        mov     edx, 1
        cmp     eax, 'd'
        je      1f
        cmp     eax, 'w'
        jne     2f
        call    rotate
        jmp     9f
1:      call    try_move
        jmp     9f
2:      mov     ebx, 1                  # ↓: одна клетка, +1 очко
        cmp     eax, 's'
        je      3f
        cmp     eax, ' '                # пробел: до дна, +2 за клетку
        jne     9f
        mov     ebx, 2
3:      xor     ecx, ecx
        xor     edx, edx
        mov     r8d, 1
        call    try_move
        test    eax, eax
        jz      4f
        add     [r15+ST_SCORE], ebx
        cmp     ebx, 2
        je      3b
        call    set_last
        jmp     9f
4:      call    lock_piece
9:      add     rsp, 32
        pop     rbx
        ret

# key(ecx = действие): +128 — клавиша правого игрока (в одиночной игре не важно)
key:
        push    rbx
        sub     rsp, 32
        mov     ebx, ecx
        cmp     ebx, 'm'                # смена режима; в разгар игры — сначала пауза
        jne     2f
        mov     eax, [r15+ST_SCORE]
        or      eax, [r15+ST_SAVE+ST_SCORE]
        jz      1f
        mov     eax, [r15+ST_OVER]
        or      eax, [r15+ST_PAUSE]
        jnz     1f
        mov     ebx, 'p'
        jmp     2f
1:      call    switch_mode
        jmp     9f
2:      cmp     dword ptr [r15+ST_OVER], 0
        je      3f
        cmp     ebx, 'r'
        jne     9f
        call    new_game
        jmp     9f
3:      cmp     ebx, 'p'
        jne     4f
        xor     dword ptr [r15+ST_PAUSE], 1
        call    set_last
        jmp     9f
4:      cmp     dword ptr [r15+ST_PAUSE], 0
        jne     9f
        mov     ecx, ebx
        and     ecx, 0x7f
        cmp     dword ptr [r15+ST_MODE], M_DUEL
        jb      5f
        cmp     ebx, 128
        jb      5f
        call    swap_player
        mov     ecx, ebx
        and     ecx, 0x7f
        call    action
        call    swap_player
        jmp     9f
5:      call    action
9:      add     rsp, 32
        pop     rbx
        ret

# hold(ecx = действие, edx = счётчик): отметить клавишу нажатой или (0) отпущенной.
# Системный повтор идёт только для последней клавиши, а вдвоём держат сразу
# несколько, поэтому повтор ← → ↓ ведёт сама игра.
hold:
        xor     eax, eax
1:      cmp     cl, [r15+O_HOLD+rax]
        je      2f
        inc     eax
        cmp     eax, 6
        jl      1b
        ret
2:      mov     [r15+ST_HELD+rax], dl
        ret

# gravity() -> eax = 1, если фигура загруженного игрока сдвинулась
gravity:
        push    rbx
        sub     rsp, 32
        imul    eax, [r15+ST_LEVEL], 70 # шаг: 800 − 70·(уровень−1) мс, ≥ 100
        mov     ebx, 870
        sub     ebx, eax
        cmp     ebx, 100
        jge     1f
        mov     ebx, 100
1:      call    GetTickCount64
        sub     rax, [r15+ST_LAST]
        cmp     rax, rbx
        mov     eax, 0
        jl      9f
        xor     ecx, ecx
        xor     edx, edx
        mov     r8d, 1
        call    try_move
        test    eax, eax
        jnz     2f
        call    lock_piece
        jmp     3f
2:      call    set_last
3:      mov     eax, 1
9:      add     rsp, 32
        pop     rbx
        ret

# ticks() -> eax = 1, если надо перерисовать: ход времени для всех игроков
ticks:
        push    rbx
        sub     rsp, 32
        xor     ebx, ebx
        mov     eax, [r15+ST_OVER]
        or      eax, [r15+ST_PAUSE]
        jnz     9f
        call    gravity
        mov     ebx, eax
        cmp     dword ptr [r15+ST_OVER], 0
        jne     9f
        cmp     dword ptr [r15+ST_MODE], M_DUEL
        jb      9f
        call    swap_player
        call    gravity
        or      ebx, eax
        call    swap_player
9:      mov     eax, ebx
        add     rsp, 32
        pop     rbx
        ret

# ================= рисование (r14 — контекст в памяти) =================

# sc(eax) -> eax: размер для масштаба 100 % → пиксели; меняет только eax
sc:
        push    rcx
        push    rdx
        imul    eax, [r15+O_SCALE]
        add     eax, CELL/2
        xor     edx, edx
        mov     ecx, CELL
        div     ecx
        pop     rdx
        pop     rcx
        ret

# sc_rect(edx x, r8d y, r9d ширина, r10d высота): то же для прямоугольника.
# Округляются края, а не размеры: соседние части не расходятся.
sc_rect:
        lea     eax, [rdx+r9]
        call    sc
        mov     r9d, eax
        mov     eax, edx
        call    sc
        mov     edx, eax
        sub     r9d, eax
        lea     eax, [r8+r10]
        call    sc
        mov     r10d, eax
        mov     eax, r8d
        call    sc
        mov     r8d, eax
        sub     r10d, eax
        ret

# set_fill(ecx цвет): цвет кисти GDI+
set_fill:
        sub     rsp, 40
        mov     edx, [r15+O_COLREF+rcx*4]
        bswap   edx                     # 00BBGGRR → AARRGGBB
        shr     edx, 8
        or      edx, 0xFF000000
        mov     rcx, [r15+O_FILL]
        call    GdipSetSolidFillColor
        add     rsp, 40
        ret

# fill_rect(ecx цвет, edx x, r8d y, r9d ширина, r10d высота)
fill_rect:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 48
        call    sc_rect
        mov     ebx, edx
        mov     esi, r8d
        mov     edi, r9d
        mov     [rsp+40], r10
        call    set_fill
        mov     rcx, [r15+O_GFX]
        mov     rdx, [r15+O_FILL]
        mov     r8d, ebx
        mov     r9d, esi
        mov     [rsp+32], rdi
        call    GdipFillRectangleI
        add     rsp, 48
        pop     rdi
        pop     rsi
        pop     rbx
        ret

# round_px(ecx цвет, edx x, r8d y, r9d ширина, r10d высота, r11d диаметр угла),
# размеры — в пикселях
round_px:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     ebx, edx
        mov     esi, r8d
        mov     edi, r9d
        sub     edi, r11d               # правые и нижние углы: смещение
        add     edi, edx
        mov     r12d, r10d
        sub     r12d, r11d
        add     r12d, r8d
        mov     r13d, r11d
        call    set_fill
        mov     rcx, [r15+O_PATH]
        call    GdipResetPath
        mov     edx, ebx                # четыре дуги, прямые между ними GDI+
        mov     r8d, esi                # проводит сам
        mov     eax, 0x43340000         # 180.0
        call    corner
        mov     edx, edi
        mov     r8d, esi
        mov     eax, 0x43870000         # 270.0
        call    corner
        mov     edx, edi
        mov     r8d, r12d
        xor     eax, eax
        call    corner
        mov     edx, ebx
        mov     r8d, r12d
        mov     eax, 0x42B40000         # 90.0
        call    corner
        mov     rcx, [r15+O_GFX]
        mov     rdx, [r15+O_FILL]
        mov     r8, [r15+O_PATH]
        call    GdipFillPath
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

# cell_px(ecx цвет, edx x, r8d y, r9d сторона, в пикселях): ячейка с плавными
# углами, как у Apple. Угол — 15 точек кривых Безье из таблицы squircle, остальные
# углы — он же, повёрнутый на 90°. Первые две точки лишние: начинаем с третьей.
cell_px:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 512
        mov     ebx, edx
        mov     esi, r8d
        mov     edi, r9d
        call    set_fill
        mov     rcx, [r15+O_PATH]
        call    GdipResetPath
        cvtsi2ss xmm2, edi              # сторона и центр
        movss   xmm5, dword ptr [rip+half]
        mulss   xmm5, xmm2
        cvtsi2ss xmm0, ebx
        addss   xmm0, xmm5
        cvtsi2ss xmm1, esi
        addss   xmm1, xmm5
        lea     r9, [rsp+32]
        xor     r8d, r8d                # угол
1:      lea     r10, [rip+squircle]
        mov     r11d, 15
2:      movss   xmm3, dword ptr [r10]
        movss   xmm4, dword ptr [r10+4]
        add     r10, 8
        mov     ecx, r8d
3:      test    ecx, ecx                # поворот: (x, y) → (−y, x)
        jz      4f
        xorps   xmm5, xmm5
        subss   xmm5, xmm4
        movaps  xmm4, xmm3
        movaps  xmm3, xmm5
        dec     ecx
        jmp     3b
4:      mulss   xmm3, xmm2
        addss   xmm3, xmm0
        movss   dword ptr [r9], xmm3
        mulss   xmm4, xmm2
        addss   xmm4, xmm1
        movss   dword ptr [r9+4], xmm4
        add     r9, 8
        dec     r11d
        jnz     2b
        inc     r8d
        cmp     r8d, 4
        jl      1b
        mov     rcx, [r15+O_PATH]
        lea     rdx, [rsp+48]
        mov     r8d, 58                 # начало и 19 кривых
        call    GdipAddPathBeziers
        mov     rcx, [r15+O_GFX]
        mov     rdx, [r15+O_FILL]
        mov     r8, [r15+O_PATH]
        call    GdipFillPath
        add     rsp, 512
        pop     rdi
        pop     rsi
        pop     rbx
        ret

# corner(edx x, r8d y, eax начальный угол, r13d диаметр): четверть круга в контур
corner:
        sub     rsp, 72
        mov     rcx, [r15+O_PATH]
        mov     r9d, r13d
        mov     [rsp+32], r13
        mov     [rsp+40], rax
        mov     qword ptr [rsp+48], 0x42B40000   # 90.0
        call    GdipAddPathArcI
        add     rsp, 72
        ret

# frame(edx x, r8d y, r9d ширина, r10d высота): рамка со скруглением
frame:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        call    sc_rect
        mov     ebx, edx
        mov     esi, r8d
        mov     edi, r9d
        mov     r12d, r10d
        mov     eax, 20
        call    sc
        mov     r13d, eax
        mov     r11d, eax
        mov     ecx, K_BORDER
        call    round_px
        mov     eax, 1                  # середина — цветом фона
        call    sc
        test    eax, eax
        jnz     1f
        inc     eax                     # в маленьком окне — не тоньше пикселя
1:
        lea     edx, [rbx+rax]
        lea     r8d, [rsi+rax]
        add     eax, eax
        mov     r9d, edi
        sub     r9d, eax
        mov     r10d, r12d
        sub     r10d, eax
        mov     r11d, r13d
        sub     r11d, eax
        mov     ecx, K_BG
        call    round_px
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

# str_nth(ecx) -> rax: N-я строка UTF-16 блока texts (с 1)
str_nth:
        lea     rax, [r15+O_TEXTS]
1:      dec     ecx
        jz      2f
3:      add     rax, 2
        cmp     word ptr [rax-2], 0
        jne     3b
        jmp     1b
2:      ret

# text(rcx строка UTF-16, edx x, r8d y, r9d стиль)
text:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rbx, rcx
        mov     eax, edx
        call    sc
        mov     esi, eax
        mov     eax, r8d
        call    sc
        mov     edi, eax
        mov     r12d, r9d
        mov     rcx, [r15+O_GFX]        # GDI+ должен дорисовать то, что под текстом
        mov     edx, 1
        call    GdipFlush
        mov     rcx, r14
        mov     rdx, [r15+O_FONTS+r12*8]
        call    SelectObject
        movzx   eax, byte ptr [r15+O_STYLES+r12*4+3]
        mov     edx, [r15+O_COLREF+rax*4]
        mov     rcx, r14
        call    SetTextColor
        xor     eax, eax
1:      cmp     word ptr [rbx+rax*2], 0
        je      2f
        inc     eax
        jmp     1b
2:      mov     [rsp+32], rax
        mov     rcx, r14
        mov     edx, esi
        mov     r8d, edi
        mov     r9, rbx
        call    TextOutW
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

# label(ecx номер строки, edx x, r8d y, r9d стиль)
label:
        call    str_nth
        mov     rcx, rax
        jmp     text

# numtext(ecx число, edx x, r8d y, r9d стиль)
numtext:
        sub     rsp, 56
        mov     [rsp+32], edx
        mov     [rsp+36], r8d
        mov     [rsp+40], r9d
        mov     eax, ecx
        lea     r11, [r15+O_NUMBUF+30]
        mov     word ptr [r11], 0
        mov     ecx, 10
1:      xor     edx, edx
        div     ecx
        add     edx, '0'
        sub     r11, 2
        mov     [r11], dx
        test    eax, eax
        jnz     1b
        mov     rcx, r11
        mov     edx, [rsp+32]
        mov     r8d, [rsp+36]
        mov     r9d, [rsp+40]
        call    text
        add     rsp, 56
        ret

# panel_x() -> eax: x правой панели; меняет только eax
panel_x:
        imul    eax, [r15+ST_W], CELL
        add     eax, OX+GAP
        cmp     dword ptr [r15+ST_MODE], M_DUEL
        jne     1f
        add     eax, W*CELL+GAP         # в дуэли левее панели ещё одно поле
1:      ret

# board(ecx = x): стакан с рамкой, клетки из VIEW
board:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     ebx, ecx
        lea     edx, [rbx-10]
        mov     r8d, OY-10
        imul    r9d, [r15+ST_W], CELL
        add     r9d, 20
        mov     r10d, H*CELL+20
        call    frame

        lea     rsi, [r15+ST_VIEW]      # клетки
        xor     edi, edi
1:      xor     r12d, r12d
2:      movzx   r13d, byte ptr [rsi]
        inc     rsi
        imul    edx, r12d, CELL
        add     edx, ebx
        imul    r8d, edi, CELL
        add     r8d, OY
        test    r13d, r13d
        jnz     3f
        mov     ecx, K_DOT              # пустая клетка — точка
        add     edx, CELL/2-1
        add     r8d, CELL/2-1
        mov     r9d, 2
        mov     r10d, 2
        call    fill_rect
        jmp     4f
3:      mov     ecx, r13d               # блок или тень
        add     edx, 2
        add     r8d, 2
        mov     r9d, CELL-4
        mov     r10d, CELL-4
        call    sc_rect
        call    cell_px
4:      inc     r12d
        cmp     r12d, [r15+ST_W]
        jl      2b
        inc     edi
        cmp     edi, H
        jl      1b
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

# preview(ecx фигура, edx x, r8d y, r9d шаг клеток)
preview:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    rbp
        sub     rsp, 40
        mov     eax, edx                # считаем сразу в пикселях, чтобы
        call    sc                      # клетки и просветы были одинаковыми
        mov     esi, eax
        mov     eax, r8d
        call    sc
        mov     ebp, eax
        mov     eax, r9d
        call    sc
        mov     r13d, eax
        lea     r12d, [rcx+1]
        movzx   ebx, word ptr [r15+O_SHAPES+rcx*8]
        mov     ecx, ebx
        shr     ecx, 4
        test    ebx, 0xF
        cmovz   ebx, ecx                # у палки верхняя строка пустая
        xor     edi, edi
1:      bt      ebx, edi
        jnc     2f
        mov     edx, edi
        and     edx, 3
        imul    edx, r13d
        add     edx, esi
        mov     r8d, edi
        shr     r8d, 2
        imul    r8d, r13d
        add     r8d, ebp
        mov     ecx, r12d
        mov     eax, 2
        call    sc
        mov     r9d, r13d
        sub     r9d, eax
        call    cell_px
2:      inc     edi
        cmp     edi, 8
        jl      1b
        add     rsp, 40
        pop     rbp
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

# draw_all(): весь кадр в r14; ebx — режим, esi — x панели
draw_all:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     ebx, [r15+ST_MODE]
        call    panel_x
        mov     esi, eax

        call    build_view
        mov     ecx, OX
        call    board
        cmp     ebx, M_DUEL
        jne     1f
        call    swap_player             # дуэль: поле правого игрока
        call    build_view
        mov     ecx, OX+W*CELL+GAP
        call    board
        call    swap_player

1:      lea     rdi, [r15+O_PANEL]      # надписи и числа по таблице
        cmp     ebx, M_DUEL
        jne     2f
        lea     rdi, [r15+O_PANEL2]
2:      movzx   ecx, byte ptr [rdi]
        test    ecx, ecx
        jz      5f
        movzx   edx, byte ptr [rdi+1]
        add     edx, esi
        movzx   r8d, byte ptr [rdi+2]
        add     r8d, r8d
        movzx   r9d, byte ptr [rdi+3]
        add     rdi, 4
        cmp     r9d, 128
        jae     4f
        cmp     ecx, T_MODE             # название режима
        jne     3f
        add     ecx, ebx
3:      call    label
        jmp     2b
4:      and     r9d, 0x7f
        cmp     ecx, ST_REC/4           # рекорд — свой у каждого режима
        jne     41f
        add     ecx, ebx
41:     mov     ecx, [r15+rcx*4]
        call    numtext
        jmp     2b

5:      mov     edi, 220                # рамка «далее», edi — её y
        cmp     ebx, M_DUEL
        jne     51f
        mov     edi, 282
51:     mov     edx, esi
        mov     r8d, edi
        mov     r9d, 144
        mov     r10d, 104
        call    frame
        mov     ecx, T_NEXT
        lea     edx, [rsi+14]
        lea     r8d, [rdi+6]
        xor     r9d, r9d
        call    label
        mov     ecx, [r15+ST_NEXT]
        cmp     ebx, M_DUEL
        jae     52f
        lea     edx, [rsi+28]
        lea     r8d, [rdi+38]
        mov     r9d, 22
        jmp     6f
52:     lea     edx, [rsi+10]           # вдвоём — две фигуры помельче
        lea     r8d, [rdi+46]
        mov     r9d, 15
        call    preview
        mov     ecx, [r15+ST_SAVE+ST_NEXT]
        lea     edx, [rsi+80]
        lea     r8d, [rdi+46]
        mov     r9d, 15
6:      call    preview

        cmp     dword ptr [r15+ST_OVER], 0   # состояние
        je      7f
        mov     ecx, T_OVER
        cmp     ebx, M_DUEL
        jne     61f
        mov     ecx, T_WINL+1
        sub     ecx, [r15+ST_LOSER]
61:     mov     r9d, 5
        mov     edi, T_RESTART
        jmp     71f
7:      cmp     dword ptr [r15+ST_PAUSE], 0
        je      8f
        mov     ecx, T_PAUSE
        mov     r9d, 6
        mov     edi, T_SWITCH
71:     mov     edx, esi
        mov     r8d, 400
        call    label
        mov     ecx, edi
        mov     edx, esi
        mov     r8d, 424
        xor     r9d, r9d
        call    label

8:      xor     edi, edi                # подсказки
        mov     r12d, 458
9:      lea     ecx, [rdi+T_HELP]
        mov     r13d, 72
        cmp     ebx, M_DUEL
        jb      91f
        mov     r13d, 102
        cmp     edi, 4
        jae     91f
        lea     ecx, [rdi+T_KEYSR]      # вдвоём: клавиши правого и левого
        lea     edx, [rsi+56]
        mov     r8d, r12d
        mov     r9d, 3
        call    label
        lea     ecx, [rdi+T_KEYSL]
91:     mov     edx, esi
        mov     r8d, r12d
        mov     r9d, 3
        call    label
        lea     ecx, [rdi+T_HELPD]
        lea     edx, [rsi+r13]
        mov     r8d, r12d
        mov     r9d, 3
        call    label
        add     r12d, 22
        inc     edi
        cmp     edi, 7
        jl      9b

        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

# frame_size(rbx окно) -> eax, edx: сколько добавляют к окну рамка и заголовок
frame_size:
        sub     rsp, 72
        mov     rcx, rbx
        lea     rdx, [rsp+32]
        call    GetWindowRect
        mov     rcx, rbx
        lea     rdx, [rsp+48]
        call    GetClientRect
        mov     eax, [rsp+40]
        sub     eax, [rsp+32]
        sub     eax, [rsp+56]
        mov     edx, [rsp+44]
        sub     edx, [rsp+36]
        sub     edx, [rsp+60]
        add     rsp, 72
        ret

# work_area(rbx окно, rdx MONITORINFO, 40 байт): экран, на котором окно
work_area:
        push    rsi
        sub     rsp, 32
        mov     rsi, rdx
        mov     dword ptr [rsi], 40
        mov     rcx, rbx
        mov     edx, 2                  # MONITOR_DEFAULTTONEAREST
        call    MonitorFromWindow
        mov     rcx, rax
        mov     rdx, rsi
        call    GetMonitorInfoW
        add     rsp, 32
        pop     rsi
        ret

# fit_screen(esi клетка, rbx окно) -> eax: она же, но чтобы окно не было выше экрана
fit_screen:
        sub     rsp, 88
        lea     rdx, [rsp+40]
        call    work_area
        call    frame_size
        mov     eax, [rsp+40+32]        # rcWork: низ − верх
        sub     eax, [rsp+40+24]
        sub     eax, edx
        imul    eax, eax, CELL
        xor     edx, edx
        mov     ecx, WIN_H
        div     ecx
        cmp     eax, esi
        jbe     1f
        mov     eax, esi
1:      add     rsp, 88
        ret

# fit(edx ширина, r8d высота) -> eax: наибольшая клетка, с которой рисунок
# помещается в окно, 0 — никакая; шрифты под неё
fit:
        sub     rsp, 40
        imul    r9d, r8d, CELL          # + CELL/2−1: обратное округлению в sc
        add     r9d, CELL/2-1
        imul    r8d, edx, CELL
        add     r8d, CELL/2-1
        call    panel_x
        lea     ecx, [rax+PANEL_W]
        mov     eax, r8d
        xor     edx, edx
        div     ecx
        mov     r8d, eax
        mov     eax, r9d
        xor     edx, edx
        mov     ecx, WIN_H
        div     ecx
        cmp     eax, r8d
        jbe     1f
        mov     eax, r8d
1:      test    eax, eax
        jz      2f
        call    set_cell
2:      add     rsp, 40
        ret

# set_cell(eax клетка) -> eax: запомнить размер клетки, сделать под него шрифты
set_cell:
        push    rsi
        push    rdi
        sub     rsp, 120
        cmp     eax, [r15+O_SCALE]
        je      9f
        mov     [r15+O_SCALE], eax

        xor     edi, edi                # шрифты для 7 стилей текста
2:      mov     rcx, [r15+O_FONTS+rdi*8]
        call    DeleteObject            # от прежнего размера, вначале 0
        lea     rsi, [r15+O_STYLES+rdi*4]
        movzx   eax, byte ptr [rsi+1]
        mov     eax, [r15+O_WEIGHTS+rax*4]
        mov     [rsp+32], rax           # насыщенность
        xor     eax, eax
        mov     [rsp+40], rax
        mov     [rsp+48], rax
        mov     [rsp+56], rax
        mov     qword ptr [rsp+64], 1   # DEFAULT_CHARSET
        mov     [rsp+72], rax
        mov     [rsp+80], rax
        mov     qword ptr [rsp+88], 5   # CLEARTYPE_QUALITY
        mov     [rsp+96], rax
        mov     ecx, T_FACE_UI
        cmp     byte ptr [rsi+2], 0
        je      3f
        mov     ecx, T_FACE_MONO
3:      call    str_nth
        mov     [rsp+104], rax          # гарнитура
        movzx   eax, byte ptr [rsi]
        call    sc
        mov     ecx, eax
        neg     ecx                     # высота символа в пикселях
        xor     edx, edx
        xor     r8d, r8d
        xor     r9d, r9d
        call    CreateFontW
        mov     [r15+O_FONTS+rdi*8], rax
        inc     edi
        cmp     edi, 7
        jl      2b
9:      mov     eax, [r15+O_SCALE]
        add     rsp, 120
        pop     rdi
        pop     rsi
        ret

# resize(rbx окно, esi флаги SetWindowPos): размер окна под режим и клетку.
# 0x14 — ещё и придвинуть, чтобы окно было на экране целиком, 0x16 — не двигать.
resize:
        sub     rsp, 136
        lea     rdx, [rsp+64]
        call    work_area
        mov     rcx, rbx
        lea     rdx, [rsp+104]
        call    GetWindowRect
        call    frame_size
        mov     ecx, eax
        call    panel_x
        add     eax, PANEL_W
        call    sc
        add     eax, ecx                # ширина
        mov     r10d, eax
        mov     eax, WIN_H
        call    sc
        add     eax, edx                # высота
        mov     r11d, eax
        lea     rcx, [rsp+64+20]        # по x, потом по y
        lea     rdx, [rsp+104]
        call    place
        mov     r8d, eax
        mov     [rsp+32], r10
        mov     r10d, r11d
        add     rcx, 4
        add     rdx, 4
        call    place
        mov     r9d, eax
        mov     [rsp+40], r10
        mov     [rsp+48], rsi
        mov     rcx, rbx
        xor     edx, edx
        call    SetWindowPos
        add     rsp, 136
        ret

# place(r10d размер, rcx → край экрана, rdx → край окна) -> eax: где начать, чтобы
# поместиться; r10d — размер не больше экрана. Второй край экрана — через 8 байт.
place:
        mov     eax, [rcx+8]
        sub     eax, [rcx]
        cmp     r10d, eax
        cmovg   r10d, eax
        mov     eax, [rcx+8]
        sub     eax, r10d
        cmp     eax, [rdx]
        cmovg   eax, [rdx]
        cmp     eax, [rcx]
        cmovl   eax, [rcx]
        ret

# ================= оконная процедура =================

WndProc:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 256                # аргументы, PAINTSTRUCT (+80), BITMAPINFO (+160)
        lea     r15, [rip+data]
        mov     rbx, rcx
        cmp     edx, 0x000F             # WM_PAINT
        je      wm_paint
        cmp     edx, 0x0100             # WM_KEYDOWN
        je      wm_key
        cmp     edx, 0x0101             # WM_KEYUP
        je      wm_keyup
        cmp     edx, 0x0008             # WM_KILLFOCUS: отпускание не придёт
        je      wm_release
        cmp     edx, 0x0113             # WM_TIMER
        je      wm_timer
        cmp     edx, 0x0014             # WM_ERASEBKGND: фон рисуем сами
        je      wm_erase
        cmp     edx, 0x0002             # WM_DESTROY
        je      wm_destroy
        cmp     edx, 0x02E0             # WM_DPICHANGED: другой масштаб экрана
        je      wm_dpi
        cmp     edx, 0x0024             # WM_GETMINMAXINFO
        je      wm_minmax
        call    DefWindowProcW
        jmp     done

wm_minmax:
        mov     dword ptr [r9+24], MIN_W
        mov     dword ptr [r9+28], MIN_H
        jmp     done0

wm_dpi:
        movzx   ecx, r8w                # клетка меняется во столько же раз
        mov     eax, [r15+O_SCALE]
        mul     ecx
        mov     r10d, [r15+O_DPI]
        mov     [r15+O_DPI], ecx
        mov     ecx, r10d
        shr     ecx, 1
        add     eax, ecx
        xor     edx, edx
        div     r10d
        mov     esi, eax
        mov     rcx, rbx                # сначала место, которое предлагает Windows
        xor     edx, edx
        mov     r8d, [r9]
        mov     eax, [r9+8]
        sub     eax, r8d
        mov     [rsp+32], rax
        mov     eax, [r9+12]
        sub     eax, [r9+4]
        mov     [rsp+40], rax
        mov     qword ptr [rsp+48], 0x14
        mov     r9d, [r9+4]
        call    SetWindowPos
        mov     rcx, rbx
        call    IsZoomed
        test    eax, eax
        jnz     invalidate
        call    fit_screen
        call    set_cell
        mov     esi, 0x16
        call    resize
        jmp     invalidate

wm_erase:
        mov     eax, 1
        jmp     done

wm_destroy:
        call    commit_rec
        xor     ecx, ecx
        call    PostQuitMessage
        jmp     done0

wm_paint:                               # рисуем в памяти, потом копируем
        mov     rcx, rbx
        lea     rdx, [rsp+80]
        call    BeginPaint
        mov     r12, rax
        mov     rcx, rbx
        lea     rdx, [rsp+224]
        call    GetClientRect
        mov     edi, [rsp+232]          # ширина и высота окна внутри
        mov     r8d, [rsp+236]
        mov     [rsp+72], r8
        mov     edx, edi
        call    fit
        test    eax, eax
        jz      9f                      # свёрнуто: рисовать негде
        call    panel_x
        add     eax, PANEL_W
        call    sc
        mov     [rsp+208], eax          # ширина и высота рисунка
        mov     ecx, edi
        sub     ecx, eax
        shr     ecx, 1
        mov     [rsp+216], ecx          # поля слева и сверху
        mov     eax, WIN_H
        call    sc
        mov     [rsp+212], eax
        mov     ecx, [rsp+72]
        sub     ecx, eax
        shr     ecx, 1
        mov     [rsp+220], ecx
        mov     rcx, r12
        call    CreateCompatibleDC
        mov     r14, rax
        mov     dword ptr [rsp+160], 40          # картинка с доступом к пикселям:
        mov     [rsp+164], edi                   # GDI+ пишет прямо в память, через
        mov     eax, [rsp+72]                    # контекст GDI было бы в разы медленнее
        neg     eax                              # строки сверху вниз
        mov     [rsp+168], eax
        mov     dword ptr [rsp+172], 0x200001    # 1 плоскость, 32 бита
        mov     qword ptr [rsp+176], 0
        mov     qword ptr [rsp+184], 0
        mov     qword ptr [rsp+192], 0
        mov     rcx, r14
        lea     rdx, [rsp+160]
        xor     r8d, r8d
        lea     r9, [rsp+200]                    # сюда — адрес пикселей
        mov     qword ptr [rsp+32], 0
        mov     qword ptr [rsp+40], 0
        call    CreateDIBSection
        mov     r13, rax
        mov     rcx, r14
        mov     rdx, r13
        call    SelectObject
        mov     rsi, rax
        mov     rcx, r14
        mov     edx, 1                  # TRANSPARENT
        call    SetBkMode
        mov     r8, rdi                 # фон на всё окно
        mov     rdi, [rsp+200]
        mov     eax, [r15+O_COLREF+K_BG*4]
        bswap   eax
        shr     eax, 8
        mov     ecx, [rsp+72]
        imul    ecx, r8d
        rep stosd
        mov     rdi, r8
        mov     rcx, r14                # поля: для текста — начало координат,
        mov     edx, [rsp+216]          # для GDI+ — картинка внутри картинки
        mov     r8d, [rsp+220]
        xor     r9d, r9d
        call    SetViewportOrgEx
        mov     eax, [rsp+220]
        imul    eax, edi
        add     eax, [rsp+216]
        shl     rax, 2
        add     rax, [rsp+200]
        mov     [rsp+32], rax
        mov     ecx, [rsp+208]
        mov     edx, [rsp+212]
        lea     r8d, [rdi*4]            # байтов в строке
        mov     r9d, 0x22009            # PixelFormat32bppRGB
        lea     rax, [rsp+152]
        mov     [rsp+40], rax
        call    GdipCreateBitmapFromScan0
        mov     rcx, [rsp+152]
        lea     rdx, [r15+O_GFX]
        call    GdipGetImageGraphicsContext
        mov     rcx, [r15+O_GFX]
        mov     edx, 4                  # SmoothingModeAntiAlias
        call    GdipSetSmoothingMode
        mov     rcx, [r15+O_GFX]
        mov     edx, 4                  # PixelOffsetModeHalf: целые числа — края пикселей
        call    GdipSetPixelOffsetMode
        call    draw_all
        mov     rcx, [r15+O_GFX]
        call    GdipDeleteGraphics
        mov     rcx, [rsp+152]
        call    GdipDisposeImage
        mov     rcx, r12
        xor     edx, edx
        xor     r8d, r8d
        mov     r9d, edi
        mov     rax, [rsp+72]
        mov     [rsp+32], rax
        mov     [rsp+40], r14
        mov     eax, [rsp+216]          # начало координат сдвинуто
        neg     eax
        mov     [rsp+48], rax
        mov     eax, [rsp+220]
        neg     eax
        mov     [rsp+56], rax
        mov     qword ptr [rsp+64], 0x00CC0020   # SRCCOPY
        call    BitBlt
        mov     rcx, r14
        mov     rdx, rsi
        call    SelectObject
        mov     rcx, r13
        call    DeleteObject
        mov     rcx, r14
        call    DeleteDC
9:      mov     rcx, rbx
        lea     rdx, [rsp+80]
        call    EndPaint
        jmp     done0

wm_release:
        mov     qword ptr [r15+ST_HELD], 0
        jmp     done0

wm_keyup:
        call    find_key
        mov     ecx, eax
        xor     edx, edx
        call    hold
        jmp     done0

wm_key:
        bt      r9d, 30                 # системный повтор: у игры свой
        jc      done0
        call    find_key
        mov     esi, eax
        test    eax, eax
        jz      done0
        cmp     esi, 'q'
        jne     1f
        mov     rcx, rbx
        call    DestroyWindow
        jmp     done0
1:      mov     edi, [r15+ST_MODE]
        mov     ecx, esi
        call    key
        mov     ecx, esi
        mov     edx, 12                 # повтор через 12 тиков (0,2 с)
        call    hold
        cmp     edi, [r15+ST_MODE]
        je      invalidate
        mov     rcx, rbx                # сменился режим — другая ширина окна
        call    IsZoomed
        test    eax, eax
        jnz     invalidate
        mov     esi, 0x14
        call    resize
        jmp     invalidate

wm_timer:                               # 60 раз в секунду: повтор клавиш и шаг вниз
        xor     edi, edi                # надо ли перерисовать
        xor     esi, esi
1:      movzx   eax, byte ptr [r15+ST_HELD+rsi]
        test    eax, eax
        jz      3f
        dec     eax
        jnz     2f
        movzx   ecx, byte ptr [r15+O_HOLD+rsi]
        call    key
        mov     edi, 1
        mov     eax, 3                  # дальше каждые 3 тика
2:      mov     [r15+ST_HELD+rsi], al
3:      inc     esi
        cmp     esi, 6
        jl      1b
        call    ticks
        or      edi, eax
        jz      done0

invalidate:
        mov     rcx, rbx
        xor     edx, edx
        xor     r8d, r8d
        call    InvalidateRect
done0:  xor     eax, eax
done:   add     rsp, 256
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

# find_key(r8d = код виртуальной клавиши) -> eax: действие, 0 — нет такого
find_key:
        lea     rcx, [r15+O_KEYTAB]
1:      movzx   edx, byte ptr [rcx]
        xor     eax, eax
        cmp     edx, 0xFF
        je      2f
        add     rcx, 2
        cmp     edx, r8d
        jne     1b
        movzx   eax, byte ptr [rcx-1]
2:      ret

# ================= запуск =================

        .globl  start
start:
        sub     rsp, 264                # аргументы, WNDCLASSEXW (+112), MSG (+192)
        lea     r15, [rip+data]

        xor     ebx, ebx                # цвета
1:      lea     rax, [rbx+rbx*2]
        movzx   ecx, byte ptr [r15+O_RGB+rax]
        movzx   edx, byte ptr [r15+O_RGB+rax+1]
        shl     edx, 8
        or      ecx, edx
        movzx   edx, byte ptr [r15+O_RGB+rax+2]
        shl     edx, 16
        or      ecx, edx
        mov     [r15+O_COLREF+rbx*4], ecx
        inc     ebx
        cmp     ebx, 16
        jl      1b
        lea     rcx, [r15+O_TOKEN]      # GDI+: кисть и контур на всё время игры
        lea     rdx, [rsp+112]
        mov     qword ptr [rdx], 1      # GdiplusStartupInput: версия
        mov     qword ptr [rdx+8], 0
        mov     qword ptr [rdx+16], 0
        xor     r8d, r8d
        call    GdiplusStartup
        xor     ecx, ecx
        lea     rdx, [r15+O_FILL]
        call    GdipCreateSolidFill
        xor     ecx, ecx
        lea     rdx, [r15+O_PATH]
        call    GdipCreatePath

        call    GetTickCount64          # игра
        or      eax, 1
        mov     [r15+ST_RNG], eax
        call    load_rec
        call    new_game

        xor     ecx, ecx                # класс окна
        call    GetModuleHandleW
        mov     r12, rax
        lea     rdi, [rsp+112]
        xor     eax, eax
        mov     ecx, 10
        rep stosq
        mov     dword ptr [rsp+112], 80          # cbSize
        mov     dword ptr [rsp+116], 3           # CS_HREDRAW | CS_VREDRAW
        lea     rax, [rip+WndProc]
        mov     [rsp+120], rax
        mov     [rsp+136], r12                   # hInstance
        xor     ecx, ecx
        mov     edx, 32512                       # IDI_APPLICATION
        call    LoadIconW
        mov     [rsp+144], rax
        mov     [rsp+184], rax
        xor     ecx, ecx
        mov     edx, 32512                       # IDC_ARROW
        call    LoadCursorW
        mov     [rsp+152], rax
        mov     ecx, T_CLASS
        call    str_nth
        mov     [rsp+176], rax                   # lpszClassName
        lea     rcx, [rsp+112]
        call    RegisterClassExW

        mov     ecx, T_TITLE            # окно, пока скрытое
        call    str_nth
        mov     r8, rax
        mov     ecx, T_CLASS
        call    str_nth
        mov     rdx, rax
        xor     ecx, ecx
        mov     r9d, WSTYLE
        mov     dword ptr [rsp+32], 0x80000000   # CW_USEDEFAULT
        mov     dword ptr [rsp+40], 0x80000000
        mov     qword ptr [rsp+48], 400          # настоящий размер — ниже
        mov     qword ptr [rsp+56], 400
        mov     qword ptr [rsp+64], 0
        mov     qword ptr [rsp+72], 0
        mov     [rsp+80], r12
        mov     qword ptr [rsp+88], 0
        call    CreateWindowExW
        mov     rbx, rax

        mov     ecx, T_USER32           # масштаб экрана, где окно
        call    str_nth
        mov     rcx, rax
        call    GetModuleHandleW
        mov     rcx, rax
        lea     rdx, [rip+dpi_name]
        call    GetProcAddress          # есть с Windows 10
        test    rax, rax
        jz      2f
        mov     rcx, rbx
        call    rax
        mov     ecx, eax
        jmp     3f
2:      xor     ecx, ecx                # раньше — общий для всех экранов
        call    GetDC
        mov     rsi, rax
        mov     rcx, rax
        mov     edx, 88                 # LOGPIXELSX
        call    GetDeviceCaps
        mov     edi, eax
        xor     ecx, ecx
        mov     rdx, rsi
        call    ReleaseDC
        mov     ecx, edi
3:      mov     [r15+O_DPI], ecx
        imul    eax, ecx, CELL
        xor     edx, edx
        mov     ecx, 96
        div     ecx
        mov     esi, eax
        call    fit_screen
        call    set_cell
        mov     esi, 0x16
        call    resize
        lea     rdx, [rsp+112]          # поставить посередине экрана
        call    work_area
        mov     rcx, rbx
        lea     rdx, [rsp+160]
        call    GetWindowRect
        mov     r8d, [rsp+112+20]       # (лево + право − ширина) / 2
        add     r8d, [rsp+112+28]
        add     r8d, [rsp+160]
        sub     r8d, [rsp+168]
        sar     r8d, 1
        mov     r9d, [rsp+112+24]
        add     r9d, [rsp+112+32]
        add     r9d, [rsp+164]
        sub     r9d, [rsp+172]
        sar     r9d, 1
        mov     rcx, rbx
        xor     edx, edx
        mov     qword ptr [rsp+48], 0x15   # размер не менять
        call    SetWindowPos
        mov     rcx, rbx
        mov     edx, 10                 # SW_SHOWDEFAULT
        call    ShowWindow

        mov     rcx, rbx                # таймер 60 Гц
        mov     edx, 1
        mov     r8d, 16
        xor     r9d, r9d
        call    SetTimer

4:      lea     rcx, [rsp+192]          # цикл сообщений
        xor     edx, edx
        xor     r8d, r8d
        xor     r9d, r9d
        call    GetMessageW
        test    eax, eax
        jle     5f
        lea     rcx, [rsp+192]
        call    TranslateMessage
        lea     rcx, [rsp+192]
        call    DispatchMessageW
        jmp     4b
5:      xor     ecx, ecx
        call    ExitProcess

# ================= данные =================
        .data
        .p2align 4
data:   .space  1136

        .org    O_SHAPES
        .short 0x00f0, 0x4444, 0x0f00, 0x2222
        .short 0x0066, 0x0066, 0x0066, 0x0066
        .short 0x0072, 0x0262, 0x0270, 0x0232
        .short 0x0036, 0x0462, 0x0360, 0x0231
        .short 0x0063, 0x0264, 0x0630, 0x0132
        .short 0x0071, 0x0226, 0x0470, 0x0322
        .short 0x0074, 0x0622, 0x0170, 0x0223
        .org    O_POINTS
        .long   0, 100, 300, 500, 800
        .org    O_KICKS
        .byte   0, -1, 1, -2, 2
        .org    O_KEYTAB                # виртуальная клавиша → действие
        .byte   0x25, 'a'+128, 0x27, 'd'+128, 0x28, 's'+128, 0x26, 'w'+128, 0x0D, ' '+128
        .byte   0x41, 'a', 0x44, 'd', 0x53, 's', 0x57, 'w', 0x20, ' '
        .byte   0x50, 'p', 0x51, 'q', 0x52, 'r', 0x4D, 'm'
        .byte   0xFF
        .org    O_RGB
        .byte   27, 29, 35              # 0 фон
        .byte   124, 196, 216           # 1..7 фигуры
        .byte   230, 200, 122
        .byte   196, 154, 224
        .byte   156, 207, 138
        .byte   232, 138, 138
        .byte   138, 164, 232
        .byte   232, 168, 122
        .byte   44, 48, 58              # 8 тень
        .byte   52, 57, 68              # 9 точка
        .byte   58, 63, 75              # 10 рамки
        .byte   107, 114, 128           # 11 подписи
        .byte   229, 231, 235           # 12 яркий текст
        .byte   88, 94, 110             # 13 подсказки
        .byte   232, 138, 138           # 14 красный
        .byte   230, 200, 122           # 15 жёлтый
        .org    O_STYLES                # размер, насыщенность, моно?, цвет
        .byte   14, 0, 0, 11
        .byte   30, 1, 1, 12
        .byte   20, 1, 1, 12
        .byte   13, 0, 0, 13
        .byte   22, 2, 0, 12
        .byte   16, 2, 0, 14
        .byte   16, 2, 0, 15
        .org    O_WEIGHTS
        .long   400, 500, 600
        .org    O_HOLD
        .byte   'a', 'd', 's', 'a'+128, 'd'+128, 's'+128
        .org    O_PANEL                 # текст или поле/4, x, y/2, стиль (+128 — число)
        .byte   T_TITLE, 0, 10, 4,   T_MODE, 0, 24, 0
        .byte   T_SCORE, 0, 37, 0,   ST_SCORE/4, 0, 46, 128+1
        .byte   T_LEVEL, 0, 74, 0,   ST_LEVEL/4, 0, 83, 128+2
        .byte   T_LINES, 84, 74, 0,  ST_LINES/4, 84, 83, 128+2
        .byte   T_REC, 0, 168, 0,    ST_REC/4, 0, 177, 128+2
        .byte   0
        .org    O_PANEL2
        .byte   T_TITLE, 0, 10, 4,   T_MODE, 0, 24, 0
        .byte   T_LSCORE, 0, 37, 0,  ST_SCORE/4, 0, 45, 128+1
        .byte   T_LINES, 0, 63, 0,   ST_LINES/4, 0, 71, 128+2
        .byte   T_WINS, 84, 63, 0,   ST_WINS/4, 84, 71, 128+2
        .byte   T_RSCORE, 0, 88, 0,  (ST_SAVE+ST_SCORE)/4, 0, 96, 128+1
        .byte   T_LINES, 0, 114, 0,  (ST_SAVE+ST_LINES)/4, 0, 122, 128+2
        .byte   T_WINS, 84, 114, 0,  ST_WINS/4+1, 84, 122, 128+2
        .byte   0
        .org    O_TEXTS
# Строки в UTF-16 (Windows рисует текст в UTF-16), каждая с нулём в конце
        .short 0x041a, 0x0430, 0x0441, 0x043a, 0x0430, 0x0434, 0x0000   # 1: Каскад
        .short 0x0441, 0x0447, 0x0451, 0x0442, 0x0000   # 2: счёт
        .short 0x0443, 0x0440, 0x043e, 0x0432, 0x0435, 0x043d, 0x044c, 0x0000   # 3: уровень
        .short 0x043b, 0x0438, 0x043d, 0x0438, 0x0438, 0x0000   # 4: линии
        .short 0x0434, 0x0430, 0x043b, 0x0435, 0x0435, 0x0000   # 5: далее
        .short 0x0438, 0x0433, 0x0440, 0x0430, 0x0020, 0x043e, 0x043a, 0x043e, 0x043d, 0x0447, 0x0435, 0x043d, 0x0430, 0x0000   # 6: игра окончена
        .short 0x0052, 0x0020, 0x2014, 0x0020, 0x043d, 0x0430, 0x0447, 0x0430, 0x0442, 0x044c, 0x0020, 0x0437, 0x0430, 0x043d, 0x043e, 0x0432, 0x043e, 0x0000   # 7: R — начать заново
        .short 0x043f, 0x0430, 0x0443, 0x0437, 0x0430, 0x0000   # 8: пауза
        .short 0x2190, 0x0020, 0x2192, 0x0020, 0x0020, 0x0041, 0x0020, 0x0044, 0x0000   # 9: ← →  A D
        .short 0x2191, 0x0020, 0x0020, 0x0057, 0x0000   # 10: ↑  W
        .short 0x2193, 0x0020, 0x0020, 0x0053, 0x0000   # 11: ↓  S
        .short 0x043f, 0x0440, 0x043e, 0x0431, 0x0435, 0x043b, 0x0000   # 12: пробел
        .short 0x0050, 0x0000   # 13: P
        .short 0x0051, 0x0000   # 14: Q
        .short 0x004d, 0x0000   # 15: M
        .short 0x0434, 0x0432, 0x0438, 0x0433, 0x0430, 0x0442, 0x044c, 0x0000   # 16: двигать
        .short 0x0432, 0x0440, 0x0430, 0x0449, 0x0430, 0x0442, 0x044c, 0x0000   # 17: вращать
        .short 0x0432, 0x043d, 0x0438, 0x0437, 0x0000   # 18: вниз
        .short 0x0441, 0x0431, 0x0440, 0x043e, 0x0441, 0x0438, 0x0442, 0x044c, 0x0000   # 19: сбросить
        .short 0x043f, 0x0430, 0x0443, 0x0437, 0x0430, 0x0000   # 20: пауза
        .short 0x0432, 0x044b, 0x0445, 0x043e, 0x0434, 0x0000   # 21: выход
        .short 0x0440, 0x0435, 0x0436, 0x0438, 0x043c, 0x0000   # 22: режим
        .short 0x0053, 0x0065, 0x0067, 0x006f, 0x0065, 0x0020, 0x0055, 0x0049, 0x0000   # 23: Segoe UI
        .short 0x0043, 0x006f, 0x006e, 0x0073, 0x006f, 0x006c, 0x0061, 0x0073, 0x0000   # 24: Consolas
        .short 0x004b, 0x0061, 0x0073, 0x006b, 0x0061, 0x0064, 0x0057, 0x0069, 0x006e, 0x0064, 0x006f, 0x0077, 0x0000   # 25: KaskadWindow
        .short 0x043f, 0x0440, 0x0435, 0x0434, 0x044b, 0x0434, 0x0443, 0x0449, 0x0438, 0x0439, 0x0020, 0x0440, 0x0435, 0x043a, 0x043e, 0x0440, 0x0434, 0x0000   # 26: предыдущий рекорд
        .short 0x0441, 0x043a, 0x043e, 0x0440, 0x043e, 0x0441, 0x0442, 0x044c, 0x0020, 0x0440, 0x0430, 0x0441, 0x0442, 0x0451, 0x0442, 0x0000   # 27: скорость растёт
        .short 0x0441, 0x043a, 0x043e, 0x0440, 0x043e, 0x0441, 0x0442, 0x044c, 0x0020, 0x043f, 0x043e, 0x0441, 0x0442, 0x043e, 0x044f, 0x043d, 0x043d, 0x0430, 0x044f, 0x0000   # 28: скорость постоянная
        .short 0x0434, 0x0432, 0x043e, 0x0435, 0x003a, 0x0020, 0x0434, 0x0443, 0x044d, 0x043b, 0x044c, 0x0000   # 29: двое: дуэль
        .short 0x0434, 0x0432, 0x043e, 0x0435, 0x003a, 0x0020, 0x0432, 0x043c, 0x0435, 0x0441, 0x0442, 0x0435, 0x0000   # 30: двое: вместе
        .short 0x004d, 0x0020, 0x2014, 0x0020, 0x0441, 0x043c, 0x0435, 0x043d, 0x0438, 0x0442, 0x044c, 0x0020, 0x0440, 0x0435, 0x0436, 0x0438, 0x043c, 0x0000   # 31: M — сменить режим
        .short 0x0053, 0x006f, 0x0066, 0x0074, 0x0077, 0x0061, 0x0072, 0x0065, 0x005c, 0x004b, 0x0061, 0x0073, 0x006b, 0x0061, 0x0064, 0x0000   # 32: Software\Kaskad
        .short 0x0052, 0x0065, 0x0063, 0x006f, 0x0072, 0x0064, 0x0073, 0x0000   # 33: Records
        .short 0x043b, 0x0435, 0x0432, 0x044b, 0x0439, 0x003a, 0x0020, 0x0441, 0x0447, 0x0451, 0x0442, 0x0000   # 34: левый: счёт
        .short 0x043f, 0x0440, 0x0430, 0x0432, 0x044b, 0x0439, 0x003a, 0x0020, 0x0441, 0x0447, 0x0451, 0x0442, 0x0000   # 35: правый: счёт
        .short 0x043f, 0x043e, 0x0431, 0x0435, 0x0434, 0x044b, 0x0000   # 36: победы
        .short 0x043f, 0x043e, 0x0431, 0x0435, 0x0434, 0x0438, 0x043b, 0x0020, 0x043b, 0x0435, 0x0432, 0x044b, 0x0439, 0x0000   # 37: победил левый
        .short 0x043f, 0x043e, 0x0431, 0x0435, 0x0434, 0x0438, 0x043b, 0x0020, 0x043f, 0x0440, 0x0430, 0x0432, 0x044b, 0x0439, 0x0000   # 38: победил правый
        .short 0x0041, 0x0020, 0x0044, 0x0000   # 39: A D
        .short 0x0057, 0x0000   # 40: W
        .short 0x0053, 0x0000   # 41: S
        .short 0x043f, 0x0440, 0x043e, 0x0431, 0x0435, 0x043b, 0x0000   # 42: пробел
        .short 0x2190, 0x0020, 0x2192, 0x0000   # 43: ← →
        .short 0x2191, 0x0000   # 44: ↑
        .short 0x2193, 0x0000   # 45: ↓
        .short 0x0045, 0x006e, 0x0074, 0x0065, 0x0072, 0x0000   # 46: Enter
        .short 0x0075, 0x0073, 0x0065, 0x0072, 0x0033, 0x0032, 0x002e, 0x0064, 0x006c, 0x006c, 0x0000   # 47: user32.dll
dpi_name: .asciz "GetDpiForWindow"
        .p2align 2
half:   .float  0.5
squircle:                               # правый верхний угол; сторона = 1, центр = 0
        .float  0.156050, -0.500000, 0.156050, -0.500000, 0.156050, -0.500000
        .float  0.255089, -0.500000, 0.304608, -0.500000, 0.349265, -0.485263
        .float  0.357914, -0.483145, 0.357914, -0.483145, 0.357914, -0.483145
        .float  0.416115, -0.461962, 0.461961, -0.416115, 0.483145, -0.357914
        .float  0.500000, -0.304608, 0.500000, -0.255089, 0.500000, -0.156050
