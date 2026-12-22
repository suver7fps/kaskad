# «Каскад» для Windows: приложение с собственным окном.
# Ассемблер x86-64 (синтаксис Intel, GNU as), окно — Win32, рисование — GDI.
#
# Сборка (на Mac с mingw-w64): ./build-win.sh  -> kaskad.exe
#
# Управление: ← → или A D — двигать, ↑ или W — вращать, ↓ или S — вниз,
#             пробел — сбросить, P — пауза, Q — выход, R — заново.
#
# Логика игры та же, что в версиях для macOS, переписана под x86-64.
# r15 — база блока данных, r14 — контекст рисования (в WM_PAINT).
# Соглашение Win64: аргументы rcx, rdx, r8, r9, затем стек;
# перед вызовом — 32 байта «теневого» места и выравнивание стека на 16.

        .intel_syntax noprefix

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
        .equ ST_LAST,  48               # мс, GetTickCount64
        .equ ST_BOARD, 64
        .equ ST_VIEW,  272

        .equ O_SHAPES,    480
        .equ O_POINTS,    536
        .equ O_KICKS,     556
        .equ O_KEYTAB,    564
        .equ O_RGB,       592
        .equ O_STYLES,    640
        .equ O_WEIGHTS,   668
        .equ O_COLREF,    680
        .equ O_BRUSH,     744           # 16 кистей + пустая кисть
        .equ O_NULLPEN,   880
        .equ O_BORDERPEN, 888
        .equ O_FONTS,     896
        .equ O_NUMBUF,    952
        .equ O_TEXTS,     1024

        .equ K_BG, 0
        .equ K_GHOST, 8
        .equ K_DOT, 9
        .equ K_BORDER, 10
        .equ B_NULL, 16

        .equ T_TITLE, 1
        .equ T_SCORE, 2
        .equ T_LEVEL, 3
        .equ T_LINES, 4
        .equ T_NEXT, 5
        .equ T_OVER, 6
        .equ T_RESTART, 7
        .equ T_PAUSE, 8
        .equ T_HELP, 9                  # 9..14 клавиши
        .equ T_HELPD, 15                # 15..20 что делают
        .equ T_FACE_UI, 21
        .equ T_FACE_MONO, 22
        .equ T_CLASS, 23

        .equ CELL, 28
        .equ OX, 32
        .equ OY, 32
        .equ SX, 352
        .equ WIN_W, 530
        .equ WIN_H, 624
        .equ WSTYLE, 0x00CA0000         # заголовок, системное меню, свернуть

        .text

# ================= логика игры =================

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
        cmp     eax, W                  # беззнаково: ловит и x < 0
        jae     7f
        cmp     ebx, H
        jge     7f
        test    ebx, ebx
        js      8f                      # выше стакана — можно
        imul    ebx, ebx, W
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

spawn:
        sub     rsp, 40
        mov     ecx, [r15+ST_NEXT]
        xor     edx, edx
        mov     r8d, 3
        xor     r9d, r9d
        mov     [r15+ST_P], ecx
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

clear_lines:
        push    rbx
        push    rsi
        push    rdi
        mov     ecx, H-1                # строка
        xor     esi, esi                # сколько убрано
        lea     rdi, [r15+ST_BOARD]
        lea     r9, [rdi+W]
1:      test    ecx, ecx
        js      5f
        imul    eax, ecx, W
        lea     rdx, [rdi+rax]
        mov     r8d, W
2:      cmp     byte ptr [rdx], 0
        je      4f                      # есть дыра
        inc     rdx
        dec     r8d
        jnz     2b
        inc     esi                     # полная: всё выше — на строку вниз
3:      mov     al, [rdx-11]
        mov     [rdx-1], al
        dec     rdx
        cmp     rdx, r9
        ja      3b
        mov     qword ptr [rdi], 0
        mov     word ptr [rdi+8], 0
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
        mov     [r15+ST_LEVEL], eax
9:      pop     rdi
        pop     rsi
        pop     rbx
        ret

lock_piece:
        sub     rsp, 40
        call    cur
        lea     r10d, [rcx+1]
        lea     r11, [r15+ST_BOARD]
        call    cells
        call    clear_lines
        call    spawn
        call    set_last
        add     rsp, 40
        ret

