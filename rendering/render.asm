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
%include "assets/assets.inc"
%include "assets/ants.inc"
%include "assets/decor.inc"
%include "assets/terrain.inc"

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
extern food_kind
extern rain_level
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
global render_compose
global pick_tile
global hmap
extern hud_blocks
extern ui_feed_mode
extern ui_mouse_x
extern ui_mouse_y
extern drop_active
extern drop_idx
extern drop_left
global fill_rect_screen
global screen_buf
extern hud_draw
extern draw_icon_full
extern sprite_blit
extern decor_blit
extern fill_rect_a
extern draw_badge
extern occ
extern corpse
global world_buf

section .rodata

win_title: db "Vitsika - FORMIC", 0

; ---- UI strings -------------------------------------------------------
s_title:          db "VITSIKA", 0
s_sub:            db "SIMULATEUR DE FOURMILIERE", 0
s_top_colony:     db "COLONIE", 0
s_top_food:       db "NOURRITURE", 0
s_top_births:     db "NAISSANCES", 0
s_top_day:        db "JOUR", 0
s_fps:            db "FPS", 0
s_colony:         db "COLONIE", 0
s_workers:        db "OUVRIERES", 0
s_soldiers:       db "SOLDATS", 0
s_queens:         db "REINES", 0
s_health:         db "SANTE", 0
s_pct:            db "%", 0
s_activity:       db "ACTIVITE EN COURS", 0
s_act1:           db "COLLECTE DE NOURRITURE", 0
s_act2:           db "TRANSPORT VERS LA COLONIE", 0
s_act3:           db "SOINS DES LARVES", 0
s_act4:           db "CONSTRUCTION DE TUNNELS", 0
s_map:            db "CARTE", 0
s_status:         db "STATUT", 0
s_stock:          db "STOCK", 0
s_deliv:          db "LIVREES", 0
s_left:           db "RESTANT", 0
s_deaths:         db "MORTES", 0
s_births:         db "NAISS.", 0
s_ticks:          db "TICKS", 0
s_phero:          db "PHERO", 0
s_layer:          db "COUCHE", 0
s_state:          db "ETAT", 0
s_on:             db "ON", 0
s_off:            db "OFF", 0
s_surface:        db "SURFACE", 0
s_under:          db "SOUTERRAIN", 0
s_running:        db "EN COURS", 0
s_paused:         db "PAUSE", 0
s_pause:          db "PAUSE", 0
s_resume:         db "REPRENDRE", 0
s_speed_x1:       db "VITESSE X1", 0
s_speed_x2:       db "VITESSE X2", 0
s_speed_x4:       db "VITESSE X4", 0
s_phero_on_btn:   db "PHERO ON", 0
s_phero_off_btn:  db "PHERO OFF", 0
s_layer_surf_btn: db "COUCHE SOL", 0
s_layer_under_btn: db "SOUTERRAIN", 0
s_reset:          db "RESET", 0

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

; compact minimap palette (one colour per tile id)
m_surf_colors:
    dd RGB(70,112,66)    ; T_GRASS
    dd RGB(118,88,60)    ; T_SOIL
    dd RGB(112,116,126)  ; T_STONE
    dd RGB(92,126,70)    ; T_LEAF
    dd RGB(230,190,90)   ; T_NEST
m_under_colors:
    dd RGB(48,52,64)     ; U_ROCK
    dd RGB(142,112,82)   ; U_TUNNEL
    dd RGB(212,118,180)  ; U_QUEEN
    dd RGB(228,214,168)  ; U_BROOD
    dd RGB(218,166,76)   ; U_STORAGE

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
hmap: resb GRID_CELLS            ; column height per tile (map art)
sort_cnt: resd 704               ; depth-sort buckets (x8 + y8)
ant_order: resd MAX_ANTS         ; ants from back to front
draw_n: resd 1
cur_idx: resd 1
ant_sx: resd 1
ant_sy: resd 1
ant_col: resd 1
win_ptr: resq 1
ren_ptr: resq 1
tex_ptr: resq 1
alignb 16
screen_buf: resd WIN_W*WIN_H
world_buf:  resd ISO_TEX_W*ISO_TEX_H
num_buf:    resb 32
clock_buf:  resb 16

section .rodata
align 16
terrain_tex: incbin "assets/terrain_tex.bin"
section .text

; ---------------------------------------------------------------
; elev_at(edi = x8, esi = y8) -> eax = ground height at an ant position
; bilinear blend of the four surrounding tile-centre heights, so ants
; walk smoothly down into pits instead of jumping.
; ---------------------------------------------------------------
elev_at:
    lea eax, [rdi-4]
    mov r8d, eax
    sar eax, 3
    and r8d, 7                      ; ax
    lea ecx, [rsi-4]
    mov r9d, ecx
    sar ecx, 3
    and r9d, 7                      ; ay
    mov edx, eax
    inc edx
    mov r10d, ecx
    inc r10d
    test eax, eax
    jns .a
    xor eax, eax
