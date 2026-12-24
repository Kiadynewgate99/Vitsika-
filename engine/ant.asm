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
extern food_kind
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
extern air_temp
extern forage_ok
extern metab_mask
extern nurse_transit
extern need_units
extern brood_total
extern ant_starved
extern flow_nest
extern flow_nest_surf
extern flow_store
extern flow_brood
extern climate_update
extern weather_tick
extern occ
extern patrol_r
extern occ_update
extern corpse_push
extern store_cap
extern food_mark
extern scent
extern scent_player
extern drop_notice
extern drop_delivered
extern recruit_level
extern food_tick
extern dig_plan
extern dig_finish
extern dig_pending
extern jobs_busy
extern flow_dig
extern dig_take_job
extern dig_abort
extern brood_tick
extern queen_tick
extern try_eat
extern feed_larva
extern flow_dir
extern colony_reset
extern ant_alive
extern food_eaten
extern free_larvae
extern larvae
extern brood_cells
extern rate_deliv
extern day_mark
extern evt_log
extern evt_head
extern evt_total

global init_colony
global food_deposit_amount
global dir_dx8
global dir_dy8
global dir_open
global sim_tick_all
global evt_push
global spawn_ant
global colony_census
global census_w
global census_s
global census_q
global census_health
global census_carriers
global dir_dx8
global dir_dy8

section .rodata
dir_dx8: db 1,1,0,-1,-1,-1,0,1
dir_dy8: db 0,1,1,1,0,-1,-1,-1
rel_off: dd -2,-1,0,1,2
fk_quality: db 3, 3, 6, 8, 5, 5     ; kind index 0..5 (none defaults to seeds)
fk_collect: db 6, 6, 8, 12, 8, 6    ; COLLECT ticks by kind

section .bss
census_w:      resd 1
census_s:      resd 1
census_q:      resd 1
census_health: resd 1
census_carriers: resd 1
food_low_flag: resd 1
cur_hvx:       resd 1
nav_layer:     resd 1     ; layer used by dir_open/choose_dir for the ant being decided (0 surface, 1 underground)
cur_hvy:       resd 1

section .text

; ---------------------------------------------------------------
; sim_tick_all() : one full simulation tick
; ---------------------------------------------------------------
sim_tick_all:
    push rbx
    inc dword [sim_ticks]
    call weather_tick
    call climate_update
    call occ_update
    call food_tick
    call phero_tick
    call brood_tick
    call queen_tick
    call dig_plan
    call ant_tick_all
    call env_tick
    ; low-store alert: fires once when the store drops under 1/8 of capacity,
    ; re-arms only after it recovers past 1/2 (no per-tick spam)
    mov eax, [store_cap]
    test eax, eax
    jz .no_low
    mov ecx, [food_stored]
    mov edx, ecx
    shl edx, 1
    cmp edx, eax
    jbe .chk_low
    mov dword [food_low_flag], 0
    jmp .no_low
.chk_low:
    cmp dword [food_low_flag], 0
    jne .no_low
    mov edx, ecx
    shl edx, 3
    cmp edx, eax
    jae .no_low
    mov dword [food_low_flag], 1
    mov edi, EVT_FOOD_LOW
    mov esi, ecx
    call evt_push
.no_low:
    ; once per in-game day, snapshot the delivery rate for the HUD
    mov eax, [sim_ticks]
    test eax, DAY_TICKS-1
    jnz .no_day
    mov eax, [deliveries]
    mov edx, eax
    sub eax, [day_mark]
    mov [rate_deliv], eax
    mov [day_mark], edx
.no_day:
    pop rbx
    ret

; ---------------------------------------------------------------
; evt_push(edi = code, esi = value) : append to the HUD event ring
; ---------------------------------------------------------------
evt_push:
    mov eax, [evt_head]
    lea rcx, [evt_log]
    mov [rcx+rax*8], edi
    mov [rcx+rax*8+4], esi
    inc eax
    cmp eax, EVT_LOG_SIZE
    jb .store
    xor eax, eax
.store:
    mov [evt_head], eax
    inc dword [evt_total]
    ret

; ---------------------------------------------------------------
; colony_census() : per-caste counts and mean worker energy (0..100)
; ---------------------------------------------------------------
colony_census:
    mov dword [census_w], 0
    mov dword [census_s], 0
    mov dword [census_q], 0
    mov dword [census_health], 0
    mov dword [census_carriers], 0
    lea rsi, [ants]
    xor ecx, ecx
    xor r8d, r8d                ; hunger sum (non-queens)
.loop:
    cmp ecx, [ant_count]
    jae .done
    mov eax, ecx
    imul eax, ANT_size
    cmp dword [rsi+rax+ANT.alive], 0
    je .next
    mov edx, [rsi+rax+ANT.caste]
    cmp edx, CASTE_QUEEN
    je .q
    cmp edx, CASTE_SOLDIER
    je .s
    inc dword [census_w]
    jmp .h
.s:
    inc dword [census_s]
.h:
    add r8d, [rsi+rax+ANT.hunger]
    cmp dword [rsi+rax+ANT.carrying], 0
    je .nc
    test dword [rsi+rax+ANT.quality], 16
    jz .nc
    inc dword [census_carriers]     ; carrying a unit of the dropped food
.nc:
    jmp .next
.q:
    inc dword [census_q]
.next:
    inc ecx
    jmp .loop
