; FORMIC — engine/environment.asm
; Procedural world generation: terrain, food sources, underground tunnels/chambers.
; Also owns the slow "new food source appears" environmental event.

default rel
%include "include/constants.inc"
%include "include/macros.inc"

extern terrain
extern food_qty
extern food_kind
extern food_decay
extern food_spoiled
extern weather_reset
extern season_index
extern air_temp
extern rain_level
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
global spawn_food_source
global spawn_food_pick
global food_rot_tick
global count_food_total
global count_brood

section .bss
food_timer: resd 1
rot_last:   resd 1

section .rodata
regen_interval: dd 300, 240, 600, 0      ; spring, summer, autumn, winter (ticks between new sources)
; rot evaluations (one every 64 ticks) per unit lost, by food kind:
rot_interval: db 255, 32, 6, 12, 4, 255  ; none, seeds, insect, carcass, fruit, pile
; seasonal source cutoffs (seeds / insect / carcass, else fruit), per cent:
kind_cutoffs: dd 50, 70, 80,  35, 65, 80,  45, 60, 85,  70, 85, 100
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
    mov dword [food_spoiled], 0
    mov dword [free_larvae], 0
    mov dword [ants_born], 0
    mov dword [food_timer], 240
    mov dword [rot_last], 0
    call weather_reset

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
    xor eax, eax
    mov ecx, GRID_CELLS
    lea rdi, [food_qty]
    rep stosb                         ; clear quantities, kinds and rot timers
    mov ecx, GRID_CELLS
    lea rdi, [food_kind]
    rep stosb
    mov ecx, GRID_CELLS
    lea rdi, [food_decay]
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
    call spawn_food_pick
    dec ebx
    jnz .loop
    pop rbx
    ret

; ---------------------------------------------------------------
; spawn_food_cluster() : compatibility wrapper (seed patch)
; spawn_food_source(edi = kind) -> eax = kind actually placed (or requested)
; One source far from the nest; shape/quantity by kind:
;   seeds 3x3 (75% filled) 50..119, insect 2 tiles 15..35,
;   carcass 3x2 80..140, fruit 2x2 (75%) 30..60.
; Locals at [rsp] kind, +4 x0, +8 x1, +12 y0, +16 y1, +20 pass%, +24 qbase, +28 qrange
; ---------------------------------------------------------------
spawn_food_cluster:
    push rbx
    mov edi, FK_SEEDS
    call spawn_food_source
    pop rbx
    ret

spawn_food_source:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov [rsp], edi
    cmp edi, FK_INSECT
    je .set_insect
    cmp edi, FK_CARCASS
    je .set_carcass
    cmp edi, FK_FRUIT
    je .set_fruit
    ; seeds (default)
    mov dword [rsp], FK_SEEDS
    mov dword [rsp+4], -1
    mov dword [rsp+8], 1
    mov dword [rsp+12], -1
    mov dword [rsp+16], 1
    mov dword [rsp+20], 75
    mov dword [rsp+24], 50
    mov dword [rsp+28], 70
    jmp .shape_ok
.set_insect:
    mov dword [rsp], FK_INSECT
    mov dword [rsp+4], -1
    mov dword [rsp+8], 0
    mov dword [rsp+12], 0
    mov dword [rsp+16], 0
    mov dword [rsp+20], 100
    mov dword [rsp+24], 15
    mov dword [rsp+28], 21
    jmp .shape_ok
.set_carcass:
    mov dword [rsp], FK_CARCASS
    mov dword [rsp+4], -1
    mov dword [rsp+8], 1
    mov dword [rsp+12], 0
    mov dword [rsp+16], 1
    mov dword [rsp+20], 100
    mov dword [rsp+24], 80
    mov dword [rsp+28], 61
    jmp .shape_ok
.set_fruit:
    mov dword [rsp], FK_FRUIT
    mov dword [rsp+4], -1
    mov dword [rsp+8], 0
    mov dword [rsp+12], -1
    mov dword [rsp+16], 0
    mov dword [rsp+20], 75
    mov dword [rsp+24], 30
    mov dword [rsp+28], 31
.shape_ok:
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
    ; carve a small clearing and fill the kind's footprint
    mov r12d, [rsp+12]          ; dy = y0
