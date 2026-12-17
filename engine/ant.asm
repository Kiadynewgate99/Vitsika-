; FORMIC — engine/ant.asm
; Autonomous ants. Position is fixed point (tile*8) for smooth movement.
; Behaviour:
;   SEARCHING  -> wander, follow food pheromone, drop nest pheromone
;   COLLECTING -> pause at food, then RETURNING (direction reversed)
;   RETURNING  -> follow nest pheromone, drop food pheromone
;   UNLOADING  -> pause at nest, food_stored++/deliveries++, then SEARCHING
; A decision is made each time the ant crosses a tile centre.

default rel
%include "include/constants.inc"
%include "include/structures.inc"
%include "include/macros.inc"

extern ants
extern ant_count
extern terrain
extern food_qty
extern under_tiles
extern nest_tx
extern nest_ty
extern food_stored
extern deliveries
extern ant_deaths
extern food_spent
extern ants_born
extern sim_ticks
extern rng_below
extern phero_tick
extern phero_deposit_food
extern phero_deposit_nest
extern phero_food_at
extern phero_nest_at
extern env_tick

global init_colony
global sim_tick_all
global dir_dx8
global dir_dy8

section .rodata
dir_dx8: db 1,1,0,-1,-1,-1,0,1
dir_dy8: db 0,1,1,1,0,-1,-1,-1
rel_off: dd -2,-1,0,1,2

section .text

; ---------------------------------------------------------------
; sim_tick_all() : one full simulation tick
; ---------------------------------------------------------------
sim_tick_all:
    push rbx
    inc dword [sim_ticks]
    call phero_tick
    call ant_tick_all
    call env_tick
    pop rbx
    ret

ant_tick_all:
    push rbx
    push r12
    push r13
    xor r13d, r13d              ; i
    lea r12, [ants]
.loop:
    cmp r13d, [ant_count]
    jae .done
    mov rax, r13
    imul rax, ANT_size
    lea rbx, [r12+rax]
    cmp dword [rbx+ANT.alive], 0
    je .next
    call ant_step
.next:
    inc r13d
    jmp .loop
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ---------------------------------------------------------------
; init_colony()
; ---------------------------------------------------------------
init_colony:
    push rbx
    push r12
    push r13
    mov dword [ant_count], INIT_ANTS
    xor r13d, r13d
.loop:
    cmp r13d, INIT_ANTS
    jae .done
    mov rax, r13
    imul rax, ANT_size
    lea rbx, [ants+rax]
    mov [rbx+ANT.id], r13d
    ; spawn near nest centre with a little jitter
    mov eax, [nest_tx]
    shl eax, 3
    add eax, 4
    mov r12d, eax
    mov edi, 17
    call rng_below
    sub eax, 8
    add r12d, eax
    mov [rbx+ANT.x8], r12d
    mov eax, [nest_ty]
    shl eax, 3
    add eax, 4
    mov r12d, eax
    mov edi, 17
    call rng_below
    sub eax, 8
    add r12d, eax
    mov [rbx+ANT.y8], r12d
    mov edi, 8
    call rng_below
    mov [rbx+ANT.dir], eax
    mov dword [rbx+ANT.state], ST_SEARCH
    mov dword [rbx+ANT.energy], ENERGY_MAX
    mov dword [rbx+ANT.carrying], 0
    mov edi, 2000
    call rng_below
    mov [rbx+ANT.age], eax
    mov dword [rbx+ANT.alive], 1
    mov dword [rbx+ANT.dist], 0
    mov dword [rbx+ANT.timer], 0
    inc r13d
    jmp .loop
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ---------------------------------------------------------------
; try_reproduce() : spend stored food to grow the colony from the brood
; chamber, up to MAX_ANTS. Called after a successful delivery.
; ---------------------------------------------------------------
try_reproduce:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp dword [ant_count], MAX_ANTS
    jae .done
    cmp dword [food_stored], REPRO_COST
    jb .done
    ; colony growth is only possible while a brood chamber exists
    lea r15, [under_tiles]
    xor ecx, ecx
.brood_scan:
    cmp byte [r15+rcx], U_BROOD
    je .brood_ok
    inc ecx
    cmp ecx, GRID_CELLS
    jb .brood_scan
    jmp .done