.done:
    mov ecx, [census_w]
    add ecx, [census_s]
    jz .ret
    mov eax, r8d
    xor edx, edx
    div ecx                     ; mean hunger
    imul eax, 100
    xor edx, edx
    mov ecx, HUNGER_MAX
    div ecx
    mov edx, 100
    sub edx, eax                ; health = 100 - hunger share
    jns .ok
    xor edx, edx
.ok:
    mov [census_health], edx
.ret:
    ret

; ---------------------------------------------------------------
; spawn_ant(edi = caste) -> eax = slot, or -1 when the array is full
; Reuses a dead slot first. The ant appears around the nest entrance.
; ---------------------------------------------------------------
spawn_ant:
    push rbx
    push r12
    push r13                    ; 3 pushes: rsp%16 == 0 before calls
    mov r13d, edi
    lea rbx, [ants]
    xor r12d, r12d
.scan:
    cmp r12d, [ant_count]
    jae .append
    mov eax, r12d
    imul eax, ANT_size
    cmp dword [rbx+rax+ANT.alive], 0
    je .have
    inc r12d
    jmp .scan
.append:
    cmp r12d, MAX_ANTS
    jae .fail
    inc dword [ant_count]
.have:
    mov eax, r12d
    imul eax, ANT_size
    add rbx, rax
    mov edi, MAX_AGE/2
    call rng_below
    add eax, MAX_AGE*3/4
    mov [rbx+ANT.lifespan], eax
    mov [rbx+ANT.caste], r13d
    mov dword [rbx+ANT.state], ST_IDLE
    mov dword [rbx+ANT.energy], ENERGY_MAX
    mov dword [rbx+ANT.carrying], 0
    mov dword [rbx+ANT.age], 0
    mov dword [rbx+ANT.hunger], 0
    mov dword [rbx+ANT.quality], 0
    mov dword [rbx+ANT.role], ROLE_NURSE
    mov dword [rbx+ANT.alive], 1
    mov dword [rbx+ANT.dist], 0
    mov dword [rbx+ANT.timer], 0
    ; born underground: spawn on a tile centre of a dug tile near the nest
    ; (retry until walkable; ants only decide at centres, off-grid would stall)
    mov dword [rbx+ANT.layer], 1
    mov r8d, 24
.place_try:
    mov edi, 7
    call rng_below
    sub eax, 3
    add eax, [nest_tx]
    lea edx, [eax*8+4]
    mov [rbx+ANT.x8], edx
    mov edi, 7
    call rng_below
    sub eax, 3
    add eax, [nest_ty]
    lea edx, [eax*8+4]
    mov [rbx+ANT.y8], edx
    mov eax, [rbx+ANT.x8]
    sar eax, 3
    mov edx, [rbx+ANT.y8]
    sar edx, 3
    TILE_IDX rcx, rax, rdx
    lea rax, [under_tiles]
    cmp byte [rax+rcx], U_ROCK
    jne .placed
    dec r8d
    jnz .place_try
    mov eax, [nest_tx]
    lea eax, [eax*8+4]
    mov [rbx+ANT.x8], eax
    mov eax, [nest_ty]
    lea eax, [eax*8+4]
    mov [rbx+ANT.y8], eax
.placed:
    mov edi, 8
    call rng_below
    mov [rbx+ANT.dir], eax
    mov eax, [rbx+ANT.x8]       ; home vector = true offset from the nest centre
    mov edx, [nest_tx]
    lea edx, [edx*8+4]
    sub eax, edx
    mov [rbx+ANT.hvx], eax
    mov eax, [rbx+ANT.y8]
    mov edx, [nest_ty]
    lea edx, [edx*8+4]
    sub eax, edx
    mov [rbx+ANT.hvy], eax
    inc dword [ant_alive]
    mov eax, r12d
    jmp .out
.fail:
    mov eax, -1
.out:
    pop r13
    pop r12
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
    lea rdi, [ants]
    xor eax, eax
    mov ecx, ANT_size*MAX_ANTS
    rep stosb                   ; every slot dead
    mov dword [ant_count], INIT_ANTS
    mov dword [ant_alive], INIT_ANTS
    mov dword [larvae], 0
    mov dword [rate_deliv], 0
    mov dword [day_mark], 0
    mov dword [evt_head], 0
    mov dword [evt_total], 0
    mov dword [food_low_flag], 0
    call colony_reset
    lea rdi, [evt_log]
    mov ecx, EVT_LOG_SIZE*2
    rep stosd
    xor r13d, r13d
.loop:
    cmp r13d, INIT_ANTS
    jae .done
    mov eax, r13d
    imul eax, ANT_size
    lea rbx, [ants+rax]
    mov edi, MAX_AGE/2
    call rng_below
    add eax, MAX_AGE*3/4
    mov [rbx+ANT.lifespan], eax
    mov dword [rbx+ANT.caste], CASTE_WORKER
    ; slot 0 is the queen, every 6th other adult a soldier
    test r13d, r13d
    jnz .not_queen
    mov dword [rbx+ANT.caste], CASTE_QUEEN
    mov dword [rbx+ANT.x8], QUEEN_TX*8+4
    mov dword [rbx+ANT.y8], QUEEN_TY*8+4
    mov dword [rbx+ANT.dir], 0
    jmp .common