.a: cmp eax, GRID_W-1
    jle .b
    mov eax, GRID_W-1
.b: cmp edx, GRID_W-1
    jle .c
    mov edx, GRID_W-1
.c: test edx, edx
    jns .d
    xor edx, edx
.d: test ecx, ecx
    jns .e
    xor ecx, ecx
.e: cmp ecx, GRID_H-1
    jle .f
    mov ecx, GRID_H-1
.f: cmp r10d, GRID_H-1
    jle .g
    mov r10d, GRID_H-1
.g: test r10d, r10d
    jns .h
    xor r10d, r10d
.h: imul ecx, GRID_W
    imul r10d, GRID_W
    lea rsi, [hmap]
    add rcx, rsi
    add r10, rsi
    movzx edi, byte [rcx+rax]
    movzx r11d, byte [rcx+rdx]
    movzx ecx, byte [r10+rax]
    movzx edx, byte [r10+rdx]
    mov eax, 8
    sub eax, r8d
    mov r10d, eax                   ; 8-ax
    imul edi, r10d
    imul ecx, r10d
    imul r11d, r8d
    imul edx, r8d
    add edi, r11d                   ; top edge x8
    add ecx, edx                    ; bottom edge x8
    mov eax, 8
    sub eax, r9d
    imul edi, eax
    imul ecx, r9d
    add edi, ecx
    mov eax, edi
    shr eax, 6
    ret

; ---------------------------------------------------------------
; draw_face(edi = diamond centre x, esi = diamond centre y (already
;           raised), edx = face height, ecx = side 0 left / 1 right,
;           r8d = depth of the face top (strata origin))
; Earth wall under one lower edge of a column. Every pixel is shaded from
; the continuous grain/blotch textures + the depth strata, with a light lip
; on the top edge and ambient occlusion at the foot.
; ---------------------------------------------------------------
draw_face:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12d, edi
    mov r13d, esi
    mov r14d, edx                   ; face height
    mov r15d, ecx                   ; side
    mov ebx, r8d                    ; depth origin
    xor r9d, r9d                    ; i = 0..31
.col:
    cmp r9d, 32
    jae .done
    mov eax, r9d
    shr eax, 1
    test r15d, r15d
    jnz .right
    lea r10d, [r12+r9-32]           ; x
    lea r11d, [r13+rax]             ; y of the top edge
    jmp .have
.right:
    lea r10d, [r12+r9]
    lea r11d, [r13+16]
    sub r11d, eax
.have:
    cmp r10d, 0
    jl .next
    cmp r10d, ISO_TEX_W
    jge .next
    xor ecx, ecx                    ; k
.row:
    cmp ecx, r14d
    jae .next
    lea esi, [r11+rcx]              ; pixel y
    cmp esi, 0
    jl .rn
    cmp esi, ISO_TEX_H
    jge .next
    mov edx, esi
    and edx, 255
    shl edx, 8
    mov edi, r10d
    and edi, 255
    add edx, edi
    lea r8, [terrain_tex+TEX_GRAIN_OFF]
    movzx edx, byte [r8+rdx]        ; grain
    mov eax, esi
    and eax, 511
    shl eax, 9
    mov edi, r10d
    and edi, 511
    add eax, edi
    lea r8, [terrain_tex+TEX_BLOTCH_OFF]
    movzx eax, byte [r8+rax]        ; blotch
    shr eax, 5
    lea edi, [rbx+rcx]
    add edi, eax
    and edi, 63
    lea r8, [terrain_tex+TEX_STRATA_OFF]
    movzx edi, byte [r8+rdi]        ; strata
    sub edx, 128
    sar edx, 1
    add edi, edx                    ; idx = strata + grain/2
    mov edx, r14d                   ; ambient occlusion near the foot
    dec edx
    sub edx, ecx
    cmp edx, 6
    jge .noao
    mov eax, 6
    sub eax, edx
    imul eax, eax, 11
    sub edi, eax
.noao:
    test ecx, ecx                   ; light lip on the top edge
    jnz .nolip
    add edi, 46
.nolip:
    test edi, edi
    jns .c1
    xor edi, edi
.c1:
    cmp edi, 255
    jle .c2
    mov edi, 255
.c2:
    mov eax, RAMP_WALL_L
    test r15d, r15d
    jz .rp
    mov eax, RAMP_WALL_R
.rp:
    shl eax, 10
    lea r8, [terrain_tex+TEX_RAMPS_OFF]
    add r8, rax
    mov eax, [r8+rdi*4]
    mov edx, esi
    imul edx, ISO_TEX_W
    add edx, r10d
    lea rdi, [world_buf]
    mov [rdi+rdx*4], eax
