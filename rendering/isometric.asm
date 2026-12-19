; FORMIC — rendering/isometric.asm
; Logical grid <-> isometric screen conversion.
;   screenX = (x - y) * TILE_W/2
;   screenY = (x + y) * TILE_H/2
; with a world-texture origin offset (ISO_OX, ISO_OY).

default rel
%include "include/constants.inc"

global iso_tile_center
global iso_fixed_to_screen
global screen_to_tile

section .text

; iso_tile_center(edi = tx, esi = ty) -> eax = sx, edx = sy
; Centre of tile, within the world texture. Matches iso_fixed_to_screen
; evaluated at the tile centre fixed point (tx*8+4, ty*8+4).
iso_tile_center:
    mov eax, edi
    sub eax, esi
    shl eax, 5                  ; *32
    add eax, ISO_OX
    mov edx, edi
    add edx, esi
    shl edx, 4                  ; *16
    add edx, ISO_OY+16
    ret

; iso_fixed_to_screen(edi = x8, esi = y8) -> eax = sx, edx = sy
; fixed point (tile*8) -> sx = (x8-y8)*4, sy = (x8+y8)*2 (+origin)
iso_fixed_to_screen:
    mov eax, edi
    sub eax, esi
    shl eax, 2
    add eax, ISO_OX
    mov edx, edi
    add edx, esi
    shl edx, 1
    add edx, ISO_OY
    ret

; screen_to_tile(edi = world px, esi = world py) -> eax = tx, edx = ty
; Input is in world-texture coordinates (camera already subtracted), i.e.
; the inverse of the isometric projection including the origin.
; Tile centres live on the diamond lattice at
;   u = (px - ISO_OX) / 32,  v = (py - ISO_OY - 16) / 16
; and the enclosing tile is obtained by rounding (u+v)/2 and (v-u)/2.
screen_to_tile:
    mov eax, edi
    sub eax, ISO_OX             ; dx
    mov edx, esi
    sub edx, ISO_OY+16
    shl edx, 1                  ; 2*dy
    mov ecx, eax
    add ecx, edx
    add ecx, 32
    sar ecx, 6                  ; tx = floor(((px-OX)+2*dy+32)/64)
    mov r8d, edx
    sub r8d, eax
    add r8d, 32
    sar r8d, 6                  ; ty = floor((2*dy-(px-OX)+32)/64)
    mov eax, ecx
    mov edx, r8d
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
