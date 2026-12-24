; FORMIC — engine/environment.asm
; Procedural world generation: terrain, food sources, underground tunnels/chambers.
; Also owns the slow "new food source appears" environmental event.

default rel
%include "include/constants.inc"
%include "include/macros.inc"

extern terrain
extern food_qty
extern under_tiles
extern phero_clear
extern rng_below
extern rng_next

extern nest_tx
extern nest_ty
extern food_stored
extern deliveries
extern sim_ticks
extern ant_deaths
extern food_spent
extern ants_born
extern brood_cells
extern food_eaten
extern free_larvae
extern evt_push
extern food_reset
extern flow_build
extern chambers_recount
extern flow_nest
extern flow_nest_surf
extern flow_layer
extern flow_store
extern flow_brood

global build_flows
global gen_world
global food_timer
global env_tick
global spawn_food_cluster
global count_food_total
global count_brood

section .bss
food_timer: resd 1

section .rodata
regen_interval: dd 300, 240, 600, 0      ; spring, summer, autumn, winter (ticks between new sources)
section .text

; ---------------------------------------------------------------
; gen_world() : (re)generate everything, reset colony statistics
; ---------------------------------------------------------------
gen_world:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov dword [nest_tx], 20
    mov dword [nest_ty], 20
    mov dword [food_stored], 0
    mov dword [deliveries], 0
    mov dword [sim_ticks], 0
    mov dword [ant_deaths], 0
    mov dword [food_spent], 0
    mov dword [food_eaten], 0
    mov dword [free_larvae], 0
    mov dword [ants_born], 0
    mov dword [food_timer], 240

    ; --- terrain -------------------------------------------------
    lea rbx, [terrain]
    xor r13d, r13d              ; ty
.ty:
    xor r14d, r14d              ; tx
.tx:
    ; border ring is always grass
    cmp r14d, 0
    je .grass
    cmp r14d, GRID_W-1
    je .grass
    cmp r13d, 0
    je .grass
    cmp r13d, GRID_H-1
    je .grass
    mov edi, 100
    call rng_below
    cmp eax, 60
    jb .grass
    cmp eax, 75
    jb .soil
    cmp eax, 84
    jb .stone
    cmp eax, 93
    jb .leaf
    jmp .grass
.grass:
    mov r15b, T_GRASS
    jmp .store
.soil:
    mov r15b, T_SOIL
    jmp .store
.stone:
    mov r15b, T_STONE
    jmp .store
.leaf:
    mov r15b, T_LEAF
.store:
    TILE_IDX rax, r14, r13
    mov [rbx+rax], r15b
    inc r14d
    cmp r14d, GRID_W
    jb .tx
    inc r13d
    cmp r13d, GRID_H
    jb .ty

    ; clear a 7x7 clearing around the nest, mark nest tile
    mov r13d, 17
.clr_y:
    mov r14d, 17
.clr_x:
    TILE_IDX rax, r14, r13
    mov byte [rbx+rax], T_GRASS
    inc r14d
    cmp r14d, 24
    jb .clr_x
    inc r13d
    cmp r13d, 24
    jb .clr_y
    mov eax, [nest_ty]
    imul eax, GRID_W
    add eax, [nest_tx]
    mov byte [rbx+rax], T_NEST

    ; --- food ------------------------------------------------------
    lea rdi, [food_qty]
    xor eax, eax
    mov ecx, GRID_CELLS
    rep stosb
    mov edi, 3
    call spawn_food_clusters_n

    ; --- pheromones --------------------------------------------------
    call phero_clear

    ; --- underground -------------------------------------------------
    call gen_underground
    call food_reset
    call clear_carved
    call count_brood
    call chambers_recount
    call build_flows

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; spawn_food_clusters_n(edi = n)
spawn_food_clusters_n:
    push rbx
    mov ebx, edi
.loop:
    call spawn_food_cluster
    dec ebx
    jnz .loop
    pop rbx
    ret

; ---------------------------------------------------------------
; spawn_food_cluster() : one 3x3-ish source far from the nest
; ---------------------------------------------------------------
spawn_food_cluster:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r15d, 60                ; attempts
.try:
    mov edi, 36
    call rng_below
    add eax, 2
    mov r13d, eax               ; tx
    mov edi, 36
    call rng_below
    add eax, 2
    mov r14d, eax               ; ty
    ; manhattan distance to nest must be >= 12
    mov eax, r13d
    sub eax, [nest_tx]
    jge .dx_ok
    neg eax
.dx_ok:
    mov ecx, r14d
    sub ecx, [nest_ty]
    jge .dy_ok
    neg ecx
.dy_ok:
    add eax, ecx
    cmp eax, 12
    jae .place
    dec r15d
    jnz .try
    jmp .done
.place:
    ; carve a small clearing and seed a 3x3 patch (skip some cells)
    mov r12d, -1                ; dy
.dy:
    mov ebx, -1                 ; dx