.rn:
    inc ecx
    jmp .row
.next:
    inc r9d
    jmp .col
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ---------------------------------------------------------------
; draw_diamond_tex(edi = centre x, esi = centre y, edx = ramp 0..4)
; Top face of a column, shaded per pixel from continuous world-space noise
; so tile borders disappear (no per-tile colour).
; ---------------------------------------------------------------
draw_diamond_tex:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    mov ebx, edi                    ; cx
    mov r15d, esi                   ; cy
    shl edx, 10
    lea r14, [terrain_tex+TEX_RAMPS_OFF]
    add r14, rdx                    ; ramp base
    lea r10, [terrain_tex+TEX_GRAIN_OFF]
    lea r11, [terrain_tex+TEX_BLOTCH_OFF]
    mov r12d, -16                   ; dy
.row:
    cmp r12d, 16
    jg .done
    mov eax, r12d
    test eax, eax
    jge .a
    neg eax
.a: shl eax, 1
    mov r13d, 32
    sub r13d, eax                   ; half width
    lea ebp, [r15+r12]              ; y
    cmp ebp, 0
    jl .nr
    cmp ebp, ISO_TEX_H
    jge .nr
    mov r8d, ebx
    sub r8d, r13d                   ; x0
    lea r9d, [rbx+r13]              ; x1
    test r8d, r8d
    jns .x0
    xor r8d, r8d
.x0:
    cmp r9d, ISO_TEX_W-1
    jle .x1
    mov r9d, ISO_TEX_W-1
.x1:
    cmp r9d, r8d
    jl .nr
    mov eax, ebp
    imul eax, ISO_TEX_W*4
    lea rdi, [world_buf]
    add rdi, rax
.px:
    mov eax, ebp
    and eax, 255
    shl eax, 8
    mov ecx, r8d
    and ecx, 255
    add eax, ecx
    movzx edx, byte [r10+rax]       ; grain
    mov eax, ebp
    and eax, 511
    shl eax, 9
    mov ecx, r8d
    and ecx, 511
    add eax, ecx
    movzx eax, byte [r11+rax]       ; blotch
    lea eax, [rax*4+rax]            ; 5 * blotch
    lea edx, [rdx*2+rdx]            ; 3 * grain
    add eax, edx
    shr eax, 3                      ; 0..255
    mov eax, [r14+rax*4]
    mov [rdi+r8*4], eax
    inc r8d
    cmp r8d, r9d
    jle .px
.nr:
    inc r12d
    jmp .row
.done:
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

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
    push r15
    sub rsp, 24                     ; [rsp]=elevated cy [rsp+4]=sx [rsp+8]=h
    lea rdi, [world_buf]
    mov eax, RGB(10,12,16)
    mov ecx, ISO_TEX_W*ISO_TEX_H
    rep stosd

    ; ---- pass 1: column heights -------------------------------------------------
    xor ebx, ebx
.h1:
    lea rax, [terrain]
    movzx ecx, byte [rax+rbx]
    lea rax, [under_tiles]
    movzx edx, byte [rax+rbx]
    mov eax, MA_SURF
    cmp ecx, T_STONE
    jne .not_stone
    add eax, MA_STONE
    jmp .hs
.not_stone:
    cmp ecx, T_NEST
    je .bush
    cmp ecx, T_LEAF
    je .bush
    cmp edx, U_ROCK
    je .hs
    mov eax, MA_CHAMBER
    cmp edx, U_TUNNEL
    jne .hs
    mov eax, MA_TUNNEL
    jmp .hs
.bush:
    add eax, MA_BUSH
.hs:
    lea rcx, [hmap]
    mov [rcx+rbx], al
    inc ebx
    cmp ebx, GRID_CELLS
    jb .h1

    ; ---- pass 2: columns, back to front ---------------------------------------
    xor r13d, r13d                  ; ty
.ty:
    xor r12d, r12d                  ; tx
.tx:
    mov eax, r13d
    imul eax, GRID_W
    add eax, r12d
    mov ebx, eax                    ; idx
    lea rcx, [hmap]
    movzx ebp, byte [rcx+rbx]       ; h
    mov eax, r12d
    sub eax, r13d
    shl eax, 5
    add eax, ISO_OX
    mov r14d, eax                   ; sx
    mov eax, r12d
    add eax, r13d
    shl eax, 4
    add eax, ISO_OY+16
    sub eax, ebp
    mov r15d, eax                   ; raised centre y
    ; left face: neighbour (tx, ty+1)
    mov eax, -MA_SLAB
    lea edx, [r13+1]
    cmp edx, GRID_H
    jae .lf
    imul edx, GRID_W
    add edx, r12d
    movzx eax, byte [rcx+rdx]
