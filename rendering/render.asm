; FORMIC / Vitsika — rendering/render.asm
; SDL2 presentation layer. The whole game is rasterised into a software
; 32-bit framebuffer (SDL_PIXELFORMAT_ABGR8888 => in-memory bytes R,G,B,A)
; and pushed to a streaming texture once per frame.
;
;   world_buf  2560x1312  pre-rendered isometric world (terrain or underground)
;   screen_buf 1280x720   final composited frame (view + sprites + HUD)

default rel
%include "include/constants.inc"
%include "include/structures.inc"
%include "include/macros.inc"

%define RGB(r,g,b) (0xFF000000 | ((b) << 16) | ((g) << 8) | (r))

extern SDL_Init
extern SDL_Quit
extern SDL_CreateWindow
extern SDL_DestroyWindow
extern SDL_CreateRenderer
extern SDL_DestroyRenderer
extern SDL_CreateTexture
extern SDL_DestroyTexture
extern SDL_UpdateTexture
extern SDL_RenderClear
extern SDL_RenderCopy
extern SDL_RenderPresent

; game state
extern ants
extern ant_count
extern terrain
extern food_qty
extern under_tiles
extern phero_food
extern phero_nest
extern nest_tx
extern nest_ty
extern food_stored
extern deliveries
extern ant_deaths
extern food_spent
extern ants_born
extern sim_ticks
extern cam_x
extern cam_y
extern ui_paused
extern ui_speed
extern ui_show_phero
extern ui_show_under
extern ui_fps
extern ui_world_dirty
extern buttons

; engine helpers
extern count_food_total
extern dir_dx8
extern dir_dy8

global render_init
global render_shutdown
global render_frame

section .rodata

win_title: db "Vitsika - FORMIC", 0

; ---- UI strings -------------------------------------------------------
s_title:     db "VITSIKA", 0
s_sub:       db "ANT COLONY SIM", 0
s_food:      db "FOOD STORED", 0
s_deliv:     db "DELIVERED", 0
s_fleft:     db "FOOD LEFT", 0
s_deaths:    db "DEATHS", 0
s_ticks:     db "TICKS", 0
s_fps:       db "FPS", 0
s_ants:      db "ANTS", 0
s_births:    db "BIRTHS", 0
s_colony:    db "COLONY", 0
s_search:    db "SEARCH", 0
s_collect:   db "COLLECT", 0
s_return:    db "RETURN", 0
s_unload:    db "UNLOAD", 0
s_phero_on:  db "PHERO ON", 0
s_phero_off: db "PHERO OFF", 0
s_layer_surf: db "SURFACE", 0
s_layer_under: db "UNDERGROUND", 0
s_paused:    db "PAUSED", 0
s_running:   db "RUNNING", 0
s_pause:     db "PAUSE", 0
s_resume:    db "RESUME", 0
s_speed_x1:  db "SPEED X1", 0
s_speed_x2:  db "SPEED X2", 0
s_speed_x4:  db "SPEED X4", 0
s_phero_on_btn:  db "PHERO ON", 0
s_phero_off_btn: db "PHERO OFF", 0
s_layer_surf_btn:  db "LAYER SURF", 0
s_layer_under_btn: db "LAYER UNDER", 0
s_reset:     db "RESET", 0

; ---- colour tables ----------------------------------------------------
; surface: id*2 + parity(tx+ty)
surf_colors:
    dd RGB(64,128,58),  RGB(56,114,52)       ; T_GRASS
    dd RGB(124,90,60),  RGB(112,80,52)       ; T_SOIL
    dd RGB(120,122,130), RGB(106,108,118)    ; T_STONE
    dd RGB(128,116,52), RGB(116,104,46)      ; T_LEAF
    dd RGB(210,170,90), RGB(196,156,80)      ; T_NEST

; underground: id*2 + parity
under_colors:
    dd RGB(42,36,44),  RGB(36,30,38)         ; U_ROCK
    dd RGB(150,118,82), RGB(136,106,74)      ; U_TUNNEL
    dd RGB(190,70,150), RGB(176,60,138)      ; U_QUEEN
    dd RGB(222,212,170), RGB(210,200,158)    ; U_BROOD
    dd RGB(210,150,60), RGB(196,138,52)      ; U_STORAGE

ant_colors:
    dd RGB(60,42,28)     ; ST_SEARCH
    dd RGB(255,210,60)   ; ST_COLLECT
    dd RGB(255,80,60)    ; ST_RETURN
    dd RGB(80,190,255)   ; ST_UNLOAD