.brood_ok:
    sub dword [food_stored], REPRO_COST
    add dword [food_spent], REPRO_COST

    mov r12d, [ant_count]       ; new ant index
    mov rax, r12
    imul rax, ANT_size
    lea rbx, [ants]
    add rbx, rax

    mov [rbx+ANT.id], r12d
    mov dword [rbx+ANT.state], ST_SEARCH
    mov dword [rbx+ANT.energy], ENERGY_MAX
    mov dword [rbx+ANT.carrying], 0
    mov dword [rbx+ANT.age], 0
    mov dword [rbx+ANT.alive], 1
    mov dword [rbx+ANT.dist], 0
    mov dword [rbx+ANT.timer], 0
    mov dword [rbx+ANT.pad], 0

    ; spawn near the nest centre, inside the cleared 7x7 area
    mov r13d, [nest_tx]
    shl r13d, 3
    add r13d, 4
    mov edi, 15
    call rng_below
    sub eax, 7
    add r13d, eax
    mov [rbx+ANT.x8], r13d

    mov r14d, [nest_ty]
    shl r14d, 3
    add r14d, 4
    mov edi, 15
    call rng_below
    sub eax, 7
    add r14d, eax
    mov [rbx+ANT.y8], r14d

    mov edi, 8
    call rng_below
    mov [rbx+ANT.dir], eax

    inc dword [ant_count]
    inc dword [ants_born]
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ---------------------------------------------------------------
; ant_pick_free_dir(rbx = ant) -> eax = new dir (0..7)
; Picks a free neighbouring direction (random starting offset around
; the current heading); falls back to the reverse if fully walled in.
; ---------------------------------------------------------------
ant_pick_free_dir:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12d, [rbx+ANT.dir]     ; curdir
    mov r13d, [rbx+ANT.x8]
    mov r14d, [rbx+ANT.y8]
    mov edi, 7
    call rng_below
    lea r15d, [eax+1]           ; offset in 1..7
    xor ebx, ebx                ; tried
.try:
    cmp ebx, 7
    jae .fallback
    mov edx, r12d
    add edx, r15d
    and edx, 7                  ; canddir
    lea rax, [dir_dx8]
    movsx r8d, byte [rax+rdx]
    lea rax, [dir_dy8]
    movsx r9d, byte [rax+rdx]
    mov r10d, r13d
    add r10d, r8d
    sar r10d, 3                 ; target tx
    mov r11d, r14d
    add r11d, r9d
    sar r11d, 3                 ; target ty
    cmp r10d, 0
    jl .skip
    cmp r10d, GRID_W-1
    jg .skip
    cmp r11d, 0
    jl .skip
    cmp r11d, GRID_H-1
    jg .skip
    TILE_IDX rax, r10, r11
    lea rcx, [terrain]
    cmp byte [rcx+rax], T_STONE
    je .skip
    mov eax, edx
    jmp .out
.skip:
    inc r15d
    inc ebx
    jmp .try
.fallback:
    mov eax, r12d
    add eax, 4
    and eax, 7
.out:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ---------------------------------------------------------------
; ant_step(rbx = ant)
; ---------------------------------------------------------------
ant_step:
    push r12
    push r13
    push r14                   ; 3 pushes + entry 8 => rsp%16 == 0 before calls
    mov r12d, [rbx+ANT.state]
    cmp r12d, ST_COLLECT
    je .timed
    cmp r12d, ST_UNLOAD
    je .timed
    jmp .moving
.timed:
    dec dword [rbx+ANT.timer]
    cmp dword [rbx+ANT.timer], 0
    jg .ret
    cmp r12d, ST_COLLECT
    jne .finish_unload
    mov dword [rbx+ANT.state], ST_RETURN
    mov eax, [rbx+ANT.dir]
    add eax, 4
    and eax, 7
    mov [rbx+ANT.dir], eax
    jmp .ret
.finish_unload:
    cmp dword [rbx+ANT.carrying], 0
    je .no_carry
    inc dword [food_stored]
    inc dword [deliveries]
    mov dword [rbx+ANT.carrying], 0
    call try_reproduce
.no_carry:
    mov dword [rbx+ANT.state], ST_SEARCH
    mov eax, [rbx+ANT.dir]
    add eax, 4
    and eax, 7
    mov [rbx+ANT.dir], eax
    mov dword [rbx+ANT.energy], ENERGY_MAX
    jmp .ret
.moving:
    inc dword [rbx+ANT.age]
    mov eax, [rbx+ANT.age]
    cmp eax, MAX_AGE
    jbe .alive_ok
    ; died of old age: recycle at nest as a fresh worker
    inc dword [ant_deaths]
    cmp dword [rbx+ANT.carrying], 0
    je .no_drop
    ; give the carried unit back to the tile it died on (clamped to 255)
    mov eax, [rbx+ANT.x8]
    sar eax, 3
    mov r12d, eax               ; tx
    mov eax, [rbx+ANT.y8]
    sar eax, 3
    TILE_IDX r13, r12, rax      ; tile index
    lea rcx, [food_qty]
    movzx edx, byte [rcx+r13]
    cmp edx, 255
    jae .no_drop
    inc edx
    mov [rcx+r13], dl