.lf:
    mov edx, ebp
    sub edx, eax                    ; face height
    jle .no_left
    mov edi, r14d
    mov esi, r15d
    xor ecx, ecx
    mov r8d, 64+MA_SURF
    sub r8d, ebp
    call draw_face
.no_left:
    ; right face: neighbour (tx+1, ty)
    lea rcx, [hmap]
    mov eax, -MA_SLAB
    lea edx, [r12+1]
    cmp edx, GRID_W
    jae .rf
    mov edx, r13d
    imul edx, GRID_W
    lea edx, [rdx+r12+1]
    movzx eax, byte [rcx+rdx]
.rf:
    mov edx, ebp
    sub edx, eax
    jle .no_right
    mov edi, r14d
    mov esi, r15d
    mov ecx, 1
    mov r8d, 64+MA_SURF
    sub r8d, ebp
    call draw_face
.no_right:
    ; top face: continuous texture; carved tiles use their own floor ramp.
    ; Underground view: the surface is peeled away, rock shows as solid earth.
    cmp dword [ui_show_under], 0
    jne .top_under
    xor edx, edx
    lea rcx, [terrain]
    cmp byte [rcx+rbx], T_GRASS
    jne .tex
    lea rcx, [under_tiles]
    movzx edx, byte [rcx+rbx]
    jmp .tex
.top_under:
    lea rcx, [under_tiles]
    movzx edx, byte [rcx+rbx]
    test edx, edx
    jnz .tex
    mov edx, RAMP_SOIL
.tex:
    cmp edx, U_ROOM                 ; room floors use ramp RAMP_ROOM (ids 5.. are walls / soil)
    jne .tex2
    mov edx, RAMP_ROOM
.tex2:
    mov edi, r14d
    mov esi, r15d
    call draw_diamond_tex
    ; ---- decor standing on this column (pivot slightly below the tile centre)
    lea rcx, [terrain]
    movzx edx, byte [rcx+rbx]
    mov eax, r12d
    imul eax, 7
    mov ecx, r13d
    imul ecx, 13
    add eax, ecx                    ; hash
    mov r8d, eax
    mov [rsp+8], eax
    cmp dword [ui_show_under], 0   ; underground view: only the chamber contents
    jne .d3
    cmp edx, T_NEST
    jne .d1
    mov edx, DECOR_MOUND
    jmp .put
.d1:
    cmp edx, T_STONE
    jne .d2
    mov eax, r8d
    xor edx, edx
    mov ecx, 3
    div ecx
    lea edx, [rdx+DECOR_ROCK0]
    jmp .put
.d2:
    cmp edx, T_LEAF
    jne .d3
    mov edx, r8d
    and edx, 1
    add edx, DECOR_BUSH0
    jmp .put
.d3:
.d3:
    ; chamber contents: eggs on brood tiles, grain in the store (one tile in three)
    lea rcx, [under_tiles]
    movzx edx, byte [rcx+rbx]
    mov eax, r8d
    xor ecx, ecx
    push rdx
    xor edx, edx
    mov ecx, 3
    div ecx                         ; edx = hash mod 3
    mov eax, edx
    pop rdx
    test eax, eax
    jnz .d5
    cmp edx, U_BROOD
    jne .d4
    mov edx, DECOR_EGGS
    jmp .put
.d4:
    cmp edx, U_STORAGE
    jne .d5
    mov edx, DECOR_GRAIN
    jmp .put
.d5:
    cmp dword [ui_show_under], 0
    jne .nodecor
    ; scattered tufts and pebbles on open sand
    lea rcx, [under_tiles]
    cmp byte [rcx+rbx], U_ROCK
    jne .nodecor
    mov eax, r12d
    imul eax, 31
    mov ecx, r13d
    imul ecx, 17
    add eax, ecx
    mov ecx, eax
    and ecx, 7
    jnz .nodecor
    mov edx, DECOR_TUFT
    test eax, 8
    jz .put
    mov edx, DECOR_PEBBLES
    test eax, 16
    jz .put
    mov edx, DECOR_FLOWER
.put:
    mov edi, r14d
    lea esi, [r15+8]
    lea rcx, [world_buf]
    mov r8d, ISO_TEX_W
    mov r9d, ISO_TEX_H
    call decor_blit
.nodecor:
    inc r12d
    cmp r12d, GRID_W
    jb .tx
    inc r13d
    cmp r13d, GRID_H
    jb .ty
    jmp .out

.out:
    add rsp, 24
    pop r15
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
; draw_rain() : deterministic rain streaks (surface view only)
; ===============================================================
draw_rain:
    push rbx
    push r12
    push r13
    cmp dword [rain_level], 0
    jle .done
    mov r12d, [rain_level]
    shl r12d, 6                      ; streaks: 64 per level
    xor ebx, ebx