.not_queen:
    mov eax, r13d
    xor edx, edx
    mov ecx, SOLDIER_EVERY
    div ecx
    cmp edx, SOLDIER_EVERY-1
    jne .place
    mov dword [rbx+ANT.caste], CASTE_SOLDIER
.place:
    mov r14d, 24
.place_try:
    ; spawn on a tile centre near the nest: a dug tile for workers,
    ; anywhere in the surface clearing for soldiers (surface duty)
    mov edi, 7
    call rng_below
    sub eax, 3
    add eax, [nest_tx]
    lea r12d, [eax*8+4]
    mov [rbx+ANT.x8], r12d
    mov edi, 7
    call rng_below
    sub eax, 3
    add eax, [nest_ty]
    lea r12d, [eax*8+4]
    mov [rbx+ANT.y8], r12d
    cmp dword [rbx+ANT.caste], CASTE_SOLDIER
    je .placed
    mov eax, [rbx+ANT.x8]
    sar eax, 3
    mov edx, [rbx+ANT.y8]
    sar edx, 3
    TILE_IDX rcx, rax, rdx
    lea rax, [under_tiles]
    cmp byte [rax+rcx], U_ROCK
    jne .placed
    dec r14d
    jnz .place_try
    mov eax, [nest_tx]
    lea eax, [eax*8+4]
    mov [rbx+ANT.x8], eax
    mov eax, [nest_ty]
    lea eax, [eax*8+4]
    mov [rbx+ANT.y8], eax
.placed:
    mov edi, 8
    call rng_below
    mov [rbx+ANT.dir], eax
.common:
    mov dword [rbx+ANT.state], ST_IDLE
    cmp dword [rbx+ANT.caste], CASTE_SOLDIER
    je .layer_surface
    mov dword [rbx+ANT.layer], 1    ; queen and workers start underground
    jmp .layer_done
.layer_surface:
    mov dword [rbx+ANT.layer], 0
.layer_done:
    mov dword [rbx+ANT.energy], ENERGY_MAX
    mov dword [rbx+ANT.carrying], 0
    mov edi, MAX_AGE*3/4        ; mixed-age colony (never older than the shortest lifespan)
    call rng_below
    mov [rbx+ANT.age], eax
    mov dword [rbx+ANT.role], ROLE_NURSE
    cmp eax, NURSE_AGE
    jb .role_ok
    mov dword [rbx+ANT.role], ROLE_FORAGER
.role_ok:
    mov edi, HUNGER_EAT*3/4
    call rng_below
    mov [rbx+ANT.hunger], eax
    mov eax, [rbx+ANT.x8]
    mov edx, [nest_tx]
    lea edx, [edx*8+4]
    sub eax, edx
    mov [rbx+ANT.hvx], eax
    mov eax, [rbx+ANT.y8]
    mov edx, [nest_ty]
    lea edx, [edx*8+4]
    sub eax, edx
    mov [rbx+ANT.hvy], eax
    mov dword [rbx+ANT.alive], 1
    mov dword [rbx+ANT.dist], 0
    mov dword [rbx+ANT.timer], 0
    inc r13d
    jmp .loop
.done:
    call climate_update
    pop r13
    pop r12
    pop rbx
    ret

; food_deposit_amount(edi = source richness 1..8, esi = steps since the food)
; -> eax = pheromone laid on this tile: scales with richness, halves every
;    PHERO_DECAY_STEPS steps (never less than 1).
food_deposit_amount:
    mov eax, PHERO_FOOD_DEPOSIT
    imul eax, edi
    shr eax, 1
    imul eax, PHERO_DECAY_STEPS
    lea ecx, [rsi+PHERO_DECAY_STEPS]
    xor edx, edx
    div ecx
    test eax, eax
    jnz .r
    mov eax, 1
.r: ret

; ---------------------------------------------------------------
; dir_open(edi = tx, esi = ty, edx = dir) -> eax = 1 if a full step from
; tile (tx,ty) in that direction is legal in the current nav_layer:
; inside the grid, target walkable (surface: not T_STONE; underground:
; not U_ROCK) and, for a diagonal, no cutting across the corner of two
; blocked tiles.
; Leaf routine: clobbers rax, rcx, rdx, r8-r11 only.
; ---------------------------------------------------------------
dir_open:
    lea rax, [dir_dx8]
    movsx r8d, byte [rax+rdx]
    lea rax, [dir_dy8]
    movsx r9d, byte [rax+rdx]
    mov r10d, edi
    add r10d, r8d               ; ntx
    mov r11d, esi
    add r11d, r9d               ; nty
    cmp r10d, 0
    jl .no
    cmp r10d, GRID_W-1
    jg .no
    cmp r11d, 0
    jl .no
    cmp r11d, GRID_H-1
    jg .no
    cmp dword [nav_layer], 1
    je .under_open
    lea rcx, [terrain]
    TILE_IDX rax, r10, r11
    cmp byte [rcx+rax], T_STONE
    je .no
    jmp .corner
.under_open:
    lea rcx, [under_tiles]
    TILE_IDX rax, r10, r11
    cmp byte [rcx+rax], U_ROCK
    je .no
.corner:
    test r8d, r8d
    jz .yes
    test r9d, r9d
    jz .yes
    cmp dword [nav_layer], 1
    je .corner_under
    mov eax, esi                ; (ntx, ty)
    imul eax, GRID_W
    add eax, r10d
    cmp byte [rcx+rax], T_STONE
    je .no
    mov eax, r11d               ; (tx, nty)
    imul eax, GRID_W
    add eax, edi
    cmp byte [rcx+rax], T_STONE
    je .no
    jmp .yes