new_game:
        sub     rsp, 40
        lea     rax, [r15+ST_BOARD]
        mov     ecx, W*H/8
1:      mov     qword ptr [rax], 0
        add     rax, 8
        dec     ecx
        jnz     1b
        mov     dword ptr [r15+ST_SCORE], 0
        mov     dword ptr [r15+ST_LINES], 0
        mov     dword ptr [r15+ST_LEVEL], 1
        mov     dword ptr [r15+ST_PAUSE], 0
        call    rand7
        mov     [r15+ST_NEXT], eax
        call    spawn
        call    set_last
        add     rsp, 40
        ret

# build_view(): VIEW = поле + тень (8) + текущая фигура
build_view:
        push    rbx
        sub     rsp, 32
        xor     eax, eax
1:      mov     rdx, [r15+ST_BOARD+rax*8]
        mov     [r15+ST_VIEW+rax*8], rdx
        inc     eax
        cmp     eax, W*H/8
        jl      1b
        cmp     dword ptr [r15+ST_OVER], 0
        jne     9f
        mov     ebx, [r15+ST_Y]
2:      call    cur
        lea     r9d, [rbx+1]
        call    collide
        test    eax, eax
        jnz     3f
        inc     ebx
        jmp     2b
3:      call    cur
        mov     r9d, ebx
        mov     r10d, K_GHOST
        lea     r11, [r15+ST_VIEW]
        call    cells
        call    cur
        lea     r10d, [rcx+1]
        lea     r11, [r15+ST_VIEW]
        call    cells
9:      add     rsp, 32
        pop     rbx
        ret

# ================= рисование (r14 — контекст в памяти) =================

# fill_rect(ecx цвет, edx x, r8d y, r9d ширина, r10d высота)
fill_rect:
        sub     rsp, 56
        mov     [rsp+32], edx
        mov     [rsp+36], r8d
        add     edx, r9d
        mov     [rsp+40], edx
        add     r8d, r10d
        mov     [rsp+44], r8d
        mov     r8, [r15+O_BRUSH+rcx*8]
        lea     rdx, [rsp+32]
        mov     rcx, r14
        call    FillRect
        add     rsp, 56
        ret

# round_rect(ecx кисть, edx x, r8d y, r9d ширина, r10d высота, r11d диаметр угла)
round_rect:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 64
        mov     ebx, edx
        mov     esi, r8d
        lea     edi, [rdx+r9]
        lea     r12d, [r8+r10]
        mov     r13d, r11d
        mov     rdx, [r15+O_BRUSH+rcx*8]
        mov     rcx, r14
        call    SelectObject
        mov     rcx, r14
        mov     edx, ebx
        mov     r8d, esi
        mov     r9d, edi
        mov     [rsp+32], r12
        mov     [rsp+40], r13
        mov     [rsp+48], r13
        call    RoundRect
        add     rsp, 64
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

select_obj:                             # rdx = объект
        sub     rsp, 40
        mov     rcx, r14
        call    SelectObject
        add     rsp, 40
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
        mov     esi, edx
        mov     edi, r8d
        mov     r12d, r9d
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

        .macro LBL t, x, y, st
        mov     ecx, \t
        mov     edx, \x
        mov     r8d, \y
        mov     r9d, \st
        call    label
        .endm

# draw_all(): весь кадр в r14
draw_all:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32

        mov     ecx, K_BG               # фон
        xor     edx, edx
        xor     r8d, r8d
        mov     r9d, WIN_W
        mov     r10d, WIN_H
        call    fill_rect

        call    build_view
        mov     rdx, [r15+O_NULLPEN]
        call    select_obj

        lea     rsi, [r15+ST_VIEW]      # клетки
        xor     edi, edi
1:      xor     r12d, r12d
2:      movzx   r13d, byte ptr [rsi]
        inc     rsi
        imul    edx, r12d, CELL
        add     edx, OX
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
        mov     r9d, CELL-3
        mov     r10d, CELL-3
        mov     r11d, 10
        call    round_rect