.loop:
    cmp ebx, r12d
    jae .done
    mov eax, ebx
    imul eax, 73
    mov ecx, [sim_ticks]
    imul ecx, 7
    add eax, ecx
    xor edx, edx
    mov ecx, VIEW_W
    div ecx
    mov edi, edx
    mov eax, ebx
    imul eax, 137
    mov ecx, [sim_ticks]
    imul ecx, 11
    add eax, ecx
    xor edx, edx
    mov ecx, VIEW_H
    div ecx
    mov esi, edx
    mov edx, 1
    mov ecx, 7
    mov r8d, RGB(165,190,215)
    call fill_rect_screen
    inc ebx
    jmp .loop
.done:
    pop r13
    pop r12
    pop rbx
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
    mov r14d, eax                  ; tile index (sprite kind lookup)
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
    mov ecx, r13d
    imul ecx, GRID_W
    add ecx, r12d
    lea rsi, [hmap]
    movzx ecx, byte [rsi+rcx]
    sub edx, ecx                 ; food lies on the ground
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
    mov edi, eax
    lea esi, [rdx+5]
    lea rcx, [food_kind]
    movzx ecx, byte [rcx+r14]
    cmp ecx, FK_INSECT
    je .spr_insect
    cmp ecx, FK_CARCASS
    je .spr_carcass
    cmp ecx, FK_FRUIT
    je .spr_fruit
    mov edx, DECOR_SEEDS_S
    cmp ebx, 40
    jb .pile
    mov edx, DECOR_SEEDS_M
    cmp ebx, 120
    jb .pile
    mov edx, DECOR_SEEDS_L
    jmp .pile
.spr_insect:
    mov edx, DECOR_INSECT
    jmp .pile
.spr_carcass:
    mov edx, DECOR_CARCASS
    jmp .pile
.spr_fruit:
    mov edx, DECOR_FRUIT
.pile:
    lea rcx, [screen_buf]
    mov r8d, WIN_W
    mov r9d, WIN_H
    call decor_blit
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
    ; the queen, large, in her chamber
    mov edi, ((QUEEN_TX-QUEEN_TY)*32+ISO_OX)-24
    sub edi, [cam_x]
    mov esi, ((QUEEN_TX+QUEEN_TY)*16+ISO_OY+16)-34
    sub esi, [cam_y]
    mov edx, ICON_ANT
    mov ecx, 2
    call draw_icon_full
    mov edi, ((QUEEN_TX-QUEEN_TY)*32+ISO_OX)-12
    sub edi, [cam_x]
    mov esi, ((QUEEN_TX+QUEEN_TY)*16+ISO_OY+16)-54
    sub esi, [cam_y]
    mov edx, ICON_CROWN
    mov ecx, 1
    call draw_icon_full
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
    ; ---- depth sort (counting sort on x8 + y8): back to front, so the ants in
    ; front hide the ones behind them consistently
    lea rdi, [sort_cnt]
    xor eax, eax
    mov ecx, 704
    rep stosd
    xor r12d, r12d
.k1:
    cmp r12d, [ant_count]
    jae .k1d
    imul eax, r12d, ANT_size
    lea rbx, [ants]
    add rbx, rax
    cmp dword [rbx+ANT.alive], 0
    je .k1n
    mov eax, [rbx+ANT.x8]
    add eax, [rbx+ANT.y8]
    lea rdx, [sort_cnt]
    inc dword [rdx+rax*4]
.k1n:
    inc r12d
    jmp .k1
.k1d:
    lea rdx, [sort_cnt]
    xor eax, eax
    xor ecx, ecx
.pf:
    cmp ecx, 704
    jae .pfd
    mov esi, [rdx+rcx*4]
    mov [rdx+rcx*4], eax
    add eax, esi
    inc ecx
    jmp .pf
.pfd:
    mov [draw_n], eax
    xor r12d, r12d
.k2:
    cmp r12d, [ant_count]
    jae .k2d
    imul eax, r12d, ANT_size
    lea rbx, [ants]
    add rbx, rax
    cmp dword [rbx+ANT.alive], 0
    je .k2n
    mov eax, [rbx+ANT.x8]
    add eax, [rbx+ANT.y8]
    lea rdx, [sort_cnt]
    mov ecx, [rdx+rax*4]
    inc dword [rdx+rax*4]
    lea rsi, [ant_order]
    mov [rsi+rcx*4], r12d
.k2n:
    inc r12d
    jmp .k2
.k2d:
    call draw_corpses
    xor r12d, r12d              ; k, position in the sorted order
.loop:
    cmp r12d, [draw_n]
    jae .done
    lea rsi, [ant_order]
    mov r9d, [rsi+r12*4]
    mov [cur_idx], r9d
    imul eax, r9d, ANT_size
    lea rbx, [ants]
    add rbx, rax
    cmp dword [rbx+ANT.alive], 0
    je .next
    cmp dword [ui_show_under], 0
    jne .want_under
    cmp dword [rbx+ANT.layer], 0    ; surface view: underground ants are out of sight
    jne .next
    jmp .shown