.corner_under:
    lea rcx, [under_tiles]
    mov eax, esi                ; (ntx, ty)
    imul eax, GRID_W
    add eax, r10d
    cmp byte [rcx+rax], U_ROCK
    je .no
    mov eax, r11d               ; (tx, nty)
    imul eax, GRID_W
    add eax, edi
    cmp byte [rcx+rax], U_ROCK
    je .no
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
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
    mov eax, [rbx+ANT.layer]
    mov [nav_layer], eax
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
    mov edi, r13d
    sar edi, 3                  ; tx
    mov esi, r14d
    sar esi, 3                  ; ty
    call dir_open               ; keeps rdx
    test eax, eax
    jz .skip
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
    cmp dword [rbx+ANT.caste], CASTE_QUEEN
    je .ret                    ; the queen stays in her chamber
    jmp .moving                     ; every state ages and gets hungry
.timed:
    dec dword [rbx+ANT.timer]
    cmp dword [rbx+ANT.timer], 0
    jg .ret
    cmp r12d, ST_COLLECT
    je .fin_collect
    cmp r12d, ST_UNLOAD
    je .finish_unload
    cmp r12d, ST_EAT
    je .fin_eat
    cmp r12d, ST_DIG
    je .fin_dig
    mov dword [rbx+ANT.state], ST_IDLE      ; ST_WORK finished
    cmp dword [rbx+ANT.carrying], 0
    je .ret
    mov dword [rbx+ANT.state], ST_GO_BROOD  ; picked a unit: carry it to the brood
    jmp .ret
.fin_eat:
    mov dword [rbx+ANT.state], ST_IDLE
    jmp .ret
.fin_dig:
    mov edi, [rbx+ANT.job]
    call dig_finish                         ; the tile joins the chamber
    mov dword [rbx+ANT.energy], ENERGY_MAX
    mov dword [rbx+ANT.state], ST_IDLE
    jmp .ret
.fin_collect:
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
    mov eax, [rbx+ANT.quality]
    test eax, 16
    jz .no_alert                    ; ordinary food: no alert (otherwise a full store would never stop foraging)
    inc dword [drop_delivered]      ; one more unit of the player's food is home
    mov dword [recruit_level], RECRUIT_TICKS   ; the dropped pile is a rich find: the nest is alerted
.no_alert:
    mov dword [rbx+ANT.quality], 0
    mov dword [rbx+ANT.carrying], 0
.no_carry:
    mov dword [rbx+ANT.hvx], 0              ; at the nest the odometer is recalibrated
    mov dword [rbx+ANT.hvy], 0
    cmp dword [rbx+ANT.hunger], 100
    jb .fed
    call try_eat                            ; foragers are fed on return
.fed:
    mov dword [rbx+ANT.energy], ENERGY_MAX
    mov dword [rbx+ANT.state], ST_IDLE
    cmp dword [forage_ok], 0
    je .u_dir
    cmp dword [rbx+ANT.role], ROLE_FORAGER
    jne .u_dir
    mov dword [rbx+ANT.state], ST_SEARCH
.u_dir:
    mov eax, [rbx+ANT.dir]
    add eax, 4
    and eax, 7
    mov [rbx+ANT.dir], eax
    jmp .ret
.moving:
    cmp dword [metab_mask], 63      ; cold: the body ages four times slower
    jne .age_inc
    test dword [sim_ticks], 3
    jnz .age_skip
.age_inc:
    inc dword [rbx+ANT.age]
.age_skip:
    mov eax, [rbx+ANT.age]
    test eax, [metab_mask]          ; metabolism: faster when warm
    jnz .hok
    inc dword [rbx+ANT.hunger]
.hok:
    cmp dword [rbx+ANT.hunger], HUNGER_MAX
    jae .die_now
    cmp eax, [rbx+ANT.lifespan]
    jbe .alive_ok
.die_now:
    call corpse_push                ; the body stays visible for a while
    mov eax, [rbx+ANT.state]
    cmp eax, ST_GO_DIG
    je .free_digger
    cmp eax, ST_DIG
    jne .not_digger
.free_digger:
    mov edi, [rbx+ANT.job]
    call dig_abort                  ; the job waits for another worker
.not_digger:
    inc dword [ant_deaths]
    mov edi, EVT_DEATH
    mov esi, [rbx+ANT.caste]
    call evt_push
    cmp dword [rbx+ANT.hunger], HUNGER_MAX
    jb .not_starved
    inc dword [ant_starved]
.not_starved:
    cmp dword [rbx+ANT.carrying], 0
    je .no_drop
    cmp dword [rbx+ANT.role], ROLE_NURSE
    jne .drop
    mov r12d, [rbx+ANT.state]
    cmp r12d, ST_GO_BROOD
    je .pipeline
    cmp r12d, ST_WORK
    jne .drop                       ; recruited nurse carrying picked food: not in the pipeline
.pipeline:
    dec dword [nurse_transit]       ; the unit it carried leaves the pipeline
.drop:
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
    mov dword [rbx+ANT.alive], 0   ; real death: the slot is free for a newborn
    dec dword [ant_alive]
    mov dword [rbx+ANT.carrying], 0
    jmp .ret