.no_drop:
    mov eax, [nest_tx]
    shl eax, 3
    add eax, 4
    mov [rbx+ANT.x8], eax
    mov eax, [nest_ty]
    shl eax, 3
    add eax, 4
    mov [rbx+ANT.y8], eax
    mov edi, 8
    call rng_below
    mov [rbx+ANT.dir], eax
    mov dword [rbx+ANT.state], ST_SEARCH
    mov dword [rbx+ANT.energy], ENERGY_MAX
    mov dword [rbx+ANT.carrying], 0
    mov dword [rbx+ANT.age], 0
    mov dword [rbx+ANT.dist], 0
    jmp .ret
.alive_ok:
    ; decide at tile centres: (x8&7)==4 && (y8&7)==4
    mov eax, [rbx+ANT.x8]
    and eax, 7
    cmp eax, 4
    jne .move
    mov eax, [rbx+ANT.y8]
    and eax, 7
    cmp eax, 4
    jne .move
    call ant_decide
    test eax, eax
    jnz .ret                    ; entered COLLECT/UNLOAD: no move
.move:
    mov r12d, [rbx+ANT.dir]
    lea rax, [dir_dx8]
    movsx r13d, byte [rax+r12]
    lea rax, [dir_dy8]
    movsx r14d, byte [rax+r12]
    mov eax, [rbx+ANT.x8]
    add eax, r13d
    mov r12d, eax               ; nx8
    mov eax, [rbx+ANT.y8]
    add eax, r14d
    mov r13d, eax               ; ny8
    ; target tile blocked?
    mov eax, r12d
    sar eax, 3
    mov r14d, eax               ; ttx
    mov eax, r13d
    sar eax, 3
    cmp r14d, 0
    jl .blocked
    cmp r14d, GRID_W-1
    jg .blocked
    cmp eax, 0
    jl .blocked
    cmp eax, GRID_H-1
    jg .blocked
    TILE_IDX rcx, r14, rax
    lea rax, [terrain]
    cmp byte [rax+rcx], T_STONE
    jne .do_move
.blocked:
    call ant_pick_free_dir
    mov [rbx+ANT.dir], eax
    jmp .ret
.do_move:
    mov [rbx+ANT.x8], r12d
    mov [rbx+ANT.y8], r13d
.ret:
    pop r14
    pop r13
    pop r12
    ret

; ---------------------------------------------------------------
; ant_decide(rbx = ant) -> eax = 1 if COLLECT/UNLOAD entered, else 0
; ---------------------------------------------------------------
ant_decide:
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    inc dword [rbx+ANT.dist]
    dec dword [rbx+ANT.energy]
    mov eax, [rbx+ANT.x8]
    sar eax, 3
    mov r12d, eax               ; tx
    mov eax, [rbx+ANT.y8]
    sar eax, 3
    mov r13d, eax               ; ty
    TILE_IDX r14, r12, r13      ; tile index

    cmp dword [rbx+ANT.state], ST_SEARCH
    jne .returning

    ; ---- SEARCHING ----
    lea rax, [food_qty]
    cmp byte [rax+r14], 0
    je .no_food
    dec byte [rax+r14]
    mov dword [rbx+ANT.carrying], 1
    mov dword [rbx+ANT.state], ST_COLLECT
    mov dword [rbx+ANT.timer], 6
    mov eax, 1
    jmp .out
.no_food:
    mov edi, r14d
    mov esi, PHERO_NEST_DEPOSIT
    call phero_deposit_nest
    cmp dword [rbx+ANT.energy], 0
    jg .search_dir
    mov dword [rbx+ANT.state], ST_RETURN   ; tired: head home
    jmp .returning
.search_dir:
    mov edi, r12d
    mov esi, r13d
    mov edx, [rbx+ANT.dir]
    xor ecx, ecx                ; mode 0 = follow food pheromone
    call choose_dir
    mov [rbx+ANT.dir], eax
    xor eax, eax
    jmp .out

.returning:
    cmp r12d, [nest_tx]
    jne .not_nest
    cmp r13d, [nest_ty]
    jne .not_nest
    mov dword [rbx+ANT.state], ST_UNLOAD
    mov dword [rbx+ANT.timer], 6
    mov eax, 1
    jmp .out
.not_nest:
    cmp dword [rbx+ANT.carrying], 0
    je .no_deposit
    mov edi, r14d
    mov esi, PHERO_FOOD_DEPOSIT
    call phero_deposit_food
.no_deposit:
    mov edi, r12d
    mov esi, r13d
    mov edx, [rbx+ANT.dir]
    mov ecx, 1                  ; mode 1 = follow nest pheromone
    call choose_dir
    mov [rbx+ANT.dir], eax
    xor eax, eax
.out:
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    ret