.want_under:
    cmp dword [rbx+ANT.layer], 1
    jne .next
.shown:
    mov eax, [rbx+ANT.x8]
    mov edx, [rbx+ANT.y8]
    mov ecx, eax
    sub ecx, edx
    shl ecx, 2
    add ecx, ISO_OX
    add eax, edx
    shl eax, 1
    add eax, ISO_OY
    push rcx
    push rax
    mov edi, [rbx+ANT.x8]
    mov esi, [rbx+ANT.y8]
    call elev_at
    mov r15d, eax
    pop rax
    pop rcx
    sub eax, r15d                ; stand on the ground, not on the base plane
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
    ; a small per-ant offset fans out ants that stand on the same tile
    cmp dword [rbx+ANT.caste], CASTE_QUEEN
    je .no_jitter
    mov eax, [cur_idx]
    imul eax, eax, 37
    and eax, 15
    sub eax, 8
    add r13d, eax
    mov eax, [cur_idx]
    imul eax, eax, 53
    shr eax, 2
    and eax, 7
    sub eax, 4
    add r14d, eax
.no_jitter:
    ; soft elliptical shadow under the ant
    lea edi, [r13-6]
    lea esi, [r14-2]
    mov edx, 12
    mov ecx, 1
    xor r8d, r8d
    mov r9d, 60
    call fill_rect_a
    lea edi, [r13-9]
    lea esi, [r14-1]
    mov edx, 18
    mov ecx, 2
    xor r8d, r8d
    mov r9d, 70
    call fill_rect_a
    lea edi, [r13-6]
    lea esi, [r14+1]
    mov edx, 12
    mov ecx, 1
    xor r8d, r8d
    mov r9d, 60
    call fill_rect_a
    ; sprite from the atlas-derived bank (P0: static idle frame, mirrored by heading)
    mov eax, [rbx+ANT.dir]
    lea rcx, [dir_dx8]
    movsx edx, byte [rcx+rax]   ; dx
    lea rcx, [dir_dy8]
    movsx ecx, byte [rcx+rax]   ; dy
    sub edx, ecx                ; screen x step sign (dx - dy)
    xor r8d, r8d
    test edx, edx
    jns .no_mirror
    mov r8d, 1                  ; heading left: mirror the right-facing sprite
.no_mirror:
    ; ---- animation: the frame follows what the ant is doing
    cmp dword [rbx+ANT.caste], CASTE_QUEEN
    je .f_queen
    mov eax, [rbx+ANT.state]
    cmp eax, ST_DIG
    jne .not_dig
    mov r10d, [rbx+ANT.age]         ; excavating: the attack cycle (head and jaws working)
    add r10d, [cur_idx]
    shr r10d, 2
    mov ecx, ANIM_ATTACK_COUNT
    mov r11d, ANIM_ATTACK_FIRST
    jmp .f_cycle
.not_dig:
    cmp eax, ST_COLLECT
    je .f_idle
    cmp eax, ST_UNLOAD
    je .f_idle
    cmp eax, ST_EAT
    je .f_idle
    cmp eax, ST_WORK
    je .f_idle
    mov r10d, [rbx+ANT.age]         ; moving: the leg cycle runs with the ant's own clock
    add r10d, [cur_idx]
    shr r10d, 1
    mov ecx, ANIM_WALK_COUNT
    mov r11d, ANIM_WALK_FIRST
    cmp dword [rbx+ANT.carrying], 0
    jne .f_carry
    cmp eax, ST_RETURN
    jne .f_cycle
    mov ecx, ANIM_RUN_COUNT         ; heading home: run cycle
    mov r11d, ANIM_RUN_FIRST
    jmp .f_cycle
.f_carry:
    mov ecx, ANIM_CARRY_COUNT       ; carrying a load: carry cycle
    mov r11d, ANIM_CARRY_FIRST
.f_cycle:
    mov eax, r10d
    xor edx, edx
    div ecx
    add edx, r11d
    jmp .f_done
.f_idle:
    mov eax, [sim_ticks]
    shr eax, 3
    add eax, [cur_idx]
    xor edx, edx
    mov ecx, ANIM_IDLE_COUNT
    div ecx
    add edx, ANIM_IDLE_FIRST
    jmp .f_done
.f_queen:
    mov edx, ANIM_SPECIAL_FIRST     ; crowned queen
.f_done:
    mov edi, r13d
    mov esi, r14d
    xor ecx, ecx                ; BANK_WORKER
    cmp dword [rbx+ANT.caste], CASTE_SOLDIER
    jne .bank_ok
    mov ecx, BANK_SOLDIER
