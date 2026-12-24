; tests/wrappers.asm — C-friendly wrappers for dual-register returns
default rel
%include "include/constants.inc"

extern iso_tile_center
extern iso_fixed_to_screen
extern screen_to_tile

global wrap_iso_tile_center
global wrap_iso_fixed_to_screen
global wrap_screen_to_tile

section .text

; void wrap_iso_tile_center(int tx, int ty, int *sx, int *sy)
wrap_iso_tile_center:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdx
    mov r12, rcx
    call iso_tile_center
    mov [rbx], eax
    mov [r12], edx
    add rsp, 8
    pop r12
    pop rbx
    ret

; void wrap_iso_fixed_to_screen(int x8, int y8, int *sx, int *sy)
wrap_iso_fixed_to_screen:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdx
    mov r12, rcx
    call iso_fixed_to_screen
    mov [rbx], eax
    mov [r12], edx
    add rsp, 8
    pop r12
    pop rbx
    ret

; void wrap_screen_to_tile(int px, int py, int *tx, int *ty)
wrap_screen_to_tile:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdx
    mov r12, rcx
    call screen_to_tile
    mov [rbx], eax
    mov [r12], edx
    add rsp, 8
    pop r12
    pop rbx
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