; ---- 5x7 bitmap font, glyphs for ASCII 32..'Z' (7 rows per glyph) ------
font5x7:
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; ' '
    db 0x04,0x04,0x04,0x04,0x04,0x00,0x04  ; '!'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '"'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '#'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '$'
    db 0x19,0x19,0x02,0x04,0x08,0x13,0x13  ; '%'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '&'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '''
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '('
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; ')'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '*'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '+'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; ','
    db 0x00,0x00,0x00,0x1F,0x00,0x00,0x00  ; '-'
    db 0x00,0x00,0x00,0x00,0x00,0x04,0x04  ; '.'
    db 0x01,0x01,0x02,0x04,0x08,0x10,0x10  ; '/'
    db 0x0E,0x11,0x13,0x15,0x19,0x11,0x0E  ; '0'
    db 0x04,0x0C,0x04,0x04,0x04,0x04,0x0E  ; '1'
    db 0x0E,0x11,0x01,0x02,0x04,0x08,0x1F  ; '2'
    db 0x1E,0x01,0x01,0x0E,0x01,0x01,0x1E  ; '3'
    db 0x02,0x06,0x0A,0x12,0x1F,0x02,0x02  ; '4'
    db 0x1F,0x10,0x1E,0x01,0x01,0x11,0x0E  ; '5'
    db 0x0E,0x10,0x10,0x1E,0x11,0x11,0x0E  ; '6'
    db 0x1F,0x01,0x02,0x04,0x04,0x04,0x04  ; '7'
    db 0x0E,0x11,0x11,0x0E,0x11,0x11,0x0E  ; '8'
    db 0x0E,0x11,0x11,0x0F,0x01,0x01,0x0E  ; '9'
    db 0x00,0x04,0x04,0x00,0x04,0x04,0x00  ; ':'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; ';'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '<'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '='
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '>'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '?'
    db 0x00,0x00,0x00,0x00,0x00,0x00,0x00  ; '@'
    db 0x0E,0x11,0x11,0x1F,0x11,0x11,0x11  ; 'A'
    db 0x1E,0x11,0x11,0x1E,0x11,0x11,0x1E  ; 'B'
    db 0x0E,0x11,0x10,0x10,0x10,0x11,0x0E  ; 'C'
    db 0x1E,0x11,0x11,0x11,0x11,0x11,0x1E  ; 'D'
    db 0x1F,0x10,0x10,0x1E,0x10,0x10,0x1F  ; 'E'
    db 0x1F,0x10,0x10,0x1E,0x10,0x10,0x10  ; 'F'
    db 0x0E,0x11,0x10,0x17,0x11,0x11,0x0E  ; 'G'
    db 0x11,0x11,0x11,0x1F,0x11,0x11,0x11  ; 'H'
    db 0x0E,0x04,0x04,0x04,0x04,0x04,0x0E  ; 'I'
    db 0x07,0x02,0x02,0x02,0x02,0x12,0x0C  ; 'J'
    db 0x11,0x12,0x14,0x18,0x14,0x12,0x11  ; 'K'
    db 0x10,0x10,0x10,0x10,0x10,0x10,0x1F  ; 'L'
    db 0x11,0x1B,0x15,0x15,0x11,0x11,0x11  ; 'M'
    db 0x11,0x19,0x15,0x13,0x11,0x11,0x11  ; 'N'
    db 0x0E,0x11,0x11,0x11,0x11,0x11,0x0E  ; 'O'
    db 0x1E,0x11,0x11,0x1E,0x10,0x10,0x10  ; 'P'
    db 0x0E,0x11,0x11,0x11,0x15,0x12,0x0D  ; 'Q'
    db 0x1E,0x11,0x11,0x1E,0x14,0x12,0x11  ; 'R'
    db 0x0F,0x10,0x10,0x0E,0x01,0x01,0x1E  ; 'S'
    db 0x1F,0x04,0x04,0x04,0x04,0x04,0x04  ; 'T'
    db 0x11,0x11,0x11,0x11,0x11,0x11,0x0E  ; 'U'
    db 0x11,0x11,0x11,0x11,0x11,0x0A,0x04  ; 'V'
    db 0x11,0x11,0x11,0x15,0x15,0x15,0x0A  ; 'W'
    db 0x11,0x11,0x0A,0x04,0x0A,0x11,0x11  ; 'X'
    db 0x11,0x11,0x0A,0x04,0x04,0x04,0x04  ; 'Y'
    db 0x1F,0x01,0x02,0x04,0x08,0x10,0x1F  ; 'Z'

section .bss
alignb 8
win_ptr: resq 1
ren_ptr: resq 1
tex_ptr: resq 1
alignb 16
screen_buf: resd WIN_W*WIN_H
world_buf:  resd ISO_TEX_W*ISO_TEX_H
num_buf:    resb 32

section .text

; ===============================================================
; render_init() -> eax = 0 ok, -1 failure
; ===============================================================
render_init:
    push rbx
    mov edi, SDL_INIT_VIDEO
    call SDL_Init wrt ..plt
    test eax, eax
    js .fail

    lea rdi, [win_title]
    mov esi, SDL_WINDOWPOS_UNDEFINED
    mov edx, SDL_WINDOWPOS_UNDEFINED
    mov ecx, WIN_W
    mov r8d, WIN_H
    mov r9d, SDL_WINDOW_SHOWN
    call SDL_CreateWindow wrt ..plt
    test rax, rax
    jz .fail_quit
    mov [win_ptr], rax

    mov rdi, rax
    mov esi, -1
    mov edx, SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC
    call SDL_CreateRenderer wrt ..plt
    test rax, rax
    jnz .have_ren
    mov rdi, [win_ptr]
    mov esi, -1
    mov edx, SDL_RENDERER_SOFTWARE
    call SDL_CreateRenderer wrt ..plt
    test rax, rax
    jz .fail_win
.have_ren:
    mov [ren_ptr], rax

    mov rdi, rax
    mov esi, SDL_PIXELFORMAT_ABGR8888
    mov edx, SDL_TEXTUREACCESS_STREAMING
    mov ecx, WIN_W
    mov r8d, WIN_H
    call SDL_CreateTexture wrt ..plt
    test rax, rax
    jz .fail_ren
    mov [tex_ptr], rax

    mov dword [ui_world_dirty], 1
    xor eax, eax
    pop rbx
    ret
.fail_ren:
    mov rdi, [ren_ptr]
    call SDL_DestroyRenderer wrt ..plt
    mov qword [ren_ptr], 0
.fail_win:
    mov rdi, [win_ptr]
    call SDL_DestroyWindow wrt ..plt
    mov qword [win_ptr], 0
.fail_quit:
    call SDL_Quit wrt ..plt
.fail:
    mov eax, -1
    pop rbx
    ret

; ===============================================================
; render_shutdown()
; ===============================================================
render_shutdown:
    push rbx
    mov rdi, [tex_ptr]
    test rdi, rdi
    jz .no_tex
    call SDL_DestroyTexture wrt ..plt
    mov qword [tex_ptr], 0
.no_tex:
    mov rdi, [ren_ptr]
    test rdi, rdi
    jz .no_ren
    call SDL_DestroyRenderer wrt ..plt
    mov qword [ren_ptr], 0
.no_ren:
    mov rdi, [win_ptr]
    test rdi, rdi
    jz .no_win
    call SDL_DestroyWindow wrt ..plt
    mov qword [win_ptr], 0
.no_win:
    call SDL_Quit wrt ..plt
    pop rbx
    ret

; ===============================================================
; fill_rect_screen(edi=x, esi=y, edx=w, ecx=h, r8d=color)
; Clipped to the 1280x720 screen. Caller-saved registers only.
; ===============================================================
fill_rect_screen:
    mov r9d, edi
    mov r10d, edi
    add r10d, edx               ; x1
    cmp r10d, 0
    jle .done
    cmp r9d, WIN_W
    jge .done
    test r9d, r9d
    jge .x0ok
    xor r9d, r9d
.x0ok:
    cmp r10d, WIN_W
    jle .x1ok
    mov r10d, WIN_W
.x1ok:
    cmp r10d, r9d
    jle .done
    mov r11d, esi
    mov eax, esi
    add eax, ecx                ; y1
    cmp eax, 0
    jle .done
    cmp r11d, WIN_H
    jge .done
    test r11d, r11d
    jge .y0ok
    xor r11d, r11d
.y0ok:
    cmp eax, WIN_H
    jle .y1ok
    mov eax, WIN_H
.y1ok:
    cmp eax, r11d
    jle .done
    mov esi, eax                ; y1
    mov eax, r8d                ; color
.row:
    cmp r11d, esi
    jge .done
    mov edx, r11d
    imul edx, WIN_W*4
    lea rdi, [screen_buf]
    add rdi, rdx
    mov edx, r9d
    lea rdi, [rdi + rdx*4]
    mov ecx, r10d
    sub ecx, r9d
    rep stosd
    inc r11d
    jmp .row
.done:
    ret

; ===============================================================
; draw_text(edi=x, esi=y, rdx=str, ecx=scale, r8d=color)
; ===============================================================
draw_text:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 16
    mov r12d, edi               ; cur_x
    mov r13d, esi               ; cur_y
    mov r14, rdx                ; str
    mov r15d, ecx               ; scale
    mov ebx, r8d                ; color
.char:
    movzx eax, byte [r14]
    test eax, eax
    jz .done
    inc r14
    cmp eax, 32
    jb .advance
    cmp eax, 90
    ja .advance
    sub eax, 32
    imul eax, eax, 7
    lea rbp, [font5x7]
    add rbp, rax
    xor r10d, r10d              ; row
.row:
    movzx r8d, byte [rbp+r10]
    test r8d, r8d
    jz .next_row
    xor r11d, r11d              ; col
.col:
    mov ecx, 4
    sub ecx, r11d
    mov eax, r8d
    shr eax, cl
    test eax, 1
    jz .next_col
    mov eax, r11d
    imul eax, r15d
    add eax, r12d
    mov [rsp], eax              ; px0
    mov eax, r10d
    imul eax, r15d
    add eax, r13d
    mov [rsp+4], eax            ; py0
    ; block clipped?
    mov eax, [rsp]
    test eax, eax
    jl .next_col
    mov edx, eax
    add edx, r15d
    cmp edx, WIN_W
    jg .next_col
    mov eax, [rsp+4]
    test eax, eax
    jl .next_col
    mov edx, eax
    add edx, r15d
    cmp edx, WIN_H
    jg .next_col
    xor r9d, r9d                ; sy
.sy:
    cmp r9d, r15d
    jae .next_col
    mov eax, [rsp+4]
    add eax, r9d
    imul eax, WIN_W*4
    lea rcx, [screen_buf]
    add rcx, rax
    mov eax, [rsp]
    lea rcx, [rcx + rax*4]
    xor edx, edx                ; sx
.sx:
    cmp edx, r15d
    jae .sy_next
    mov [rcx+rdx*4], ebx
    inc edx
    jmp .sx
.sy_next:
    inc r9d
    jmp .sy
.next_col:
    inc r11d
    cmp r11d, 5
    jb .col
.next_row:
    inc r10d
    cmp r10d, 7
    jb .row
.advance:
    mov eax, r15d
    imul eax, eax, 6
    add r12d, eax
    jmp .char
.done:
    add rsp, 16
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ===============================================================
; u32_to_str(edi=value, rsi=buf) -> rax = char*
; ===============================================================
u32_to_str:
    mov eax, edi
    lea r8, [rsi+15]
    mov byte [r8], 0
    mov ecx, 10
.div:
    xor edx, edx
    div ecx
    dec r8
    add dl, '0'
    mov [r8], dl
    test eax, eax
    jnz .div
    mov rax, r8
    ret

; ===============================================================
; str_len(rdi=str) -> eax
; ===============================================================
str_len:
    xor eax, eax
.loop:
    cmp byte [rdi+rax], 0
    je .done
    inc eax
    jmp .loop
.done:
    ret

; ===============================================================
; draw_stat(edi=x, esi=y, rdx=label, ecx=value, r8d=color)
; ===============================================================
draw_stat:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12d, edi
    mov r13d, esi
    mov r14, rdx
    mov r15d, ecx
    mov ebx, r8d
    mov edi, r12d
    mov esi, r13d
    mov rdx, r14
    mov ecx, 2
    mov r8d, ebx
    call draw_text
    mov edi, r15d
    lea rsi, [num_buf]
    call u32_to_str
    mov edi, r12d
    add edi, 146
    mov esi, r13d
    mov rdx, rax
    mov ecx, 2
    mov r8d, ebx
    call draw_text
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ===============================================================
; draw_button(edi = button index 0..4)
; ===============================================================
draw_button:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12d, edi
    mov eax, edi
    imul eax, BUTTON_size
    lea rbx, [buttons]
    add rbx, rax
    mov r13d, RGB(52,62,82)
    lea r14, [s_reset]
    cmp r12d, 0
    je .b0
    cmp r12d, 1
    je .b1
    cmp r12d, 2
    je .b2
    cmp r12d, 3
    je .b3
    mov r13d, RGB(125,55,55)
    jmp .have
.b0:
    cmp dword [ui_paused], 0
    je .b0p
    lea r14, [s_resume]
    mov r13d, RGB(165,95,50)
    jmp .have
.b0p:
    lea r14, [s_pause]
    jmp .have
.b1:
    mov eax, [ui_speed]
    cmp eax, 1
    je .b1a
    cmp eax, 2
    je .b1b
    lea r14, [s_speed_x4]
    mov r13d, RGB(60,105,110)
    jmp .have
.b1a:
    lea r14, [s_speed_x1]
    jmp .have
.b1b:
    lea r14, [s_speed_x2]
    mov r13d, RGB(60,105,110)
    jmp .have
.b2:
    cmp dword [ui_show_phero], 0
    je .b2off
    lea r14, [s_phero_on_btn]
    mov r13d, RGB(40,115,75)
    jmp .have
.b2off:
    lea r14, [s_phero_off_btn]
    jmp .have
.b3:
    cmp dword [ui_show_under], 0
    je .b3off
    lea r14, [s_layer_under_btn]
    mov r13d, RGB(75,75,155)
    jmp .have
.b3off:
    lea r14, [s_layer_surf_btn]
    jmp .have
.have:
    mov edi, [rbx+BUTTON.x]
    mov esi, [rbx+BUTTON.y]
    mov edx, [rbx+BUTTON.w]
    mov ecx, [rbx+BUTTON.h]
    mov r8d, r13d
    call fill_rect_screen
    mov edi, [rbx+BUTTON.x]
    add edi, 2
    mov esi, [rbx+BUTTON.y]
    add esi, 2
    mov edx, [rbx+BUTTON.w]
    sub edx, 4
    mov ecx, 2
    mov r8d, RGB(110,125,145)
    call fill_rect_screen
    mov rdi, r14
    call str_len
    mov r15d, eax
    mov eax, r15d
    imul eax, eax, 12
    sub eax, 2
    mov ecx, [rbx+BUTTON.w]
    sub ecx, eax
    sar ecx, 1
    add ecx, [rbx+BUTTON.x]
    mov edi, ecx
    mov esi, [rbx+BUTTON.y]
    mov eax, [rbx+BUTTON.h]
    sub eax, 14
    sar eax, 1
    add esi, eax
    mov rdx, r14
    mov ecx, 2
    mov r8d, RGB(238,238,232)
    call draw_text
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ===============================================================
; draw_diamond_world(edi=cx, esi=cy, edx=color)
; ===============================================================
draw_diamond_world:
    push rbx
    mov ebx, edi                ; cx
    mov r8d, -16                ; dy
.row:
    cmp r8d, 16
    jg .done
    mov r9d, r8d
    test r9d, r9d
    jge .abs_ok
    neg r9d
.abs_ok:
    shl r9d, 1
    mov r10d, 32
    sub r10d, r9d               ; half width
    mov r11d, esi
    add r11d, r8d               ; y
    cmp r11d, 0
    jl .next
    cmp r11d, ISO_TEX_H
    jge .next
    mov eax, ebx
    sub eax, r10d               ; x0
    mov ecx, ebx
    add ecx, r10d               ; x1
    cmp ecx, 0
    jl .next
    cmp eax, ISO_TEX_W
    jge .next
    test eax, eax
    jge .x0ok
    xor eax, eax
.x0ok:
    cmp ecx, ISO_TEX_W-1
    jle .x1ok
    mov ecx, ISO_TEX_W-1
.x1ok:
    cmp ecx, eax
    jl .next
    mov r10d, eax               ; x0
    sub ecx, eax
    inc ecx                     ; count
    imul r11d, ISO_TEX_W*4
    lea rdi, [world_buf]
    add rdi, r11
    lea rdi, [rdi + r10*4]
    mov eax, edx
    rep stosd
.next:
    inc r8d
    jmp .row
.done:
    pop rbx
    ret

; ===============================================================
; rebuild_world() : rasterise terrain or underground into world_buf
; ===============================================================
rebuild_world:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    lea rdi, [world_buf]
    mov eax, RGB(10,12,16)
    mov ecx, ISO_TEX_W*ISO_TEX_H
    rep stosd
    lea rbp, [surf_colors]
    mov r14d, [ui_show_under]
    test r14d, r14d
    jz .tbl_ok
    lea rbp, [under_colors]
.tbl_ok:
    xor r13d, r13d              ; ty
.ty:
    mov eax, r13d
    imul eax, GRID_W
    mov ebx, eax                ; idx = ty*GRID_W
    xor r12d, r12d              ; tx
.tx:
    lea rax, [terrain]
    test r14d, r14d
    jz .src_ok
    lea rax, [under_tiles]
.src_ok:
    movzx edx, byte [rax+rbx]   ; tile id
    mov ecx, r12d
    add ecx, r13d
    and ecx, 1
    shl edx, 1
    add edx, ecx
    mov edx, [rbp+rdx*4]        ; color
    mov eax, r12d
    sub eax, r13d
    shl eax, 5
    add eax, ISO_OX             ; sx
    mov ecx, r12d
    add ecx, r13d
    shl ecx, 4
    add ecx, ISO_OY+16          ; sy
    mov edi, eax
    mov esi, ecx
    call draw_diamond_world
    inc ebx
    inc r12d
    cmp r12d, GRID_W
    jb .tx
    inc r13d
    cmp r13d, GRID_H
    jb .ty
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; ===============================================================
; blit_view() : copy the camera view from world_buf into screen_buf
; ===============================================================
blit_view:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov eax, [cam_x]
    test eax, eax
    jge .sx_pos
    xor r12d, r12d              ; src_x
    mov r13d, eax
    neg r13d                    ; dst_x
    jmp .sx_done
.sx_pos:
    mov r12d, eax
    xor r13d, r13d
.sx_done:
    mov r14d, VIEW_W
    sub r14d, r13d
    mov eax, ISO_TEX_W
    sub eax, r12d
    cmp r14d, eax
    jle .w_ok
    mov r14d, eax
.w_ok:
    cmp r14d, 0
    jle .done
    mov eax, [cam_y]
    test eax, eax
    jge .sy_pos
    xor ebx, ebx                ; src_y
    mov r15d, eax
    neg r15d                    ; dst_y
    jmp .sy_done
.sy_pos:
    mov ebx, eax
    xor r15d, r15d
.sy_done:
    mov ebp, VIEW_H
    sub ebp, r15d
    mov eax, ISO_TEX_H
    sub eax, ebx
    cmp ebp, eax
    jle .h_ok
    mov ebp, eax
.h_ok:
    cmp ebp, 0
    jle .done
    mov eax, ebx
    imul eax, ISO_TEX_W*4
    mov edx, r12d
    shl edx, 2
    add eax, edx
    lea rsi, [world_buf]
    add rsi, rax
    mov eax, r15d
    imul eax, WIN_W*4
    mov edx, r13d
    shl edx, 2
    add eax, edx
    lea rdi, [screen_buf]
    add rdi, rax
.row:
    test ebp, ebp
    jle .done
    mov ecx, r14d
    rep movsd
    mov eax, ISO_TEX_W
    sub eax, r14d
    shl eax, 2
    add rsi, rax
    mov eax, WIN_W
    sub eax, r14d
    shl eax, 2
    add rdi, rax
    dec ebp
    jmp .row
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ===============================================================
; draw_food() : dynamic food markers (surface view)
; ===============================================================
draw_food:
    push rbx
    push r12
    push r13
    push r14
    push r15
    xor r13d, r13d              ; ty
.ty:
    xor r12d, r12d              ; tx
.tx:
    mov eax, r13d
    imul eax, GRID_W
    add eax, r12d
    lea rcx, [food_qty]
    movzx ebx, byte [rcx+rax]
    test ebx, ebx
    jz .next
    mov eax, r12d
    sub eax, r13d
    shl eax, 5
    add eax, ISO_OX
    mov edx, r12d
    add edx, r13d
    shl edx, 4
    add edx, ISO_OY+16
    sub eax, [cam_x]
    sub edx, [cam_y]
    cmp eax, 0
    jl .next
    cmp eax, VIEW_W
    jge .next
    cmp edx, 0
    jl .next
    cmp edx, VIEW_H
    jge .next
    mov r14d, ebx
    shr r14d, 5
    add r14d, 3                 ; size 3..10
    mov r15d, ebx
    shr r15d, 2
    add r15d, 140               ; r
    mov ecx, ebx
    shr ecx, 1
    add ecx, 160                ; g
    cmp ecx, 255
    jle .g_ok
    mov ecx, 255
.g_ok:
    shl ecx, 8
    mov r8d, 0xFF000000 | (40 << 16)
    or r8d, ecx
    or r8d, r15d
    mov r15d, r14d
    shr r15d, 1
    mov edi, eax
    sub edi, r15d
    mov esi, edx
    sub esi, r15d
    mov edx, r14d
    mov ecx, r14d
    call fill_rect_screen
.next:
    inc r12d
    cmp r12d, GRID_W
    jb .tx
    inc r13d
    cmp r13d, GRID_H
    jb .ty
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ===============================================================
; draw_under_fx() : animated chamber highlights (underground view)
; ===============================================================
draw_under_fx:
    push rbx
    push r12
    push r13
    push r14
    push r15
    xor r13d, r13d              ; ty
.ty:
    xor r12d, r12d              ; tx
.tx:
    mov eax, r13d
    imul eax, GRID_W
    add eax, r12d
    lea rcx, [under_tiles]
    movzx ebx, byte [rcx+rax]
    cmp ebx, U_QUEEN
    je .special
    cmp ebx, U_BROOD
    je .special
    cmp ebx, U_STORAGE
    jne .next
.special:
    mov eax, r12d
    sub eax, r13d
    shl eax, 5
    add eax, ISO_OX
    mov edx, r12d
    add edx, r13d
    shl edx, 4
    add edx, ISO_OY+16
    sub eax, [cam_x]
    sub edx, [cam_y]
    cmp eax, 0
    jl .next
    cmp eax, VIEW_W
    jge .next
    cmp edx, 0
    jl .next
    cmp edx, VIEW_H
    jge .next
    mov r14d, eax               ; vx
    mov r15d, edx               ; vy
    mov ecx, [sim_ticks]
    shr ecx, 2
    and ecx, 7                  ; pulse 0..7
    cmp ebx, U_QUEEN
    je .queen
    cmp ebx, U_BROOD
    je .brood
    ; storage
    mov r8d, RGB(230,180,70)
    jmp .size_common
.queen:
    mov r8d, RGB(235,95,195)
    jmp .size_common
.brood:
    mov r8d, RGB(245,238,190)
.size_common:
    mov r10d, 4
    add r10d, ecx
    mov edi, r14d
    mov eax, r10d
    shr eax, 1
    sub edi, eax
    mov esi, r15d
    sub esi, eax
    mov edx, r10d
    mov ecx, r10d
    call fill_rect_screen
.next:
    inc r12d
    cmp r12d, GRID_W
    jb .tx
    inc r13d
    cmp r13d, GRID_H
    jb .ty
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ===============================================================
; draw_ants() : surface ants with orientation and food dot
; ===============================================================
draw_ants:
    push rbx
    push r12
    push r13
    push r14
    push r15
    xor r12d, r12d              ; i
.loop:
    cmp r12d, [ant_count]
    jae .done
    mov eax, r12d
    imul eax, ANT_size
    lea rbx, [ants]
    add rbx, rax
    cmp dword [rbx+ANT.alive], 0
    je .next
    mov eax, [rbx+ANT.x8]
    mov edx, [rbx+ANT.y8]
    mov ecx, eax
    sub ecx, edx
    shl ecx, 2
    add ecx, ISO_OX
    add eax, edx
    shl eax, 1
    add eax, ISO_OY
    sub ecx, [cam_x]
    sub eax, [cam_y]
    cmp ecx, 4
    jl .next
    cmp ecx, VIEW_W-4
    jge .next
    cmp eax, 8
    jl .next
    cmp eax, VIEW_H-4
    jge .next
    mov r13d, ecx               ; vx
    mov r14d, eax               ; vy
    mov eax, [rbx+ANT.state]
    lea rcx, [ant_colors]
    mov r8d, [rcx+rax*4]
    mov edi, r13d
    sub edi, 2
    mov esi, r14d
    sub esi, 2
    mov edx, 4
    mov ecx, 4
    call fill_rect_screen
    mov eax, [rbx+ANT.dir]
    lea rcx, [dir_dx8]
    movsx edx, byte [rcx+rax]   ; dx
    lea rcx, [dir_dy8]
    movsx ecx, byte [rcx+rax]   ; dy
    mov eax, edx
    sub eax, ecx
    add eax, r13d
    sub eax, 1
    mov edi, eax
    mov eax, edx
    add eax, ecx
    add eax, r14d
    sub eax, 1
    mov esi, eax
    mov eax, [rbx+ANT.state]
    lea rcx, [ant_colors]
    mov r8d, [rcx+rax*4]
    mov edx, 2
    mov ecx, 2
    call fill_rect_screen
    cmp dword [rbx+ANT.carrying], 0
    je .next
    mov edi, r13d
    sub edi, 1
    mov esi, r14d
    sub esi, 6
    mov edx, 2
    mov ecx, 2
    mov r8d, RGB(255,240,150)
    call fill_rect_screen
.next:
    inc r12d
    jmp .loop
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ===============================================================
; draw_phero_overlay() : food (green) / nest (blue) field markers
; ===============================================================
draw_phero_overlay:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    xor r13d, r13d              ; ty
.ty:
    xor r12d, r12d              ; tx
.tx:
    mov eax, r13d
    imul eax, GRID_W
    add eax, r12d
    lea rcx, [phero_food]
    movzx ebx, word [rcx+rax*2] ; vf
    lea rcx, [phero_nest]
    movzx edx, word [rcx+rax*2] ; vn
    cmp ebx, 512
    jae .draw
    cmp edx, 512
    jb .next
.draw:
    mov [rsp], edx
    mov eax, r12d
    sub eax, r13d
    shl eax, 5
    add eax, ISO_OX
    sub eax, [cam_x]
    mov r14d, eax               ; vx
    mov ecx, r12d
    add ecx, r13d
    shl ecx, 4
    add ecx, ISO_OY+16
    sub ecx, [cam_y]
    mov r15d, ecx               ; vy
    cmp r14d, 0
    jl .next
    cmp r14d, VIEW_W
    jge .next
    cmp r15d, 0
    jl .next
    cmp r15d, VIEW_H
    jge .next
    ; ---- food marker (left)
    cmp ebx, 512
    jb .nest
    mov eax, ebx
    shr eax, 14
    add eax, 4
    mov [rsp+4], eax            ; size
    mov r9d, ebx
    shr r9d, 4
    add r9d, 64
    cmp r9d, 255
    jle .fb
    mov r9d, 255
.fb:
    mov r8d, 0xFF000000 | (40 << 16) | 40
    shl r9d, 8
    or r8d, r9d
    mov edi, r14d
    sub edi, 10
    mov esi, r15d
    mov eax, [rsp+4]
    shr eax, 1
    sub esi, eax
    mov edx, [rsp+4]
    mov ecx, edx
    call fill_rect_screen
.nest:
    mov eax, [rsp]
    cmp eax, 512
    jb .next
    mov ecx, eax
    shr ecx, 14
    add ecx, 4
    mov [rsp+4], ecx
    mov r9d, eax
    shr r9d, 4
    add r9d, 64
    cmp r9d, 255
    jle .nb
    mov r9d, 255
.nb:
    mov r8d, 0xFF000000 | 40
    mov edx, r9d
    shl edx, 16
    or r8d, edx
    shr r9d, 2
    shl r9d, 8
    or r8d, r9d
    mov edi, r14d
    add edi, 1
    mov esi, r15d
    mov ecx, [rsp+4]
    mov eax, ecx
    shr eax, 1
    sub esi, eax
    mov edx, ecx
    call fill_rect_screen
.next:
    inc r12d
    cmp r12d, GRID_W
    jb .tx
    inc r13d
    cmp r13d, GRID_H
    jb .ty
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ===============================================================
; render_frame()
; ===============================================================
render_frame:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    ; locals: [rsp]=food_left, [rsp+4..19]=state counts

    cmp dword [ui_world_dirty], 0
    je .world_ok
    call rebuild_world
    mov dword [ui_world_dirty], 0
.world_ok:
    lea rdi, [screen_buf]
    mov eax, RGB(10,12,16)
    mov ecx, WIN_W*WIN_H
    rep stosd
    call blit_view

    ; ---- gather counters used by the panel
    call count_food_total
    mov [rsp], eax
    mov dword [rsp+4], 0
    mov dword [rsp+8], 0
    mov dword [rsp+12], 0
    mov dword [rsp+16], 0
    xor ecx, ecx
.ant_loop:
    cmp ecx, [ant_count]
    jae .ant_done
    mov eax, ecx
    imul eax, ANT_size
    lea rbx, [ants]
    mov edx, [rbx+rax+ANT.state]
    cmp edx, ST_UNLOAD
    ja .ant_next
    inc dword [rsp+4+rdx*4]
.ant_next:
    inc ecx
    jmp .ant_loop
.ant_done:

    ; ---- world content
    cmp dword [ui_show_under], 0
    jne .under_view
    cmp dword [ui_show_phero], 0
    je .no_phero
    call draw_phero_overlay
.no_phero:
    call draw_food
    call draw_ants
    jmp .content_done
.under_view:
    call draw_under_fx
.content_done:

    ; ---- UI backgrounds
    mov edi, VIEW_W
    xor esi, esi
    mov edx, WIN_W-VIEW_W
    mov ecx, VIEW_H
    mov r8d, RGB(24,28,38)
    call fill_rect_screen
    xor edi, edi
    mov esi, BAR_Y
    mov edx, WIN_W
    mov ecx, WIN_H-BAR_Y
    mov r8d, RGB(16,18,24)
    call fill_rect_screen
    ; separators
    mov edi, VIEW_W-2
    xor esi, esi
    mov edx, 2
    mov ecx, VIEW_H
    mov r8d, RGB(70,150,150)
    call fill_rect_screen
    xor edi, edi
    mov esi, BAR_Y-2
    mov edx, VIEW_W
    mov ecx, 2
    mov r8d, RGB(70,150,150)
    call fill_rect_screen

    ; ---- panel title
    mov edi, 976
    mov esi, 24
    lea rdx, [s_title]
    mov ecx, 2
    mov r8d, RGB(110,220,200)
    call draw_text
    mov edi, 976
    mov esi, 48
    lea rdx, [s_sub]
    mov ecx, 1
    mov r8d, RGB(150,160,180)
    call draw_text

    ; ---- stats
    mov edi, 976
    mov esi, 84
    lea rdx, [s_food]
    mov ecx, [food_stored]
    mov r8d, RGB(220,225,235)
    call draw_stat
    mov edi, 976
    mov esi, 112
    lea rdx, [s_deliv]
    mov ecx, [deliveries]
    mov r8d, RGB(220,225,235)
    call draw_stat
    mov edi, 976
    mov esi, 140
    lea rdx, [s_fleft]
    mov ecx, [rsp]
    mov r8d, RGB(220,225,235)
    call draw_stat
    mov edi, 976
    mov esi, 168
    lea rdx, [s_deaths]
    mov ecx, [ant_deaths]
    mov r8d, RGB(220,225,235)
    call draw_stat
    mov edi, 976
    mov esi, 196
    lea rdx, [s_ticks]
    mov ecx, [sim_ticks]
    mov r8d, RGB(220,225,235)
    call draw_stat
    mov edi, 976
    mov esi, 224
    lea rdx, [s_fps]
    mov ecx, [ui_fps]
    mov r8d, RGB(220,225,235)
    call draw_stat
    mov edi, 976
    mov esi, 252
    lea rdx, [s_ants]
    mov ecx, [ant_count]
    mov r8d, RGB(220,225,235)
    call draw_stat
    mov edi, 976
    mov esi, 280
    lea rdx, [s_births]
    mov ecx, [ants_born]
    mov r8d, RGB(220,225,235)
    call draw_stat

    ; ---- colony breakdown
    mov edi, 976
    mov esi, 314
    lea rdx, [s_colony]
    mov ecx, 2
    mov r8d, RGB(240,205,110)
    call draw_text
    mov edi, 976
    mov esi, 342
    lea rdx, [s_search]
    mov ecx, [rsp+4]
    mov r8d, RGB(205,210,220)
    call draw_stat
    mov edi, 976
    mov esi, 370
    lea rdx, [s_collect]
    mov ecx, [rsp+8]
    mov r8d, RGB(205,210,220)
    call draw_stat
    mov edi, 976
    mov esi, 398
    lea rdx, [s_return]
    mov ecx, [rsp+12]
    mov r8d, RGB(205,210,220)
    call draw_stat
    mov edi, 976
    mov esi, 426
    lea rdx, [s_unload]
    mov ecx, [rsp+16]
    mov r8d, RGB(205,210,220)
    call draw_stat

    ; ---- status lines
    mov edi, 976
    mov esi, 482
    lea rdx, [s_phero_off]
    mov r8d, RGB(140,150,165)
    cmp dword [ui_show_phero], 0
    je .ph_text
    lea rdx, [s_phero_on]
    mov r8d, RGB(100,220,140)
.ph_text:
    mov ecx, 2
    call draw_text

    mov edi, 976
    mov esi, 510
    lea rdx, [s_layer_surf]
    mov r8d, RGB(140,150,165)
    cmp dword [ui_show_under], 0
    je .ly_text
    lea rdx, [s_layer_under]
    mov r8d, RGB(150,150,240)
.ly_text:
    mov ecx, 2
    call draw_text

    mov edi, 976
    mov esi, 538
    lea rdx, [s_running]
    mov r8d, RGB(120,210,140)
    cmp dword [ui_paused], 0
    je .md_text
    lea rdx, [s_paused]
    mov r8d, RGB(240,160,80)
.md_text:
    mov ecx, 2
    call draw_text

    ; ---- buttons
    xor edi, edi
    call draw_button
    mov edi, 1
    call draw_button
    mov edi, 2
    call draw_button
    mov edi, 3
    call draw_button
    mov edi, 4
    call draw_button

    ; ---- upload + present
    mov rdi, [tex_ptr]
    xor esi, esi
    lea rdx, [screen_buf]
    mov ecx, WIN_W*4
    call SDL_UpdateTexture wrt ..plt
    mov rdi, [ren_ptr]
    call SDL_RenderClear wrt ..plt
    mov rdi, [ren_ptr]
    mov rsi, [tex_ptr]
    xor edx, edx
    xor ecx, ecx
    call SDL_RenderCopy wrt ..plt
    mov rdi, [ren_ptr]
    call SDL_RenderPresent wrt ..plt

    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