.bank_ok:
    call sprite_blit
    cmp dword [rbx+ANT.carrying], 0
    je .next
    mov edi, r13d
    sub edi, 1
    mov esi, r14d
    sub esi, 17
    mov edx, 2
    mov ecx, 2
    mov r8d, RGB(255,240,150)
    call fill_rect_screen
.next:
    inc r12d
    jmp .loop
.done:
    call draw_badges
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; draw_corpses(): the recently dead play the *die* animation, then lie still
draw_corpses:
    push rbx
    push r12
    push r13
    push r14
    push r15
    xor r12d, r12d
.c:
    cmp r12d, CORPSE_MAX
    jae .d
    mov eax, r12d
    shl eax, 4
    lea rbx, [corpse]
    add rbx, rax
    mov eax, [rbx+12]
    test eax, eax
    jz .n
    cmp dword [ui_show_under], 0
    je .c_shown
    mov eax, [rbx+4]
    sar eax, 3
    imul eax, GRID_W
    mov edx, [rbx]
    sar edx, 3
    add eax, edx
    lea rdx, [under_tiles]
    cmp byte [rdx+rax], U_ROCK
    je .n
    mov eax, [rbx+12]
.c_shown:
    dec eax
    mov r15d, [sim_ticks]
    sub r15d, eax                   ; age of the corpse
    cmp r15d, CORPSE_TICKS
    jae .n
    mov eax, [rbx]                  ; x8
    mov edx, [rbx+4]                ; y8
    mov ecx, eax
    sub ecx, edx
    shl ecx, 2
    add ecx, ISO_OX
    add eax, edx
    shl eax, 1
    add eax, ISO_OY
    push rcx
    push rax
    mov edi, [rbx]
    mov esi, [rbx+4]
    call elev_at
    mov r13d, eax
    pop rax
    pop rcx
    sub eax, r13d
    sub ecx, [cam_x]
    sub eax, [cam_y]
    cmp ecx, 4
    jl .n
    cmp ecx, VIEW_W-4
    jge .n
    cmp eax, 8
    jl .n
    cmp eax, VIEW_H-4
    jge .n
    mov r13d, ecx
    mov r14d, eax
    mov edx, [rbx+8]
    mov ecx, edx
    shr ecx, 8                      ; caste
    and edx, 7                      ; heading
    lea rax, [dir_dx8]
    movsx esi, byte [rax+rdx]
    lea rax, [dir_dy8]
    movsx eax, byte [rax+rdx]
    sub esi, eax
    xor r8d, r8d
    test esi, esi
    jns .nm
    mov r8d, 1
.nm:
    mov eax, r15d
    xor edx, edx
    mov esi, 12                     ; 12 ticks per frame of the fall
    div esi
    cmp eax, ANIM_DIE_COUNT-1
    jbe .fr
    mov eax, ANIM_DIE_COUNT-1
.fr:
    lea edx, [rax+ANIM_DIE_FIRST]
    xor eax, eax
    cmp ecx, CASTE_SOLDIER
    jne .bank
    mov eax, BANK_SOLDIER
.bank:
    mov ecx, eax
    mov edi, r13d
    mov esi, r14d
    call sprite_blit
.n:
    inc r12d
    jmp .c
.d:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; pick_tile(edi = mouse x, esi = mouse y) -> eax = tile index under the cursor, -1 if none.
; Tiles are tested front to back against the diamond of their raised top face.
pick_tile:
    push rbx
    push r12
    push r13
    mov r12d, edi
    mov r13d, esi
    mov ebx, GRID_CELLS-1
.t:
    mov eax, ebx
    xor edx, edx
    mov ecx, GRID_W
    div ecx                     ; eax = ty, edx = tx
    mov esi, edx
    sub esi, eax
    shl esi, 5
    add esi, ISO_OX
    sub esi, [cam_x]            ; sx
    lea edi, [rdx+rax]
    shl edi, 4
    add edi, ISO_OY+16
    lea rcx, [hmap]
    movzx ecx, byte [rcx+rbx]
    sub edi, ecx
    sub edi, [cam_y]            ; sy of the top face
    mov eax, r12d
    sub eax, esi
    jns .p1
    neg eax
.p1:
    mov edx, r13d
    sub edx, edi
    jns .p2
    neg edx
.p2:
    shl eax, 4                  ; |dx| * 16 + |dy| * 32 <= 512  <=>  inside the diamond
    shl edx, 5
    add eax, edx
    cmp eax, 512
    jle .hit
    dec ebx
    jns .t
    mov eax, -1
    jmp .out
.hit:
    mov eax, ebx
.out:
    pop r13
    pop r12
    pop rbx
    ret