4:      inc     r12d
        cmp     r12d, W
        jl      2b
        inc     edi
        cmp     edi, H
        jl      1b

        mov     rdx, [r15+O_BORDERPEN]  # рамки
        call    select_obj
        mov     ecx, B_NULL
        mov     edx, OX-10
        mov     r8d, OY-10
        mov     r9d, W*CELL+20
        mov     r10d, H*CELL+20
        mov     r11d, 20
        call    round_rect
        mov     ecx, B_NULL
        mov     edx, SX
        mov     r8d, 220
        mov     r9d, 144
        mov     r10d, 104
        mov     r11d, 20
        call    round_rect
        mov     rdx, [r15+O_NULLPEN]
        call    select_obj

        LBL     T_TITLE, SX, 20, 4      # правая панель
        LBL     T_SCORE, SX, 74, 0
        mov     ecx, [r15+ST_SCORE]
        mov     edx, SX
        mov     r8d, 92
        mov     r9d, 1
        call    numtext
        LBL     T_LEVEL, SX, 148, 0
        mov     ecx, [r15+ST_LEVEL]
        mov     edx, SX
        mov     r8d, 166
        mov     r9d, 2
        call    numtext
        LBL     T_LINES, SX+84, 148, 0
        mov     ecx, [r15+ST_LINES]
        mov     edx, SX+84
        mov     r8d, 166
        mov     r9d, 2
        call    numtext
        LBL     T_NEXT, SX+14, 226, 0

        mov     eax, [r15+ST_NEXT]      # превью следующей фигуры
        movzx   ebx, word ptr [r15+O_SHAPES+rax*8]
        mov     ecx, ebx
        shr     ecx, 4
        test    ebx, 0xF
        cmovz   ebx, ecx                # у палки верхняя строка пустая
        lea     r12d, [rax+1]
        xor     edi, edi
5:      bt      ebx, edi
        jnc     6f
        mov     eax, edi
        and     eax, 3
        imul    edx, eax, 22
        add     edx, SX+28
        mov     eax, edi
        shr     eax, 2
        imul    r8d, eax, 22
        add     r8d, 258
        mov     ecx, r12d
        mov     r9d, 21
        mov     r10d, 21
        mov     r11d, 8
        call    round_rect
6:      inc     edi
        cmp     edi, 8
        jl      5b

        cmp     dword ptr [r15+ST_OVER], 0   # состояние
        je      7f
        LBL     T_OVER, SX, 350, 5
        LBL     T_RESTART, SX, 376, 0
        jmp     8f
7:      cmp     dword ptr [r15+ST_PAUSE], 0
        je      8f
        LBL     T_PAUSE, SX, 350, 6

8:      xor     esi, esi                # подсказки
9:      imul    edi, esi, 22
        add     edi, 468
        lea     ecx, [rsi+T_HELP]
        mov     edx, SX
        mov     r8d, edi
        mov     r9d, 3
        call    label
        lea     ecx, [rsi+T_HELPD]
        mov     edx, SX+72
        mov     r8d, edi
        mov     r9d, 3
        call    label
        inc     esi
        cmp     esi, 6
        jl      9b

        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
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
        sub     rsp, 160                # аргументы + PAINTSTRUCT (rsp+80)
        lea     r15, [rip+data]
        mov     rbx, rcx
        cmp     edx, 0x000F             # WM_PAINT
        je      wm_paint
        cmp     edx, 0x0100             # WM_KEYDOWN
        je      wm_key
        cmp     edx, 0x0113             # WM_TIMER
        je      wm_timer
        cmp     edx, 0x0014             # WM_ERASEBKGND: фон рисуем сами
        je      wm_erase
        cmp     edx, 0x0002             # WM_DESTROY
        je      wm_destroy
        call    DefWindowProcW
        jmp     done

wm_erase:
        mov     eax, 1
        jmp     done

wm_destroy:
        xor     ecx, ecx
        call    PostQuitMessage
        jmp     done0

