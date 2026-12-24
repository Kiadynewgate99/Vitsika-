; FORMIC / Vitsika — engine/food.asm
; Food the player drops, how ants perceive food at a distance (odour field),
; and the nest-wide alert that follows a rich delivery.

default rel
%include "include/constants.inc"
%include "include/structures.inc"
%include "include/macros.inc"

extern food_qty
extern food_kind
extern food_decay
extern terrain
extern sim_ticks
extern evt_push

global food_mark
global scent
global scent_player
global food_drop
global food_tick
global food_reset
global drop_notice
global drop_active
global drop_tick
global drop_idx
global drop_total
global drop_delivered
global drop_left
global drop_noticed
global recruit_level

section .bss
food_mark:      resb GRID_CELLS      ; 1 on tiles holding food that the player dropped
scent:          resb GRID_CELLS      ; food odour 0..3 (3 on the food, falling to 1 at two tiles)
scent_player:   resb GRID_CELLS      ; same, for the player's food only
drop_active:    resd 1
drop_tick:      resd 1               ; tick of the last drop + 1
drop_idx:       resd 1
drop_total:     resd 1
drop_delivered: resd 1
drop_left:      resd 1
drop_noticed:   resd 1
recruit_level:  resd 1               ; ticks of alert left

section .text

food_reset:
    lea rdi, [food_mark]
    xor eax, eax
    mov ecx, (GRID_CELLS*3)/4
    rep stosd
    mov dword [drop_active], 0
    mov dword [drop_tick], 0
    mov dword [drop_idx], 0
    mov dword [drop_total], 0
    mov dword [drop_delivered], 0
    mov dword [drop_left], 0
    mov dword [drop_noticed], 0
    mov dword [recruit_level], 0
    ret

; food_drop(edi = tile index) -> eax = units actually placed (0 on a stone)
; A pile: DROP_CENTER on the tile, DROP_SIDE on every free neighbour.
food_drop:
    push rbx
    push r12
    push r13
    lea rax, [terrain]
    cmp byte [rax+rdi], T_STONE
    je .fail
    mov r12d, edi
    mov eax, edi
    xor edx, edx
    mov ecx, GRID_W
    div ecx
    mov r13d, edx                   ; tx
    mov ebx, eax                    ; ty
    xor r10d, r10d                  ; units placed
    mov r8d, -1                     ; dy
.dy:
    mov r9d, -1                     ; dx
.dx:
    lea eax, [rbx+r8]
    cmp eax, 0
    jl .nx
    cmp eax, GRID_H-1
    jg .nx
    lea edx, [r13+r9]
    cmp edx, 0
    jl .nx
    cmp edx, GRID_W-1
    jg .nx
    imul eax, GRID_W
    add eax, edx                    ; tile
    lea rcx, [terrain]
    cmp byte [rcx+rax], T_STONE
    je .nx
    mov esi, DROP_SIDE
    mov edx, r8d
    or edx, r9d
    jnz .amt
    mov esi, DROP_CENTER
.amt:
    lea rcx, [food_qty]
    movzx edx, byte [rcx+rax]
    lea edi, [rdx+rsi]
    cmp edi, 255
    jbe .ok
    mov edi, 255
.ok:
    mov [rcx+rax], dil
    lea rcx, [food_kind]
    mov byte [rcx+rax], FK_PILE
    lea rcx, [food_decay]
    mov byte [rcx+rax], 255
    sub edi, edx
    add r10d, edi
    lea rcx, [food_mark]
    mov byte [rcx+rax], 1
.nx:
    inc r9d
    cmp r9d, 1
    jle .dx
    inc r8d
    cmp r8d, 1
    jle .dy
    mov dword [drop_active], 1
    mov eax, [sim_ticks]
    inc eax
    mov [drop_tick], eax
    mov [drop_idx], r12d
    mov dword [drop_noticed], 0
    mov [drop_total], r10d           ; per-drop statistics (not cumulative across drops)
    mov dword [drop_delivered], 0
    mov edi, EVT_DROP
    mov esi, r10d
    call evt_push
    mov eax, r10d
    jmp .out
.fail:
    xor eax, eax
.out:
    pop r13
    pop r12
    pop rbx
    ret

; drop_notice(): an ant stands inside the odour of the player's food
drop_notice:
    cmp dword [drop_noticed], 0
    jne .r
    cmp dword [drop_active], 0
    je .r
    mov dword [drop_noticed], 1
    mov edi, EVT_DROP_FOUND
    mov esi, [sim_ticks]
    inc esi
    sub esi, [drop_tick]
    call evt_push
.r:
    ret

; food_tick(): alert countdown + odour field (every 8 ticks)
food_tick:
    cmp dword [recruit_level], 0
    jle .scent
    dec dword [recruit_level]
.scent:
    mov eax, [sim_ticks]
    test eax, 7
    jnz .ret
    push rbx
    push r12
    push r13
    push r14
    push r15
    lea rdi, [scent]
    xor eax, eax
    mov ecx, (GRID_CELLS*2)/4
    rep stosd                        ; scent and scent_player are contiguous
    xor r15d, r15d                   ; units of player food still on the ground
    xor ebx, ebx
.t: lea rax, [food_qty]
    movzx ecx, byte [rax+rbx]
    test ecx, ecx
    jnz .food
    lea rax, [food_mark]
    mov byte [rax+rbx], 0            ; empty tiles lose their mark
    lea rax, [food_kind]
    mov byte [rax+rbx], 0
    lea rax, [food_decay]
    mov byte [rax+rbx], 0
    jmp .n
.food:
    lea rax, [food_mark]
    xor r12d, r12d
    cmp byte [rax+rbx], 0
    je .stamp
    mov r12d, 1
    add r15d, ecx
.stamp:
    mov eax, ebx
    xor edx, edx
    mov ecx, GRID_W
    div ecx
    mov r13d, edx                    ; tx
    mov r14d, eax                    ; ty
    mov r8d, -2
.sy:
    mov r9d, -2
.sx:
    lea eax, [r14+r8]
    cmp eax, 0
    jl .sn
    cmp eax, GRID_H-1
    jg .sn
    lea edx, [r13+r9]
    cmp edx, 0
    jl .sn
    cmp edx, GRID_W-1
    jg .sn
    imul eax, GRID_W
    add eax, edx                     ; tile
    mov ecx, r8d                     ; Chebyshev distance
    test ecx, ecx
    jns .a1
    neg ecx
.a1:
    mov edx, r9d
    test edx, edx
    jns .a2
    neg edx
.a2:
    cmp edx, ecx
    jle .a3
    mov ecx, edx
.a3:
    mov edx, 3
    sub edx, ecx                     ; level 3 / 2 / 1
    lea rsi, [scent]
    cmp [rsi+rax], dl
    jae .pl
    mov [rsi+rax], dl
.pl:
    test r12d, r12d
    jz .sn
    lea rsi, [scent_player]
    cmp [rsi+rax], dl
    jae .sn
    mov [rsi+rax], dl
.sn:
    inc r9d
    cmp r9d, 2
    jle .sx
    inc r8d
    cmp r8d, 2
    jle .sy
.n: inc ebx
    cmp ebx, GRID_CELLS
    jb .t
    mov [drop_left], r15d
    test r15d, r15d
    jnz .out
    cmp dword [drop_active], 0
    je .out
    mov dword [drop_active], 0       ; everything was carried home
    mov edi, EVT_DROP_DONE
    mov esi, [sim_ticks]
    inc esi
    sub esi, [drop_tick]
    call evt_push
.out:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.ret:
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