.dy:
    mov ebx, [rsp+4]            ; dx = x0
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
    mov edi, 100
    call rng_below
    cmp eax, [rsp+20]           ; pass% of cells hold food
    jae .next
    mov edi, [rsp+28]
    call rng_below
    add eax, [rsp+24]           ; qty in the kind's range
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
    mov edx, [rsp]
    lea rcx, [food_kind]
    mov [rcx+rax], dl
    lea rcx, [rot_interval]
    movzx edx, byte [rcx+rdx]
    lea rcx, [food_decay]
    mov [rcx+rax], dl
.next:
    inc ebx
    cmp ebx, [rsp+8]
    jle .dx
    inc r12d
    cmp r12d, [rsp+16]
    jle .dy
.done:
    mov eax, [rsp]
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ---------------------------------------------------------------
; spawn_food_pick() -> eax = kind placed. Seasonal weighted choice.
; ---------------------------------------------------------------
spawn_food_pick:
    push rbx
    push r12
    push r13
    call season_index
    lea rdx, [kind_cutoffs]
    lea ecx, [rax+rax*2]
    shl ecx, 2                   ; season * 12 bytes
    mov r12d, [rdx+rcx]
    mov ebx, [rdx+rcx+4]
    mov r13d, [rdx+rcx+8]
    mov edi, 100
    call rng_below
    cmp eax, r12d
    jb .w_seeds
    cmp eax, ebx
    jb .w_insect
    cmp eax, r13d
    jb .w_carcass
    mov edi, FK_FRUIT
    jmp .w_go
.w_seeds:
    mov edi, FK_SEEDS
    jmp .w_go
.w_insect:
    mov edi, FK_INSECT
    jmp .w_go
.w_carcass:
    mov edi, FK_CARCASS
.w_go:
    call spawn_food_source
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
; food_rot_tick() : natural food rots. Called once per 64 ticks (see
; env_tick). Each tile's decay countdown drops by a weather/season step
; (frozen when cold, faster when hot or raining); at zero one unit is
; lost to food_spoiled and the countdown restarts at the kind's interval.
; Player piles (FK_PILE) never rot.
; ---------------------------------------------------------------
food_rot_tick:
    push rbx
    push r12
    push r13
    mov r12d, 1                    ; decay step per evaluation
    cmp dword [air_temp], 2
    jle .done                      ; frozen: preserved
    cmp dword [rain_level], 0
    jle .hot
    inc r12d
.hot:
    cmp dword [air_temp], 26
    jl .scan
    inc r12d
.scan:
    xor ebx, ebx
.loop:
    cmp ebx, GRID_CELLS
    jae .done
    lea rax, [food_qty]
    movzx ecx, byte [rax+rbx]
    test ecx, ecx
    jnz .have
    lea rax, [food_kind]
    mov byte [rax+rbx], 0
    lea rax, [food_decay]
    mov byte [rax+rbx], 0
    jmp .next
.have:
    lea rax, [food_kind]
    movzx ecx, byte [rax+rbx]
    cmp ecx, FK_SEEDS
    jb .next
    cmp ecx, FK_FRUIT
    ja .next                       ; pile / unknown kinds do not rot
    lea rax, [food_decay]
    movzx edx, byte [rax+rbx]
    sub edx, r12d
    jg .store_decay
    lea rax, [food_qty]
    dec byte [rax+rbx]
    inc dword [food_spoiled]
    lea rax, [food_qty]
    cmp byte [rax+rbx], 0
    je .clear
    lea rax, [rot_interval]
    movzx edx, byte [rax+rcx]
    lea rax, [food_decay]
    mov [rax+rbx], dl
    jmp .next
.store_decay:
    lea rax, [food_decay]
    mov [rax+rbx], dl
    jmp .next
.clear:
    lea rax, [food_kind]
    mov byte [rax+rbx], 0
    lea rax, [food_decay]
    mov byte [rax+rbx], 0
.next:
    inc ebx
    jmp .loop
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ---------------------------------------------------------------
; env_tick() : called once per simulation tick.
; Rotates food every 64 ticks; grows a new source when nearly stripped.
; ---------------------------------------------------------------
env_tick:
    sub rsp, 8                  ; keep the stack 16-byte aligned before calls
    mov eax, [sim_ticks]        ; rot scan: once per 64 ticks, once per tick value
    test eax, 63
    jnz .regen
    cmp eax, [rot_last]
    je .regen
    mov [rot_last], eax
    call food_rot_tick
.regen:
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
    call spawn_food_pick
    mov esi, eax                 ; value = kind placed
    mov edi, EVT_SOURCE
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