wm_paint:                               # рисуем в памяти, потом копируем
        mov     rcx, rbx
        lea     rdx, [rsp+80]
        call    BeginPaint
        mov     r12, rax
        mov     rcx, r12
        call    CreateCompatibleDC
        mov     r14, rax
        mov     rcx, r12
        mov     edx, WIN_W
        mov     r8d, WIN_H
        call    CreateCompatibleBitmap
        mov     r13, rax
        mov     rcx, r14
        mov     rdx, r13
        call    SelectObject
        mov     rsi, rax
        mov     rcx, r14
        mov     edx, 1                  # TRANSPARENT
        call    SetBkMode
        call    draw_all
        mov     rcx, r12
        xor     edx, edx
        xor     r8d, r8d
        mov     r9d, WIN_W
        mov     qword ptr [rsp+32], WIN_H
        mov     [rsp+40], r14
        mov     qword ptr [rsp+48], 0
        mov     qword ptr [rsp+56], 0
        mov     qword ptr [rsp+64], 0x00CC0020   # SRCCOPY
        call    BitBlt
        mov     rcx, r14
        mov     rdx, rsi
        call    SelectObject
        mov     rcx, r13
        call    DeleteObject
        mov     rcx, r14
        call    DeleteDC
        mov     rcx, rbx
        lea     rdx, [rsp+80]
        call    EndPaint
        jmp     done0

wm_key:
        mov     eax, r8d                # код виртуальной клавиши
        lea     rcx, [r15+O_KEYTAB]
1:      movzx   edx, byte ptr [rcx]
        cmp     edx, 0xFF
        je      done0
        add     rcx, 2
        cmp     edx, eax
        jne     1b
        movzx   esi, byte ptr [rcx-1]
        cmp     esi, 'q'
        jne     2f
        mov     rcx, rbx
        call    DestroyWindow
        jmp     done0
2:      cmp     dword ptr [r15+ST_OVER], 0
        je      3f
        cmp     esi, 'r'
        jne     done0
        call    new_game
        jmp     invalidate
3:      cmp     esi, 'p'
        jne     4f
        xor     dword ptr [r15+ST_PAUSE], 1
        call    set_last
        jmp     invalidate
4:      cmp     dword ptr [r15+ST_PAUSE], 0
        jne     done0
        xor     ecx, ecx
        xor     r8d, r8d
        cmp     esi, 'a'
        mov     edx, -1
        je      5f
        cmp     esi, 'd'
        mov     edx, 1
        je      5f
        cmp     esi, 'w'
        jne     6f
        call    rotate
        jmp     invalidate
5:      call    try_move
        jmp     invalidate
6:      mov     edi, 1                  # ↓: одна клетка, +1
        xor     r12d, r12d
        cmp     esi, 's'
        je      7f
        cmp     esi, ' '                # пробел: до дна, +2 за клетку
        jne     done0
        mov     edi, 2
        mov     r12d, 1
7:      xor     ecx, ecx
        xor     edx, edx
        mov     r8d, 1
        call    try_move
        test    eax, eax
        jz      8f
        add     [r15+ST_SCORE], edi
        test    r12d, r12d
        jnz     7b
        call    set_last
        jmp     invalidate
8:      call    lock_piece
        jmp     invalidate

wm_timer:                               # 60 раз в секунду: шаг вниз, когда пора
        mov     eax, [r15+ST_OVER]
        or      eax, [r15+ST_PAUSE]
        jnz     done0
        imul    eax, [r15+ST_LEVEL], 70 # 800 − 70·(уровень−1) мс, ≥ 100
        mov     esi, 870
        sub     esi, eax
        cmp     esi, 100
        jge     1f
        mov     esi, 100
1:      call    GetTickCount64
        sub     rax, [r15+ST_LAST]
        cmp     rax, rsi
        jl      done0
        xor     ecx, ecx
        xor     edx, edx
        mov     r8d, 1
        call    try_move
        test    eax, eax
        jnz     2f
        call    lock_piece
        jmp     invalidate
2:      call    set_last

invalidate:
        mov     rcx, rbx
        xor     edx, edx
        xor     r8d, r8d
        call    InvalidateRect
done0:  xor     eax, eax
done:   add     rsp, 160
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

# ================= запуск =================

        .globl  start
start:
        sub     rsp, 264                # аргументы, WNDCLASSEXW (+112), MSG (+192), RECT (+240)
        lea     r15, [rip+data]

        xor     ebx, ebx                # цвета: COLORREF и кисти
