; FORMIC / Vitsika — rendering/render.asm
; SDL2 presentation layer. The game is rasterised into a software 32-bit
; framebuffer (SDL_PIXELFORMAT_ABGR8888 => in-memory bytes R,G,B,A) and
; pushed to a streaming texture once per frame.

default rel
%include "include/constants.inc"
%include "include/macros.inc"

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

extern ui_world_dirty
extern ui_show_under
extern ui_show_phero
extern ui_paused
extern ui_speed
extern ui_fps
extern ui_fps
extern cam_x
extern cam_y

global render_init
global render_shutdown
global render_frame

section .rodata
win_title: db "Vitsika - FORMIC", 0

section .bss
alignb 8
win_ptr: resq 1
ren_ptr: resq 1
tex_ptr: resq 1
alignb 16
screen_buf: resd WIN_W*WIN_H
world_buf:  resd ISO_TEX_W*ISO_TEX_H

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
; render_frame()
; ===============================================================
render_frame:
    push rbx
    ; clear framebuffer
    lea rdi, [screen_buf]
    mov eax, 0xFF201810
    mov ecx, WIN_W*WIN_H
    rep stosd

    ; upload + present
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