.dx:
    mov eax, r13d
    add eax, ebx
    mov r8d, eax                ; px
    mov eax, r14d
    add eax, r12d
    mov r9d, eax                ; py
    cmp r8d, 1
    jle .next
    cmp r8d, GRID_W-2
    jge .next
    cmp r9d, 1
    jle .next
    cmp r9d, GRID_H-2
    jge .next
    TILE_IDX rax, r8, r9
    lea rcx, [terrain]
    mov byte [rcx+rax], T_GRASS
    ; ~75% of patch cells actually hold food (px/py recomputed from
    ; preserved regs r13/r14/ebx/r12 after the rng calls)
    mov edi, 100
    call rng_below
    cmp eax, 75
    jae .next
    mov edi, 70
    call rng_below
    add eax, 50                 ; qty 50..119
    mov r10d, eax               ; keep qty: TILE_IDX below overwrites rax
    mov r8d, r13d
    add r8d, ebx
    mov r9d, r14d
    add r9d, r12d
    TILE_IDX rax, r8, r9
    lea rcx, [food_qty]
    movzx edx, byte [rcx+rax]
    add edx, r10d
    cmp edx, 255
    jle .qty_ok
    mov edx, 255
.qty_ok:
    mov [rcx+rax], dl
.next:
    inc ebx
    cmp ebx, 2
    jle .dx
    inc r12d
    cmp r12d, 1
    jle .dy
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ---------------------------------------------------------------
; count_food_total() -> eax
; ---------------------------------------------------------------
; clear_carved(): no stone may sit on a dug tile (chambers/tunnels are walkable)
clear_carved:
    lea rax, [under_tiles]
    lea rdx, [terrain]
    xor ecx, ecx
.l: cmp byte [rax+rcx], U_ROCK
    je .n
    cmp byte [rdx+rcx], T_STONE
    jne .n
    mov byte [rdx+rcx], T_GRASS
.n: inc ecx
    cmp ecx, GRID_CELLS
    jb .l
    ret

; build_flows(): BFS distance fields to the nest, the food store and the brood chamber
build_flows:
    sub rsp, 8
    mov dword [flow_layer], 1       ; underground fields (nest interior)
    lea rdi, [flow_nest]
    mov esi, [nest_tx]
    mov edx, [nest_ty]
    call flow_build
    lea rdi, [flow_store]
    mov esi, STORE_TX
    mov edx, STORE_TY
    call flow_build
    lea rdi, [flow_brood]
    mov esi, BROOD_TX
    mov edx, BROOD_TY
    call flow_build
    mov dword [flow_layer], 0       ; surface field to the nest entrance
    lea rdi, [flow_nest_surf]
    mov esi, [nest_tx]
    mov edx, [nest_ty]
    call flow_build
    add rsp, 8
    ret

; count_brood() : cache the number of U_BROOD tiles (brood_cells)
count_brood:
    lea rax, [under_tiles]
    xor ecx, ecx
    xor edx, edx
.loop:
    cmp byte [rax+rcx], U_BROOD
    jne .next
    inc edx
.next:
    inc ecx
    cmp ecx, GRID_CELLS
    jb .loop
    mov [brood_cells], edx
    ret

count_food_total:
    lea rax, [food_qty]
    xor ecx, ecx
    xor edx, edx
.loop:
    cmp ecx, GRID_CELLS
    jae .done
    movzx r8d, byte [rax+rcx]
    add edx, r8d
    inc ecx
    jmp .loop
.done:
    mov eax, edx
    ret

; ---------------------------------------------------------------
; env_tick() : called once per simulation tick.
; If the world is nearly stripped of food, grow a new source.
; ---------------------------------------------------------------
env_tick:
    sub rsp, 8                  ; keep the stack 16-byte aligned before calls
    dec dword [food_timer]
    cmp dword [food_timer], 0
    jg .done
    mov eax, [sim_ticks]            ; the supply follows the seasons
    shr eax, 10
    xor edx, edx
    mov ecx, 30
    div ecx
    and eax, 3
    lea rdx, [regen_interval]
    mov ecx, [rdx+rax*4]
    mov dword [food_timer], 240
    test ecx, ecx
    jz .done                        ; winter: nothing grows
    mov [food_timer], ecx
    call count_food_total
    cmp eax, FOOD_REGEN_LOW
    jae .done
    ; world is nearly stripped of food: grow a fresh source
    call spawn_food_cluster
    mov edi, EVT_SOURCE
    xor esi, esi
    call evt_push
.done:
    add rsp, 8
    ret

; ---------------------------------------------------------------
; gen_underground()
; ---------------------------------------------------------------
gen_underground:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 ; locals at +0/+8/+16 (32 keeps 16B alignment)
    lea rbx, [under_tiles]
    mov rdi, rbx
    xor eax, eax
    mov ecx, GRID_CELLS
    rep stosb                   ; all U_ROCK

    ; random walk tunnels from the nest (worms)
    mov r15d, 6                 ; worms