1:      lea     rax, [rbx+rbx*2]
        movzx   ecx, byte ptr [r15+O_RGB+rax]
        movzx   edx, byte ptr [r15+O_RGB+rax+1]
        shl     edx, 8
        or      ecx, edx
        movzx   edx, byte ptr [r15+O_RGB+rax+2]
        shl     edx, 16
        or      ecx, edx
        mov     [r15+O_COLREF+rbx*4], ecx
        call    CreateSolidBrush
        mov     [r15+O_BRUSH+rbx*8], rax
        inc     ebx
        cmp     ebx, 16
        jl      1b
        mov     ecx, 5                  # NULL_BRUSH
        call    GetStockObject
        mov     [r15+O_BRUSH+B_NULL*8], rax
        mov     ecx, 8                  # NULL_PEN
        call    GetStockObject
        mov     [r15+O_NULLPEN], rax
        xor     ecx, ecx                # PS_SOLID, 1 пиксель
        mov     edx, 1
        mov     r8d, [r15+O_COLREF+K_BORDER*4]
        call    CreatePen
        mov     [r15+O_BORDERPEN], rax

        xor     ebx, ebx                # шрифты для 7 стилей текста
2:      lea     rsi, [r15+O_STYLES+rbx*4]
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
        movzx   ecx, byte ptr [rsi]
        neg     ecx                     # высота символа в пикселях
        xor     edx, edx
        xor     r8d, r8d
        xor     r9d, r9d
        call    CreateFontW
        mov     [r15+O_FONTS+rbx*8], rax
        inc     ebx
        cmp     ebx, 7
        jl      2b

        call    GetTickCount64          # игра
        or      eax, 1
        mov     [r15+ST_RNG], eax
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

        mov     qword ptr [rsp+240], 0  # размер окна по размеру рисунка
        mov     dword ptr [rsp+248], WIN_W
        mov     dword ptr [rsp+252], WIN_H
        lea     rcx, [rsp+240]
        mov     edx, WSTYLE
        xor     r8d, r8d
        call    AdjustWindowRect

        mov     ecx, T_TITLE            # окно
        call    str_nth
        mov     r8, rax
        mov     ecx, T_CLASS
        call    str_nth
        mov     rdx, rax
        xor     ecx, ecx
        mov     r9d, WSTYLE | 0x10000000         # + WS_VISIBLE
        mov     dword ptr [rsp+32], 0x80000000   # CW_USEDEFAULT
        mov     dword ptr [rsp+40], 0x80000000
        mov     eax, [rsp+248]
        sub     eax, [rsp+240]
        mov     [rsp+48], rax
        mov     eax, [rsp+252]
        sub     eax, [rsp+244]
        mov     [rsp+56], rax
        mov     qword ptr [rsp+64], 0
        mov     qword ptr [rsp+72], 0
        mov     [rsp+80], r12
        mov     qword ptr [rsp+88], 0
        call    CreateWindowExW
        mov     rbx, rax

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
data:   .space  480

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
        .byte   0x25, 'a', 0x27, 'd', 0x28, 's', 0x26, 'w', 0x20, ' '
        .byte   0x41, 'a', 0x44, 'd', 0x53, 's', 0x57, 'w'
        .byte   0x50, 'p', 0x51, 'q', 0x52, 'r'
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
        .short 0x0434, 0x0432, 0x0438, 0x0433, 0x0430, 0x0442, 0x044c, 0x0000   # 15: двигать
        .short 0x0432, 0x0440, 0x0430, 0x0449, 0x0430, 0x0442, 0x044c, 0x0000   # 16: вращать
        .short 0x0432, 0x043d, 0x0438, 0x0437, 0x0000   # 17: вниз
        .short 0x0441, 0x0431, 0x0440, 0x043e, 0x0441, 0x0438, 0x0442, 0x044c, 0x0000   # 18: сбросить
        .short 0x043f, 0x0430, 0x0443, 0x0437, 0x0430, 0x0000   # 19: пауза
        .short 0x0432, 0x044b, 0x0445, 0x043e, 0x0434, 0x0000   # 20: выход
        .short 0x0053, 0x0065, 0x0067, 0x006f, 0x0065, 0x0020, 0x0055, 0x0049, 0x0000   # 21: Segoe UI
        .short 0x0043, 0x006f, 0x006e, 0x0073, 0x006f, 0x006c, 0x0061, 0x0073, 0x0000   # 22: Consolas
        .short 0x004b, 0x0061, 0x0073, 0x006b, 0x0061, 0x0064, 0x0057, 0x0069, 0x006e, 0x0064, 0x006f, 0x0077, 0x0000   # 23: KaskadWindow