; draw_feed_cursor(): translucent diamond + grain icon on the tile the player would feed
draw_feed_cursor:
    push rbx
    push r12
    push r13
    push r14
    cmp dword [ui_feed_mode], 0
    je .ret
    mov edi, [ui_mouse_x]
    mov esi, [ui_mouse_y]
    call hud_blocks
    test eax, eax
    jnz .ret
    mov edi, [ui_mouse_x]
    mov esi, [ui_mouse_y]
    call pick_tile
    test eax, eax
    js .ret
    mov ebx, eax
    lea rcx, [terrain]
    cmp byte [rcx+rbx], T_STONE
    je .ret
    mov eax, ebx
    xor edx, edx
    mov ecx, GRID_W
    div ecx
    mov r12d, edx
    sub r12d, eax
    shl r12d, 5
    add r12d, ISO_OX
    sub r12d, [cam_x]           ; sx
    lea r13d, [rdx+rax]
    shl r13d, 4
    add r13d, ISO_OY+16
    lea rcx, [hmap]
    movzx ecx, byte [rcx+rbx]
    sub r13d, ecx
    sub r13d, [cam_y]           ; sy
    mov r14d, -16
.row:
    mov eax, r14d
    test eax, eax
    jns .a
    neg eax
.a: shl eax, 1
    mov edx, 32
    sub edx, eax                ; half width of this row
    mov edi, r12d
    sub edi, edx
    lea esi, [r13+r14]
    shl edx, 1
    mov ecx, 1
    mov r8d, RGB(255,214,90)
    mov r9d, 95
    call fill_rect_a
    inc r14d
    cmp r14d, 16
    jl .row
    lea edi, [r12-12]
    lea esi, [r13-14]
    mov edx, ICON_GRAIN
    mov ecx, 1
    call draw_icon_full
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; draw_drop_marker(): remaining units above the pile the player dropped
draw_drop_marker:
    cmp dword [drop_active], 0
    je .ret
    push rbx
    mov ebx, [drop_idx]
    mov eax, ebx
    xor edx, edx
    mov ecx, GRID_W
    div ecx
    mov esi, edx
    sub esi, eax
    shl esi, 5
    add esi, ISO_OX
    sub esi, [cam_x]
    lea edi, [rdx+rax]
    shl edi, 4
    add edi, ISO_OY+16
    lea rcx, [hmap]
    movzx ecx, byte [rcx+rbx]
    sub edi, ecx
    sub edi, [cam_y]
    sub edi, 30
    cmp esi, 20
    jl .out
    cmp esi, VIEW_W-20
    jge .out
    cmp edi, 4
    jl .out
    cmp edi, VIEW_H-20
    jge .out
    mov edx, [drop_left]
    xchg edi, esi               ; draw_badge(edi = x, esi = y, edx = count)
    call draw_badge
.out:
    pop rbx
.ret:
    ret

; draw_badges(): ant count above every tile holding BADGE_MIN ants or more
draw_badges:
    push rbx
    push r12
    push r13
    push r14
    xor r12d, r12d
.t:
    cmp r12d, GRID_CELLS
    jae .d
    lea rax, [occ]
    movzx ebx, byte [rax+r12]
    cmp ebx, BADGE_MIN
    jb .n
    mov eax, r12d
    xor edx, edx
    mov ecx, GRID_W
    div ecx                     ; eax = ty, edx = tx
    mov r13d, edx
    sub r13d, eax
    shl r13d, 5
    add r13d, ISO_OX
    sub r13d, [cam_x]
    lea r14d, [rdx+rax]
    shl r14d, 4
    add r14d, ISO_OY+16
    lea rcx, [hmap]
    movzx ecx, byte [rcx+r12]
    sub r14d, ecx
    sub r14d, [cam_y]
    sub r14d, 36
    cmp r13d, 18
    jl .n
    cmp r13d, VIEW_W-18
    jge .n
    cmp r14d, 0
    jl .n
    cmp r14d, VIEW_H-18
    jge .n
    mov edi, r13d
    mov esi, r14d
    mov edx, ebx
    call draw_badge
.n:
    inc r12d
    jmp .t
.d:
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
    mov eax, r13d
    imul eax, GRID_W
    add eax, r12d
    lea rdx, [hmap]
    movzx eax, byte [rdx+rax]
    sub ecx, eax                 ; markers lie on the ground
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

; ===============================================================
; render_compose() : rasterise one complete frame into screen_buf
; (no SDL calls: used directly by the screenshot tool)
; ===============================================================
render_compose:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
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
    cmp dword [ui_show_under], 0
    jne .ants_only
    cmp dword [ui_show_phero], 0
    je .no_phero
    call draw_phero_overlay
.no_phero:
    call draw_food
    call draw_rain
.ants_only:
    call draw_ants
    call draw_drop_marker
    call draw_feed_cursor
.content_done:
    call hud_draw
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ===============================================================
; render_frame() : compose + present through SDL
; ===============================================================
render_frame:
    push rbx
    call render_compose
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
    pop rbx
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