.worm:
    mov edi, 4
    call rng_below
    mov r12d, [nest_tx]         ; x
    mov r13d, [nest_ty]         ; y
    sub r12d, 2
    add r12d, eax
    mov edi, 4
    call rng_below
    sub r13d, 2
    add r13d, eax
    mov r14d, 90                ; steps
.wstep:
    cmp r12d, 1
    jle .turn
    cmp r12d, GRID_W-2
    jge .turn
    cmp r13d, 1
    jle .turn
    cmp r13d, GRID_H-2
    jge .turn
    TILE_IDX rax, r12, r13
    mov byte [rbx+rax], U_TUNNEL
.turn:
    mov edi, 100
    call rng_below
    cmp eax, 22
    jae .move
    mov edi, 4
    call rng_below
    mov ecx, eax
    cmp ecx, 0
    je .d_e
    cmp ecx, 1
    je .d_s
    cmp ecx, 2
    je .d_w
    dec r13d
    jmp .move
.d_e:
    inc r12d
    jmp .move
.d_s:
    inc r13d
    jmp .move
.d_w:
    dec r12d
.move:
    dec r14d
    jnz .wstep
    dec r15d
    jnz .worm

    ; L-tunnels from nest to each chamber centre. Drawn first so that
    ; the chambers overwrite them with their own tile id.
    mov dword [rsp], 13
    mov dword [rsp+8], 13
    call carve_path_from_nest
    mov dword [rsp], 26
    mov dword [rsp+8], 14
    call carve_path_from_nest
    mov dword [rsp], 20
    mov dword [rsp+8], 27
    call carve_path_from_nest

    ; chambers: queen 3x3 at (13,13), brood 3x3 at (26,14), storage 4x3 at (20,27)
    mov dword [rsp+16], U_QUEEN
    mov dword [rsp], 12
    mov dword [rsp+8], 12
    call carve_chamber
    mov dword [rsp+16], U_BROOD
    mov dword [rsp], 25
    mov dword [rsp+8], 13
    call carve_chamber
    mov dword [rsp+16], U_STORAGE
    mov dword [rsp], 19
    mov dword [rsp+8], 26
    call carve_chamber

    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; carve_chamber() reads gen_underground's locals from the stack.
; gen_underground: 5 pushes + sub rsp,24  => locals at [rsp+0/+8/+16]
; call carve_chamber pushes 8; here: 4 pushes + sub rsp,8 = 40 more.
; So inside: x=[rsp+48], y=[rsp+56], kind=[rsp+64].
carve_chamber:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12d, [rsp+64]          ; kind
    mov r13d, [rsp+56]          ; y
    mov r14d, [rsp+48]          ; x
.real:
    ; We recompute from the values already loaded; widths per kind:
    mov ebx, 3                  ; width
    mov r10d, 3                 ; height (ecx is clobbered by the pointer)
    cmp r12d, U_STORAGE
    jne .wh
    mov ebx, 4
.wh:
    xor r8d, r8d                ; dy
.dyy:
    xor r9d, r9d                ; dx
.dxx:
    mov eax, r14d
    add eax, r9d                ; px
    mov edx, r13d
    add edx, r8d                ; py
    TILE_IDX r11, rax, rdx      ; r11 = py*GRID_W + px
    lea rcx, [under_tiles]
    mov [rcx+r11], r12b
    inc r9d
    cmp r9d, ebx
    jb .dxx
    inc r8d
    cmp r8d, r10d
    jb .dyy
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; carve_path_from_nest() : caller locals at [rsp+40]=cx, [rsp+48]=cy
; (call 8 + 3 pushes 24 + sub 8 = 40 past gen_underground's locals)
carve_path_from_nest:
    push rbx
    push r12
    push r13
    sub rsp, 8
    mov r12d, [rsp+40]          ; cx
    mov r13d, [rsp+48]          ; cy
    mov ebx, [nest_tx]          ; x
    mov r8d, [nest_ty]          ; y (constant along the horizontal leg)
    ; horizontal leg at nest row
.hleg:
    TILE_IDX rax, rbx, r8       ; rax = y*GRID_W + x
    lea rcx, [under_tiles]
    mov byte [rcx+rax], U_TUNNEL
    cmp ebx, r12d
    je .vstart
    jl .hinc
    dec ebx
    jmp .hleg
.hinc:
    inc ebx
    jmp .hleg
.vstart:
    mov r8d, [nest_ty]          ; y
.vleg:
    TILE_IDX rax, r12, r8       ; rax = y*GRID_W + x
    lea rcx, [under_tiles]
    mov byte [rcx+rax], U_TUNNEL
    cmp r8d, r13d
    je .done
    jl .vinc
    dec r8d
    jmp .vleg
.vinc:
    inc r8d
    jmp .vleg
.done:
    add rsp, 8
    pop r13
    pop r12
    pop rbx
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