.alive_ok:
    mov r12d, [rbx+ANT.state]
    cmp r12d, ST_DIG
    je .timed
    cmp r12d, ST_COLLECT
    je .timed
    cmp r12d, ST_UNLOAD
    je .timed
    cmp r12d, ST_EAT
    je .timed
    cmp r12d, ST_WORK
    je .timed
    ; a loaded ant walks slower: it stands still one tick in eight
    ; (phase 7 is distinct from the diagonal-idle phase below)
    cmp dword [rbx+ANT.carrying], 0
    je .no_load_penalty
    mov eax, [rbx+ANT.age]
    and eax, 7
    cmp eax, 7
    je .ret
.no_load_penalty:
    ; diagonal steps cover sqrt(2) tiles: idle one tick in four so the
    ; diagonal speed (~0.75) matches the straight one (~0.71 ideal)
    test dword [rbx+ANT.dir], 1
    jz .at_centre
    test dword [rbx+ANT.age], 3
    jz .ret
.at_centre:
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
    ; a heading is only ever committed at a centre, and only if the whole
    ; step is legal there: ants never bounce mid-tile and so stay on the grid
    mov eax, [rbx+ANT.layer]
    mov [nav_layer], eax
    mov edi, [rbx+ANT.x8]
    sar edi, 3
    mov esi, [rbx+ANT.y8]
    sar esi, 3
    mov edx, [rbx+ANT.dir]
    call dir_open
    test eax, eax
    jnz .move
    call ant_pick_free_dir
    mov [rbx+ANT.dir], eax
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
    ; legality follows the ant's layer: surface walks on non-stone terrain,
    ; underground walks only inside dug tiles (galleries/chambers)
    cmp dword [rbx+ANT.layer], 1
    je .check_under
    TILE_IDX rcx, r14, rax
    lea rdx, [terrain]
    cmp byte [rdx+rcx], T_STONE
    je .blocked
    jmp .check_corner
.check_under:
    TILE_IDX rcx, r14, rax
    lea rdx, [under_tiles]
    cmp byte [rdx+rcx], U_ROCK
    je .blocked
.check_corner:
    ; no cutting across the corner of two blocked tiles: when the step changes
    ; both tile coordinates, both orthogonal neighbours must be open
    mov r8d, [rbx+ANT.x8]
    sar r8d, 3                  ; current tx
    mov r9d, [rbx+ANT.y8]
    sar r9d, 3                  ; current ty
    cmp r8d, r14d
    je .do_move
    cmp r9d, eax
    je .do_move
    TILE_IDX r10, r14, r9       ; (ttx, ty)
    cmp dword [rbx+ANT.layer], 1
    je .corner_under_step
    cmp byte [rdx+r10], T_STONE
    je .blocked
    TILE_IDX r10, r8, rax       ; (tx, tty)
    cmp byte [rdx+r10], T_STONE
    jne .do_move
    jmp .blocked
.corner_under_step:
    cmp byte [rdx+r10], U_ROCK
    je .blocked
    TILE_IDX r10, r8, rax       ; (tx, tty)
    cmp byte [rdx+r10], U_ROCK
    jne .do_move
.blocked:
    ; safety net (cannot happen after the centre check): walk back to the
    ; centre along the same line so the ant stays aligned
    mov eax, [rbx+ANT.dir]
    add eax, 4
    and eax, 7
    mov [rbx+ANT.dir], eax
    jmp .ret
.do_move:
    mov eax, r12d                   ; path integration: the home vector follows every step
    sub eax, [rbx+ANT.x8]
    add [rbx+ANT.hvx], eax
    mov eax, r13d
    sub eax, [rbx+ANT.y8]
    add [rbx+ANT.hvy], eax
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
    mov eax, [rbx+ANT.x8]
    sar eax, 3
    mov r12d, eax               ; tx
    mov eax, [rbx+ANT.y8]
    sar eax, 3
    mov r13d, eax               ; ty
    TILE_IDX r14, r12, r13      ; tile index
    mov eax, [rbx+ANT.hvx]
    mov [cur_hvx], eax
    mov eax, [rbx+ANT.hvy]
    mov [cur_hvy], eax
    mov eax, [rbx+ANT.layer]
    mov [nav_layer], eax
    mov eax, [rbx+ANT.state]
    ; layer transitions: SEARCH underground means "leave the nest";
    ; nest jobs (store/brood/dig) from the surface must enter first
    cmp eax, ST_SEARCH
    je .maybe_exit
    cmp eax, ST_GO_STORE
    je .maybe_enter
    cmp eax, ST_GO_BROOD
    je .maybe_enter
    cmp eax, ST_GO_DIG
    je .maybe_enter
    jmp .dispatch
.maybe_exit:
    cmp dword [rbx+ANT.layer], 1
    jne .forager
    lea rdx, [flow_nest]
    call ant_nav
    test eax, eax
    jz .ret0
    mov dword [rbx+ANT.layer], 0
    mov [nav_layer], 0
    jmp .forager
.maybe_enter:
    cmp dword [rbx+ANT.layer], 1
    je .dispatch
    cmp r12d, [nest_tx]
    jne .enter_travel
    cmp r13d, [nest_ty]
    jne .enter_travel
    mov dword [rbx+ANT.layer], 1
    mov [nav_layer], 1
    jmp .dispatch