; ---------------------------------------------------------------
; choose_dir(edi=tx, esi=ty, edx=curdir, ecx=mode) -> eax = new dir
; Weighted pick over curdir + {-2,-1,0,1,2}; weight grows with the
; relevant pheromone in the candidate neighbour tile, 0 if blocked.
; ---------------------------------------------------------------
choose_dir:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r14d, edi               ; tx
    mov r15d, esi               ; ty
    mov r12d, edx               ; curdir
    mov r13d, ecx               ; mode
    sub rsp, 48                 ; locals: [rsp]=total [rsp+8]=roll [rsp+16]=picked

    ; small chance of a fully random new heading
    mov edi, 100
    call rng_below
    cmp eax, 4
    jae .weighted
    mov edi, 8
    call rng_below
    jmp .done_store
.weighted:
    mov dword [rsp], 0          ; total
    xor ebx, ebx                ; i
.pass1:
    lea rax, [rel_off]
    mov eax, [rax+rbx*4]
    add eax, r12d
    and eax, 7                  ; cand dir
    mov edi, eax
    call cand_weight            ; preserves rbx
    add [rsp], eax              ; total
    inc ebx
    cmp ebx, 5
    jb .pass1
    cmp dword [rsp], 0
    je .keep
    mov edi, [rsp]
    call rng_below
    mov [rsp+8], eax            ; roll in [0,total)
    xor ebx, ebx
    mov dword [rsp+16], -1
.pass2:
    lea rax, [rel_off]
    mov eax, [rax+rbx*4]
    add eax, r12d
    and eax, 7
    mov edi, eax
    call cand_weight            ; preserves rbx
    sub [rsp+8], eax
    jge .next_c
    lea rax, [rel_off]
    mov eax, [rax+rbx*4]
    add eax, r12d
    and eax, 7
    mov [rsp+16], eax
    jmp .done_pick
.next_c:
    inc ebx
    cmp ebx, 5
    jb .pass2
.done_pick:
    mov eax, [rsp+16]
    cmp eax, 0
    jge .done_store
.keep:
    mov eax, r12d
    jmp .done_store
.done_store:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; cand_weight(edi = canddir) -> eax = weight
; Uses choose_dir's preserved regs (r12=curdir unused here by value,
; r13=mode, r14=tx, r15=ty). Clobbers rcx,rdx,rsi,rdi,r8-r11,rax.
cand_weight:
    push rbx
    mov ebx, edi                ; canddir
    lea rax, [dir_dx8]
    movsx r8d, byte [rax+rbx]
    lea rax, [dir_dy8]
    movsx r9d, byte [rax+rbx]
    mov edi, r14d
    add edi, r8d                ; ntx
    mov esi, r15d
    add esi, r9d                ; nty
    ; blocked?
    cmp edi, 0
    jl .zero
    cmp edi, GRID_W-1
    jg .zero
    cmp esi, 0
    jl .zero
    cmp esi, GRID_H-1
    jg .zero
    push rdi
    push rsi
    TILE_IDX rax, rdi, rsi
    lea rcx, [terrain]
    cmp byte [rcx+rax], T_STONE
    pop rsi
    pop rdi
    je .zero
    cmp r13d, 0
    jne .nest_mode
    call phero_food_at
    jmp .have
.nest_mode:
    call phero_nest_at
.have:
    shr eax, PHERO_WEIGHT_SHIFT  ; pheromone contribution
    add eax, 6                  ; base exploration weight
    ; returning ants also get a direct home gradient (nest pheromone
    ; alone is too flat after diffusion)
    cmp r13d, 1
    jne .no_home_bias
    mov r8d, r14d
    sub r8d, [nest_tx]
    jge .hb1
    neg r8d
.hb1:
    mov r9d, r15d
    sub r9d, [nest_ty]
    jge .hb2
    neg r9d
.hb2:
    add r8d, r9d                ; current manhattan distance
    mov r9d, edi
    sub r9d, [nest_tx]
    jge .hb3
    neg r9d
.hb3:
    mov r10d, esi
    sub r10d, [nest_ty]
    jge .hb4
    neg r10d
.hb4:
    add r9d, r10d               ; neighbour manhattan distance
    sub r8d, r9d                ; >0 when the neighbour is closer
    imul r8d, r8d, 60
    add eax, r8d
    test eax, eax
    jge .no_home_bias
    mov eax, 1
.no_home_bias:
    ; forward bias
    mov ecx, ebx
    sub ecx, r12d
    and ecx, 7
    cmp ecx, 0
    je .fwd0
    cmp ecx, 1
    je .fwd1
    cmp ecx, 7
    je .fwd1
    jmp .ret_w
.fwd0:
    add eax, 6
    jmp .ret_w
.fwd1:
    add eax, 3
.ret_w:
    pop rbx
    ret
.zero:
    xor eax, eax
    pop rbx
    ret
