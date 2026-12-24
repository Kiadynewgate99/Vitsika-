; FORMIC — engine/pheromone.asm
; Two pheromone fields (food / nest), uint16 per cell.
;   P(t+1) = P(t)*(127/128) + deposit        (evaporation, every tick)
;   diffusion pass every 8th tick (neighbour averaging, in-place).

default rel
%include "include/constants.inc"
%include "include/macros.inc"

extern phero_food
extern phero_nest
extern phero_tmp
extern air_temp
extern rain_level
extern sim_ticks

global phero_tick
global phero_deposit_food
global phero_deposit_nest
global phero_food_at
global phero_nest_at
global phero_clear

section .text

; phero_clear() : void
phero_clear:
    push rdi
    lea rdi, [phero_food]
    xor eax, eax
    mov ecx, GRID_CELLS
    rep stosw
    lea rdi, [phero_nest]
    mov ecx, GRID_CELLS
    rep stosw
    pop rdi
    ret

; phero_deposit_food(edi = tile index, esi = amount)
phero_deposit_food:
    lea rax, [phero_food]
    movzx edx, word [rax+rdi*2]
    add edx, esi
    cmp edx, PHERO_MAX
    jle .ok
    mov edx, PHERO_MAX
.ok:
    mov [rax+rdi*2], dx
    ret

; phero_deposit_nest(edi = tile index, esi = amount)
phero_deposit_nest:
    lea rax, [phero_nest]
    movzx edx, word [rax+rdi*2]
    add edx, esi
    cmp edx, PHERO_MAX
    jle .ok
    mov edx, PHERO_MAX
.ok:
    mov [rax+rdi*2], dx
    ret

; phero_food_at(edi = tx, esi = ty) -> eax (0 if out of bounds)
phero_food_at:
    cmp edi, 0
    jl .zero
    cmp edi, GRID_W-1
    jg .zero
    cmp esi, 0
    jl .zero
    cmp esi, GRID_H-1
    jg .zero
    TILE_IDX rax, rdi, rsi
    lea rcx, [phero_food]
    movzx eax, word [rcx+rax*2]
    ret
.zero:
    xor eax, eax
    ret

; phero_nest_at(edi = tx, esi = ty) -> eax (0 if out of bounds)
phero_nest_at:
    cmp edi, 0
    jl .zero
    cmp edi, GRID_W-1
    jg .zero
    cmp esi, 0
    jl .zero
    cmp esi, GRID_H-1
    jg .zero
    TILE_IDX rax, rdi, rsi
    lea rcx, [phero_nest]
    movzx eax, word [rcx+rax*2]
    ret
.zero:
    xor eax, eax
    ret

; phero_tick() : evaporation for both fields; diffusion every 8 ticks.
phero_tick:
    push rbx
    push r12
    push r13
    push r14
    ; evaporation rate depends on the air temperature: x -= ceil(x / 2^shift)
    mov ecx, 10                       ; mild: 1/512 per tick (a trail lasts ~500 ticks)
    cmp dword [air_temp], 10
    jge .t1
    mov ecx, 11                      ; cold: slower
.t1:
    cmp dword [air_temp], 30
    jl .t2
    mov ecx, 9                       ; hot: faster
.t2:
    cmp dword [rain_level], 0        ; rain washes the trails out (~4x at mild temps)
    jle .t3
    mov ecx, 8
.t3:
    mov r14d, 1
    shl r14d, cl
    dec r14d                         ; mask
    lea rbx, [phero_food]
    mov r12d, GRID_CELLS
    xor r13d, r13d
.evap_food:
    movzx eax, word [rbx+r13*2]
    lea edx, [rax+r14]
    shr edx, cl
    sub eax, edx
    mov [rbx+r13*2], ax
    inc r13d
    cmp r13d, r12d
    jb .evap_food

    lea rbx, [phero_nest]
    xor r13d, r13d
.evap_nest:
    movzx eax, word [rbx+r13*2]
    lea edx, [rax+r14]
    shr edx, cl
    sub eax, edx
    mov [rbx+r13*2], ax
    inc r13d
    cmp r13d, r12d
    jb .evap_nest

    mov eax, [sim_ticks]
    and eax, 7
    jnz .done
    call diffuse_field
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; diffuse_field() : one in-place diffusion pass over both fields.
diffuse_field:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r15d, 0                 ; field 0=food 1=nest
.field:
    cmp r15d, 1
    je .do_field
    mov eax, [sim_ticks]          ; the food trail diffuses slowly (every 32 ticks):
    and eax, 31                   ; fast enough to be symmetric, slow enough to stay a lane
    jnz .next_field
.do_field:
    lea rbx, [phero_food]         ; both fields diffuse (double buffer, no directional bias)
    lea r12, [phero_nest]
    cmp r15d, 1
    cmove rbx, r12
    xor r13d, r13d              ; ty
.ty:
    xor r14d, r14d              ; tx
.tx:
    TILE_IDX rax, r14, r13
    movzx r8d, word [rbx+rax*2] ; centre P
    xor r9d, r9d                ; neighbour sum
    xor r10d, r10d              ; neighbour count
    ; four neighbours via a tiny unrolled sequence using stack-free temps:
    ; north (tx, ty-1)
    cmp r13d, 0
    je .no_n
    mov eax, r14d
    mov ecx, r13d
    dec ecx
    imul ecx, GRID_W
    add eax, ecx
    movzx edx, word [rbx+rax*2]
    add r9d, edx
    inc r10d
.no_n:
    cmp r13d, GRID_H-1
    je .no_s
    mov eax, r14d
    mov ecx, r13d
    inc ecx
    imul ecx, GRID_W
    add eax, ecx
    movzx edx, word [rbx+rax*2]
    add r9d, edx
    inc r10d
.no_s:
    cmp r14d, 0
    je .no_w
    mov eax, r14d
    mov ecx, r13d
    imul ecx, GRID_W
    add eax, ecx
    dec eax
    movzx edx, word [rbx+rax*2]
    add r9d, edx
    inc r10d
.no_w:
    cmp r14d, GRID_W-1
    je .no_e
    mov eax, r14d
    mov ecx, r13d
    imul ecx, GRID_W
    add eax, ecx
    inc eax
    movzx edx, word [rbx+rax*2]
    add r9d, edx
    inc r10d
.no_e:
    cmp r10d, 0
    je .next
    xor edx, edx
    mov eax, r9d
    div r10d                    ; avg in eax
    sub eax, r8d                ; delta
    sar eax, 2                  ; delta/4
    add eax, r8d                ; new value
    cmp eax, 0
    jge .store
    xor eax, eax
.store:
    cmp eax, PHERO_MAX
    jle .wrt
    mov eax, PHERO_MAX
.wrt:
    TILE_IDX rcx, r14, r13
    lea rdx, [phero_tmp]
    mov [rdx+rcx*2], ax         ; write to the back buffer: no directional bias
.next:
    inc r14d
    cmp r14d, GRID_W
    jb .tx
    inc r13d
    cmp r13d, GRID_H
    jb .ty
    ; commit the back buffer to the field
    lea rsi, [phero_tmp]
    mov rdi, rbx
    mov ecx, GRID_CELLS
    rep movsw
.next_field:
    inc r15d
    cmp r15d, 2
    jb .field
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