.enter_travel:
    lea rdx, [flow_nest_surf]
    call ant_nav
    test eax, eax
    jz .ret0
    mov dword [rbx+ANT.layer], 1
    mov [nav_layer], 1
    jmp .dispatch
.dispatch:
    cmp eax, ST_GO_EAT
    je .go_eat
    cmp eax, ST_GO_STORE
    je .go_store
    cmp eax, ST_GO_BROOD
    je .go_brood
    cmp eax, ST_GO_DIG
    je .go_dig
    cmp dword [rbx+ANT.caste], CASTE_SOLDIER
    je .soldier
    cmp eax, ST_IDLE
    je .idle
    jmp .forager

.soldier:
    cmp dword [rbx+ANT.layer], 1
    jne .soldier_hunger
    cmp dword [rbx+ANT.hunger], HUNGER_EAT
    jae .soldier_hunger
    lea rdx, [flow_nest]            ; ate underground: go back on surface duty
    call ant_nav
    test eax, eax
    jz .ret0
    mov dword [rbx+ANT.layer], 0
    mov [nav_layer], 0
    xor eax, eax
    jmp .out
.soldier_hunger:
    cmp dword [rbx+ANT.hunger], HUNGER_EAT
    jb .patrol
    mov dword [rbx+ANT.state], ST_GO_EAT
    jmp .go_eat

; wander near the nest (soldiers, and workers with nothing to do)
.patrol:
    mov eax, r12d
    sub eax, [nest_tx]
    jge .p1
    neg eax
.p1:
    mov edx, r13d
    sub edx, [nest_ty]
    jge .p2
    neg edx
.p2:
    add eax, edx
    mov ecx, 2                  ; mode 2 = wander, no pheromone
    cmp eax, [patrol_r]
    jle .p_go
    mov ecx, 1                  ; too far: walk back
.p_go:
    mov edi, r12d
    mov esi, r13d
    mov edx, [rbx+ANT.dir]
    call choose_dir
    mov [rbx+ANT.dir], eax
    xor eax, eax
    jmp .out

.idle:
    cmp dword [rbx+ANT.hunger], HUNGER_EAT
    jb .idle_ok
    mov dword [rbx+ANT.state], ST_GO_EAT
    jmp .go_eat
.idle_ok:
    cmp dword [dig_pending], 0          ; a dig site is waiting for a worker
    je .no_dig_job
    cmp dword [jobs_busy], MAX_JOBS
    jae .no_dig_job
    call dig_take_job
    cmp eax, -1
    je .no_dig_job
    mov [rbx+ANT.job], eax
    mov dword [rbx+ANT.state], ST_GO_DIG
    jmp .go_dig
.no_dig_job:
    cmp dword [rbx+ANT.role], ROLE_NURSE
    jne .idle_forager
    cmp dword [rbx+ANT.age], NURSE_AGE
    jb .nurse_work
    mov dword [rbx+ANT.role], ROLE_FORAGER   ; grown up: goes foraging
    jmp .idle_forager
.nurse_work:
    mov eax, [need_units]
    cmp eax, [nurse_transit]
    jle .no_nursing
    cmp dword [food_stored], 0
    jne .nursing
.no_nursing:
    cmp dword [recruit_level], 0       ; mass recruitment: a nurse with nothing to do joins in
    jg .idle_forager
    jmp .patrol
.nursing:
    mov dword [rbx+ANT.state], ST_GO_STORE
    jmp .go_store
.idle_forager:
    cmp dword [forage_ok], 0
    je .patrol
    mov dword [rbx+ANT.state], ST_SEARCH
    cmp dword [rbx+ANT.layer], 1
    jne .forager                    ; underground: exit via .maybe_exit next centre
    xor eax, eax
    jmp .out

; ---- foragers (SEARCH / RETURN) ----
.forager:
    inc dword [rbx+ANT.dist]
    dec dword [rbx+ANT.energy]
    mov edi, PI_NOISE           ; odometer error: the home vector drifts
    call rng_below
    sub eax, 2
    add [rbx+ANT.hvx], eax
    mov edi, PI_NOISE
    call rng_below
    sub eax, 2
    add [rbx+ANT.hvy], eax
    mov eax, [rbx+ANT.hvx]
    mov [cur_hvx], eax
    mov eax, [rbx+ANT.hvy]
    mov [cur_hvy], eax
    cmp dword [rbx+ANT.state], ST_SEARCH
    jne .returning

    ; ---- SEARCHING ----
    lea rax, [food_qty]
    cmp byte [rax+r14], 0
    je .no_food
    movzx r8d, byte [rax+r14]       ; quantity before pickup (richness bonus)
    dec byte [rax+r14]
    lea rax, [food_kind]
    movzx r15d, byte [rax+r14]      ; kind of the source picked
    cmp r15d, FK_PILE
    jbe .kind_ok
    xor r15d, r15d
.kind_ok:
    lea rax, [fk_quality]
    movzx ecx, byte [rax+r15]       ; base richness by kind
    cmp r8d, 100
    jb .q_no_bonus
    inc ecx
.q_no_bonus:
    cmp ecx, PHERO_QMAX
    jbe .q_ok
    mov ecx, PHERO_QMAX
