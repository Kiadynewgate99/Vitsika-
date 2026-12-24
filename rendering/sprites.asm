; FORMIC / Vitsika — rendering/sprites.asm
; Ant sprite bank (assets/ants.bin, produced by tools/gen_ants.py from the
; animation atlas). Frames are RGBA cells of ANT_CELL_W x ANT_CELL_H pixels,
; drawn facing right; a mirrored blit gives the left-facing version.
; Layout: bank 0 = workers (dark), bank 1 = soldiers (red), ANT_FRAMES each.

default rel
%include "include/constants.inc"
%include "assets/ants.inc"
%include "assets/decor.inc"

extern screen_buf
global sprite_blit
global decor_blit

section .rodata
align 16
ants_bin: incbin "assets/ants.bin"
decor_bin: incbin "assets/decor.bin"
align 4
%include "assets/decor_tab.inc"

section .text
; sprite_blit(edi = pivot x, esi = pivot y, edx = frame, ecx = bank, r8d = mirror)
; Alpha is binary (0 / 255): opaque pixels are stored directly. Clipped to the
; screen. Clobbers rax, rdx, rcx, r9-r11.
sprite_blit:
    push rbx
    mov eax, ecx
    imul eax, ANT_FRAMES
    add eax, edx
    imul eax, ANT_CELL_W*ANT_CELL_H*4
    lea rbx, [ants_bin]
    add rbx, rax
    xor r9d, r9d                    ; row
.row:
    cmp r9d, ANT_CELL_H
    jae .done
    mov eax, esi
    sub eax, ANT_PIVOT_Y
    add eax, r9d                    ; screen y
    cmp eax, WIN_H
    jae .next_row
    imul eax, WIN_W
    lea r11, [screen_buf]
    lea r11, [r11+rax*4]
    xor r10d, r10d                  ; destination column
.col:
    cmp r10d, ANT_CELL_W
    jae .next_row
    mov ecx, r10d
    test r8d, r8d
    jz .nm
    mov ecx, ANT_CELL_W-1
    sub ecx, r10d                   ; mirrored source column
.nm:
    mov eax, r9d
    imul eax, ANT_CELL_W
    add eax, ecx
    mov edx, [rbx+rax*4]
    test edx, 0xFF000000
    jz .nc
    mov eax, edi
    sub eax, ANT_PIVOT_X
    add eax, r10d
    cmp eax, WIN_W
    jae .nc
    mov [r11+rax*4], edx
.nc:
    inc r10d
    jmp .col
.next_row:
    inc r9d
    jmp .row
.done:
    pop rbx
    ret

; decor_blit(edi = x, esi = y, edx = sprite, rcx = destination pixels,
;            r8d = destination width, r9d = destination height)
; Draws a decor sprite with its pivot at (x, y); binary alpha; clipped.
decor_blit:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    mov ebp, r9d
    mov r14, rcx
    mov r15d, r8d
    imul edx, edx, 20
    lea rax, [decor_tab]
    add rax, rdx
    mov r10d, [rax]                 ; w
    mov r11d, [rax+4]               ; h
    sub edi, [rax+8]                ; x0
    sub esi, [rax+12]               ; y0
    mov eax, [rax+16]
    lea rbx, [decor_bin]
    add rbx, rax
    xor r12d, r12d                  ; row
.row:
    cmp r12d, r11d
    jae .done
    lea eax, [rsi+r12]
    cmp eax, ebp
    jae .nr
    imul eax, r15d
    mov r8d, eax                    ; row base
    xor r13d, r13d                  ; col
.col:
    cmp r13d, r10d
    jae .nr
    mov eax, r12d
    imul eax, r10d
    add eax, r13d
    mov edx, [rbx+rax*4]
    test edx, 0xFF000000
    jz .nc
    lea eax, [rdi+r13]
    cmp eax, r15d
    jae .nc
    add eax, r8d
    mov [r14+rax*4], edx
.nc:
    inc r13d
    jmp .col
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

section .note.GNU-stack noalloc noexec nowrite progbits
