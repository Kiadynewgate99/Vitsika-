; FORMIC — rendering/camera.asm
; Camera offset (top-left of the camera inside the world texture).

default rel
%include "include/constants.inc"
%include "include/macros.inc"

extern cam_x
extern cam_y
extern nest_tx
extern nest_ty
extern iso_tile_center

global cam_center_nest
global cam_pan
global cam_focus
global cam_clamp

section .text

; cam_center_nest() : put the nest near the centre of the viewport
cam_center_nest:
    push rbx
    mov edi, [nest_tx]
    mov esi, [nest_ty]
    call iso_tile_center        ; eax=sx edx=sy
    sub eax, VIEW_W/2
    mov [cam_x], eax
    mov eax, edx
    sub eax, VIEW_H/2
    mov [cam_y], eax
    call cam_clamp
    pop rbx
    ret

; cam_pan(edi = dx, esi = dy)
cam_pan:
    add [cam_x], edi
    add [cam_y], esi
    jmp cam_clamp

; cam_focus(edi = tex_x, esi = tex_y) : centre the viewport on a world-texture point
cam_focus:
    mov eax, edi
    sub eax, VIEW_W/2
    mov [cam_x], eax
    mov eax, esi
    sub eax, VIEW_H/2
    mov [cam_y], eax
    jmp cam_clamp

; cam_clamp()
cam_clamp:
    mov eax, [cam_x]
    CLAMP_RD eax, -320, ISO_TEX_W-VIEW_W+320
    mov [cam_x], eax
    mov eax, [cam_y]
    CLAMP_RD eax, -160, ISO_TEX_H-VIEW_H+160
    mov [cam_y], eax
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