.q_ok:
    mov [rbx+ANT.quality], ecx
    lea rax, [food_mark]
    cmp byte [rax+r14], 0           ; food the player dropped: remember it for the statistics
    je .not_marked
    or dword [rbx+ANT.quality], 16
    lea rdx, [food_qty]
    cmp byte [rdx+r14], 0
    jne .not_marked
    mov byte [rax+r14], 0
.not_marked:
    mov dword [rbx+ANT.dist], 0     ; steps since the food was found
    mov dword [rbx+ANT.carrying], 1
    mov dword [rbx+ANT.state], ST_COLLECT
    lea rax, [fk_collect]
    movzx eax, byte [rax+r15]
    mov [rbx+ANT.timer], eax
    mov eax, 1
    jmp .out
.no_food:
    lea rax, [scent_player]
    cmp byte [rax+r14], 0           ; inside the odour of dropped food: it notices
    je .no_scent_here
    call drop_notice
.no_scent_here:
    mov edi, r14d
    mov esi, PHERO_NEST_DEPOSIT
    call phero_deposit_nest
    cmp dword [forage_ok], 0
    je .go_home                 ; too cold / store full: back to the nest
    cmp dword [rbx+ANT.hunger], HUNGER_EAT
    jae .go_home                ; hungry: back to eat
    cmp dword [rbx+ANT.energy], 0
    jg .search_dir
.go_home:
    mov dword [rbx+ANT.state], ST_RETURN
    jmp .returning
.search_dir:
    mov edi, EXPLORER_ODDS      ; some decisions ignore the trail: scouting keeps finding new sources
    call rng_below
    xor ecx, ecx                ; mode 0 = follow food pheromone
    test eax, eax
    jnz .sd_go
    mov ecx, 2                  ; mode 2 = explore
.sd_go:
    mov edi, r12d
    mov esi, r13d
    mov edx, [rbx+ANT.dir]
    call choose_dir
    mov [rbx+ANT.dir], eax
    xor eax, eax
    jmp .out

.returning:
    cmp r12d, [nest_tx]
    jne .not_nest
    cmp r13d, [nest_ty]
    jne .not_nest
    mov dword [rbx+ANT.layer], 1    ; through the entrance: unload underground
    mov [nav_layer], 1
    mov dword [rbx+ANT.state], ST_UNLOAD
    mov dword [rbx+ANT.timer], 6
    mov eax, 1
    jmp .out
.not_nest:
    cmp dword [rbx+ANT.carrying], 0
    je .no_deposit
    mov edi, [rbx+ANT.quality]      ; richer source and fresher memory -> stronger mark
    and edi, 15
    mov esi, [rbx+ANT.dist]
    call food_deposit_amount
    mov esi, eax
    mov edi, r14d
    call phero_deposit_food
.no_deposit:
    ; close to the nest the ant recognises it (landmarks, odour): true gradient
    mov eax, r12d
    sub eax, [nest_tx]
    jge .n1
    neg eax
.n1:
    mov edx, r13d
    sub edx, [nest_ty]
    jge .n2
    neg edx
.n2:
    add eax, edx
    cmp eax, NEST_SIGHT
    jg .far
    cmp dword [rbx+ANT.layer], 1
    je .near_under
    lea rdx, [flow_nest_surf]       ; surface: exact descent to the entrance tile
    call ant_nav
    xor eax, eax
    jmp .out
.near_under:
    lea rdx, [flow_nest]
    call ant_nav
    xor eax, eax
    jmp .out
.far:
    ; far away: only the noisy home vector and the nest odour guide it
    mov edi, r12d
    mov esi, r13d
    mov edx, [rbx+ANT.dir]
    mov ecx, 1                  ; mode 1 = home vector + nest pheromone
    call choose_dir
    mov [rbx+ANT.dir], eax
    xor eax, eax
    jmp .out

; ---- inside the nest: flow-field movement ----
.go_dig:
    mov eax, [rbx+ANT.job]
    imul eax, GRID_CELLS
    lea rdx, [flow_dig]
    add rdx, rax
    movzx eax, byte [rdx+r14]       ; a worker digs the face in front of it: stopping next to the
    cmp eax, 1                      ; tile is enough (a surface stone cannot be stepped on)
    jbe .dig_here
    call ant_nav
    test eax, eax
    jz .ret0
.dig_here:
    mov dword [rbx+ANT.state], ST_DIG
    mov dword [rbx+ANT.timer], DIG_TICKS
    mov eax, 1
    jmp .out
.go_eat:
    cmp dword [rbx+ANT.layer], 1
    je .eat_under
    cmp r12d, [nest_tx]             ; surface ant (soldier): reach the entrance first
    jne .eat_travel
    cmp r13d, [nest_ty]
    jne .eat_travel
    mov dword [rbx+ANT.layer], 1
    mov [nav_layer], 1
.eat_under:
    lea rdx, [flow_nest]
    call ant_nav
    test eax, eax
    jz .ret0
    mov dword [rbx+ANT.state], ST_EAT
    mov dword [rbx+ANT.timer], 8
    call try_eat
    mov eax, 1
    jmp .out
.eat_travel:
    lea rdx, [flow_nest_surf]
    call ant_nav
    test eax, eax
    jz .ret0
    mov dword [rbx+ANT.layer], 1
    mov [nav_layer], 1
    jmp .eat_under
.go_store:
    lea rdx, [flow_store]
    call ant_nav
    test eax, eax
    jz .ret0
    mov dword [rbx+ANT.state], ST_WORK
    mov dword [rbx+ANT.timer], 6
    mov dword [rbx+ANT.carrying], 0
    mov eax, [need_units]
    cmp eax, [nurse_transit]
    jle .took
    cmp dword [food_stored], 0
    je .took
    dec dword [food_stored]     ; one unit leaves the store for a larva
    inc dword [nurse_transit]
    mov dword [rbx+ANT.carrying], 1
.took:
    mov eax, 1
    jmp .out
.go_brood:
    lea rdx, [flow_brood]
    call ant_nav
    test eax, eax
    jz .ret0
    mov dword [rbx+ANT.state], ST_WORK
    mov dword [rbx+ANT.timer], 8
    call feed_larva
    test eax, eax
    jz .refund
    inc dword [food_spent]
    jmp .fed
.refund:
    inc dword [food_stored]     ; nobody needed it any more: back to the store
.fed:
    dec dword [nurse_transit]
    mov dword [rbx+ANT.carrying], 0
    mov eax, 1
    jmp .out
.ret0:
    xor eax, eax
.out:
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    ret

; ant_nav(rbx = ant, r12/r13 = tile, r14 = tile index, rdx = flow field)
; -> eax = 1 when the ant stands on the field's target, else it picks the
; steepest-descent heading and returns 0.
ant_nav:
    mov eax, [rbx+ANT.layer]
    mov [nav_layer], eax
    movzx eax, byte [rdx+r14]
    test eax, eax
    jz .arrived
    mov edi, r12d
    mov esi, r13d
    call flow_dir
    test eax, eax
    js .stay
    mov [rbx+ANT.dir], eax
.stay:
    xor eax, eax
    ret
.arrived:
    mov eax, 1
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
    mov edx, ebx
    mov edi, r14d
    mov esi, r15d
    call dir_open
    test eax, eax
    jz .zero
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
    cmp dword [nav_layer], 1
    je .cw_under
    lea rcx, [terrain]
    cmp byte [rcx+rax], T_STONE
    pop rsi
    pop rdi
    je .zero
    jmp .cw_ok
.cw_under:
    lea rcx, [under_tiles]
    cmp byte [rcx+rax], U_ROCK
    pop rsi
    pop rdi
    je .zero
.cw_ok:
    cmp r13d, 0
    je .food_mode
    cmp r13d, 2
    je .no_phero
    call phero_nest_at
    jmp .have
.food_mode:
    call phero_food_at
    jmp .have
.no_phero:
    xor eax, eax
.have:
    shr eax, PHERO_WEIGHT_SHIFT  ; pheromone contribution
    test r13d, r13d
    jnz .linear
    mov ecx, eax                ; food trails: choice ~ (concentration)^2, saturating
    imul eax, ecx
    shr eax, 2
    cmp eax, 1600                ; monotone: a stronger trail is always preferred
    jbe .linear
    mov eax, 1600
.linear:
    add eax, 6                  ; base exploration weight
    test r13d, r13d
    jnz .no_scent
    lea r8, [dir_dx8]           ; direct perception: food within two tiles pulls the ant
    movsx ecx, byte [r8+rbx]
    add ecx, r14d
    lea r8, [dir_dy8]
    movsx edx, byte [r8+rbx]
    add edx, r15d
    imul edx, GRID_W
    add edx, ecx
    lea r8, [scent]
    movzx ecx, byte [r8+rdx]
    imul ecx, ecx, SCENT_W
    add eax, ecx
.no_scent:
    ; returning ants also get a direct home gradient (nest pheromone
    ; alone is too flat after diffusion)
    cmp r13d, 1
    jne .no_home_bias
    lea r10, [dir_dx8]
    movsx r8d, byte [r10+rbx]
    shl r8d, 3
    add r8d, [cur_hvx]          ; home vector after the step
    lea r10, [dir_dy8]
    movsx r9d, byte [r10+rbx]
    shl r9d, 3
    add r9d, [cur_hvy]
    test r8d, r8d
    jns .a1
    neg r8d
.a1:
    test r9d, r9d
    jns .a2
    neg r9d
.a2:
    add r8d, r9d                ; |hv| after the step
    mov r10d, [cur_hvx]
    test r10d, r10d
    jns .a3
    neg r10d
.a3:
    mov r11d, [cur_hvy]
    test r11d, r11d
    jns .a4
    neg r11d
.a4:
    add r10d, r11d              ; |hv| now
    sub r10d, r8d               ; > 0 when the step brings it closer to home
    imul r10d, r10d, HOME_BIAS_PI
    add eax, r10d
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
    ; congestion: a crowded tile is less attractive, so a big colony spreads out
    lea r8, [dir_dx8]
    movsx ecx, byte [r8+rbx]
    add ecx, r14d
    lea r8, [dir_dy8]
    movsx edx, byte [r8+rbx]
    add edx, r15d
    imul edx, GRID_W
    add edx, ecx
    lea r8, [occ]
    movzx ecx, byte [r8+rdx]
    mov r9d, CONG_K
    imul eax, r9d
    add ecx, r9d
    xor edx, edx
    div ecx                     ; weight * K / (K + ants already there)
    test eax, eax
    jnz .cong_ok
    mov eax, 1
.cong_ok:
    pop rbx
    ret
.zero:
    xor eax, eax
    pop rbx
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
