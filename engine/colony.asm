; FORMIC / Vitsika — engine/colony.asm
; Colony biology: climate, individual hunger (meals from the store), the queen's
; egg laying, the brood (egg -> larva -> pupa -> adult, larvae must be fed by
; nurses or they die) and breadth-first flow fields used for movement inside
; the nest.

default rel
%include "include/constants.inc"
%include "include/structures.inc"
%include "include/macros.inc"

extern sim_ticks
extern food_stored
extern food_eaten
extern food_spent
extern ant_alive
extern ants_born
extern larvae
extern brood_cells
extern free_larvae
extern terrain
extern nest_tx
extern nest_ty
extern spawn_ant
extern recruit_level
extern under_tiles
extern rng_below
extern ui_world_dirty
extern ants
extern ant_count
extern evt_push
extern build_flows
extern dir_dx8
extern dir_dy8
extern dir_open
extern rain_level

global air_temp
global forage_ok
global metab_mask
global meal_credit
global nurse_transit
global need_units
global brood_total
global occ
global patrol_r
global occ_update
global store_cap
global brood_cap
global storage_tiles
global dug_total
global dig_pending
global jobs_busy
global housing_cap
global carved_tiles
global room_tiles
global dig_queue
global job_used
global job_q
global flow_dig
global dig_take_job
global dig_abort
global dq_add
global chambers_recount
global dig_plan
global dig_finish
global corpse
global corpse_head
global corpse_push
global ant_starved
global brood
global flow_nest
global flow_nest_surf
global flow_layer
global flow_store
global flow_brood
global climate_update
global colony_reset
global try_eat
global feed_larva
global brood_tick
global queen_tick
global brood_add
global flow_build
global flow_dir
global calendar_day
global season_of_day
global season_index
global day_in_season

struc BR
    .stage  resd 1       ; 0 empty, 1 egg, 2 larva, 3 pupa
    .timer  resd 1
    .fed    resd 1
    .starve resd 1
endstruc

section .rodata
season_base: db 14, 26, 15, 3            ; spring summer autumn winter (deg C)
diurnal:     db -3,-1,2,4,5,6,6,5,3,1,-2,-4,-5,-6,-6,-5   ; 16 slots of 90 min, slot 0 = 06:00
fl_dx: db 1, 0, -1, 0
fl_dy: db 0, 1, 0, -1

section .bss
air_temp:      resd 1
forage_ok:     resd 1
metab_mask:    resd 1
meal_credit:   resd 1
nurse_transit: resd 1
need_units:    resd 1
brood_total:   resd 1
ant_starved:   resd 1
egg_timer:     resd 1
brood:         resb BR_size*BROOD_MAX
flow_nest:     resb GRID_CELLS
flow_nest_surf: resb GRID_CELLS     ; surface BFS to the nest entrance (returning foragers)
flow_store:    resb GRID_CELLS
flow_brood:    resb GRID_CELLS
flow_layer:    resd 1               ; layer flow_build walks: 0 surface terrain, 1 underground tiles
flow_queue:    resw GRID_CELLS
flow_dig:      resb GRID_CELLS*MAX_JOBS
dig_queue:     resd 3*DIG_QUEUE_MAX
job_used:      resd MAX_JOBS
job_q:         resd MAX_JOBS
dig_pending:   resd 1
jobs_busy:     resd 1
housing_cap:   resd 1
carved_tiles:  resd 1
room_tiles:    resd 1
store_cap:     resd 1
brood_cap:     resd 1
storage_tiles: resd 1
dug_total:     resd 1
occ:           resb GRID_CELLS      ; ants per tile (refreshed every tick)
corpse:        resd 4*CORPSE_MAX    ; x8, y8, dir | caste<<8, tick+1 (0 = empty)
corpse_head:   resd 1
patrol_r:      resd 1               ; wander radius of idle ants, grows with the population

section .text

colony_reset:
    lea rdi, [brood]
    xor eax, eax
    mov ecx, BR_size*BROOD_MAX
    rep stosb
    mov dword [brood_total], 0
    mov dword [nurse_transit], 0
    mov dword [need_units], 0
    mov dword [meal_credit], 0
    mov dword [ant_starved], 0
    mov dword [egg_timer], 0
    mov dword [dig_pending], 0
    mov dword [jobs_busy], 0
    mov dword [dug_total], 0
    lea rdi, [dig_queue]
    xor eax, eax
    mov ecx, 3*DIG_QUEUE_MAX
    rep stosd
    lea rdi, [job_used]
    mov ecx, MAX_JOBS
    rep stosd
    call chambers_recount
    mov dword [corpse_head], 0
    lea rdi, [corpse]
    xor eax, eax
    mov ecx, 4*CORPSE_MAX
    rep stosd
    mov dword [air_temp], 14
    mov dword [metab_mask], 31
    ret

; chambers_recount(): capacities follow the dug tiles
chambers_recount:
    lea rax, [under_tiles]
    xor ecx, ecx
    xor edx, edx                    ; storage tiles
    xor r8d, r8d                    ; brood tiles
    xor r10d, r10d                  ; room tiles
    xor r11d, r11d                  ; all dug tiles
.l: movzx r9d, byte [rax+rcx]
    test r9d, r9d
    jz .n
    inc r11d
    cmp r9d, U_STORAGE
    jne .b
    inc edx
.b: cmp r9d, U_BROOD
    jne .r
    inc r8d
.r: cmp r9d, U_ROOM
    jne .n
    inc r10d
.n: inc ecx
    cmp ecx, GRID_CELLS
    jb .l
    mov [storage_tiles], edx
    imul edx, edx, STORE_PER_TILE
    mov [store_cap], edx
    mov [brood_cells], r8d
    imul r8d, r8d, BROOD_PER_TILE
    cmp r8d, BROOD_MAX
    jle .ok
    mov r8d, BROOD_MAX
.ok:
    mov [brood_cap], r8d
    mov [room_tiles], r10d
    mov [carved_tiles], r11d
    ; only living-quarters tiles house ants: tunnels, storage, brood and
    ; queen chambers contribute zero housing capacity
    imul r10d, r10d, HOUSING_PER_TILE
    mov [housing_cap], r10d
    ret

; dq_add(edi = tile, esi = type) -> eax = 1 when queued
dq_add:
    lea rax, [dig_queue]
    xor ecx, ecx
.f: cmp dword [rax+8], 0
    je .got
    add rax, DQ_SIZE
    inc ecx
    cmp ecx, DIG_QUEUE_MAX
    jb .f
    xor eax, eax
    ret
.got:
    mov [rax], edi
    mov [rax+4], esi
    mov dword [rax+8], 1
    inc dword [dig_pending]
    mov eax, 1
    ret

; dq_has(edi = tile) -> eax = 1 if the tile already waits in the queue / is being dug
dq_has:
    lea rax, [dig_queue]
    xor ecx, ecx
.f: cmp dword [rax+8], 0
    je .n
    cmp [rax], edi
    je .yes
.n: add rax, DQ_SIZE
    inc ecx
    cmp ecx, DIG_QUEUE_MAX
    jb .f
    xor eax, eax
    ret
.yes:
    mov eax, 1
    ret

; dq_count(edi = type) -> eax = queued entries of that type
dq_count:
    lea rax, [dig_queue]
    xor ecx, ecx
    xor edx, edx
.f: cmp dword [rax+8], 0
    je .n
    cmp [rax+4], edi
    jne .n
    inc edx
.n: add rax, DQ_SIZE
    inc ecx
    cmp ecx, DIG_QUEUE_MAX
    jb .f
    mov eax, edx
    ret

; site_free(edi = tile) -> eax = 1 when a growth site: rock, not a surface
; stone, away from the map edge and the nest entrance, not queued yet.
; Returns ecx = tx, edx = ty.
site_free:
    push rbx
    mov ebx, edi
    lea rax, [under_tiles]
    cmp byte [rax+rbx], U_ROCK
    jne .no
    lea rax, [terrain]
    cmp byte [rax+rbx], T_STONE
    je .no
    mov eax, ebx
    xor edx, edx
    mov ecx, GRID_W
    div ecx                         ; eax = ty, edx = tx
    cmp edx, 2
    jl .no
    cmp edx, GRID_W-3
    jg .no
    cmp eax, 2
    jl .no
    cmp eax, GRID_H-3
    jg .no
    cmp edx, [nest_tx]
    jne .nn
    cmp eax, [nest_ty]
    je .no
.nn:
    push rax
    push rdx
    mov edi, ebx
    call dq_has
    mov r8d, eax
    pop rdx
    pop rax
    test r8d, r8d
    jnz .no
    mov ecx, edx
    mov edx, eax
    mov eax, 1
    pop rbx
    ret
.no:
    xor eax, eax
    pop rbx
    ret

; grow_adjacent(edi = type, esi = count) -> eax = tiles queued: the free rock
; tiles touching that kind of chamber, closest to its centre.
grow_adjacent:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    mov r12d, edi
    mov r13d, esi
    xor ebp, ebp
.again:
    cmp ebp, r13d
    jae .done
    mov r14d, 9999
    mov r15d, -1
    xor ebx, ebx
.s: cmp ebx, GRID_CELLS
    jae .sd
    lea rcx, [under_tiles]
    cmp byte [rcx+rbx-1], r12b
    je .adj
    cmp byte [rcx+rbx+1], r12b
    je .adj
    cmp byte [rcx+rbx-GRID_W], r12b
    je .adj
    cmp byte [rcx+rbx+GRID_W], r12b
    jne .sn
.adj:
    mov edi, ebx
    call site_free
    test eax, eax
    jz .sn
    mov esi, ecx                    ; tx
    mov edi, edx                    ; ty
    mov eax, STORE_TX
    mov edx, STORE_TY
    cmp r12d, U_BROOD
    jne .c1
    mov eax, BROOD_TX
    mov edx, BROOD_TY
.c1:
    cmp r12d, U_STORAGE
    je .sc
    cmp r12d, U_BROOD
    je .sc
    mov eax, [nest_tx]              ; living quarters stay close to the nest
    mov edx, [nest_ty]
.sc:
    sub eax, esi
    jns .p1
    neg eax
.p1:
    sub edx, edi
    jns .p2
    neg edx
.p2:
    add eax, edx
    cmp eax, r14d
    jge .sn
    mov r14d, eax
    mov r15d, ebx
.sn:
    inc ebx
    jmp .s
.sd:
    cmp r15d, -1
    je .done
    mov edi, r15d
    mov esi, r12d
    call dq_add
    test eax, eax
    jz .done
    inc ebp
    jmp .again
.done:
    mov eax, ebp
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; new_chamber(edi = type) -> eax = 1 when a tunnel and a 3x3 chamber were queued.
; The site is the free 7x7 patch of rock closest to the nest; the tunnel runs
; from the nearest dug tile (first along x, then along y).
new_chamber:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 8
    mov r12d, edi
    mov edi, GRID_CELLS
    call rng_below
    mov r13d, eax                   ; random start: ties are broken differently each time
    mov r14d, 9999
    mov r15d, -1
    xor ebx, ebx
.k: cmp ebx, GRID_CELLS
    jae .kd
    lea eax, [rbx+r13]
    xor edx, edx
    mov ecx, GRID_CELLS
    div ecx
    mov ebp, edx                    ; candidate tile
    mov eax, ebp
    xor edx, edx
    mov ecx, GRID_W
    div ecx                         ; eax = cy, edx = cx
    cmp edx, 4
    jl .kn
    cmp edx, GRID_W-5
    jg .kn
    cmp eax, 4
    jl .kn
    cmp eax, GRID_H-5
    jg .kn
    ; Manhattan distance to the nest: 5..16
    mov r8d, edx
    sub r8d, [nest_tx]
    jns .d1
    neg r8d
.d1:
    mov r9d, eax
    sub r9d, [nest_ty]
    jns .d2
    neg r9d
.d2:
    add r8d, r9d
    cmp r8d, 5
    jl .kn
    cmp r8d, 16
    jg .kn
    cmp r8d, r14d
    jge .kn
    ; the whole 7x7 patch must be untouched rock
    lea r10, [under_tiles]
    mov r9d, -3
.yy:
    mov r11d, -3
.xx:
    lea ecx, [rax+r9]               ; y
    imul ecx, GRID_W
    lea esi, [rdx+r11]              ; x
    add ecx, esi
    cmp byte [r10+rcx], U_ROCK
    jne .kn
    inc r11d
    cmp r11d, 3
    jle .xx
    inc r9d
    cmp r9d, 3
    jle .yy
    mov r14d, r8d
    mov r15d, ebp
.kn:
    inc ebx
    jmp .k
.kd:
    cmp r15d, -1
    je .fail
    ; nearest dug tile to the site (r15)
    mov eax, r15d
    xor edx, edx
    mov ecx, GRID_W
    div ecx
    mov r13d, edx                   ; cx
    mov ebp, eax                    ; cy
    mov r14d, 9999                  ; best distance
    xor ebx, ebx
    xor r10d, r10d                  ; nx
    xor r11d, r11d                  ; ny
.n: cmp ebx, GRID_CELLS
    jae .nd
    lea rax, [under_tiles]
    cmp byte [rax+rbx], U_ROCK
    je .nn2
    mov eax, ebx
    xor edx, edx
    mov ecx, GRID_W
    div ecx                         ; eax = y, edx = x
    mov r8d, edx
    sub r8d, r13d
    jns .e1
    neg r8d
.e1:
    mov r9d, eax
    sub r9d, ebp
    jns .e2
    neg r9d
.e2:
    add r8d, r9d
    cmp r8d, r14d
    jge .nn2
    mov r14d, r8d
    mov r10d, edx
    mov r11d, eax
.nn2:
    inc ebx
    jmp .n
.nd:
    cmp r14d, 9999
    je .fail
    ; tunnel: x first, then y
    mov ebx, r10d                   ; current x
    mov r14d, r11d                  ; current y
.tx:
    cmp ebx, r13d
    je .ty
    jl .xinc
    dec ebx
    jmp .xt
.xinc:
    inc ebx
.xt:
    mov edi, r14d
    imul edi, GRID_W
    add edi, ebx
    call .queue_tunnel
    jmp .tx
.ty:
    cmp r14d, ebp
    je .chamber
    jl .yinc
    dec r14d
    jmp .yt
.yinc:
    inc r14d
.yt:
    mov edi, r14d
    imul edi, GRID_W
    add edi, ebx
    call .queue_tunnel
    jmp .ty
.chamber:
    mov edi, ebp
    imul edi, GRID_W
    add edi, r13d
    mov esi, r12d
    call .queue_tile
    mov r14d, -1                    ; dy
.cy:
    mov ebx, -1                     ; dx
.cx:
    mov eax, r14d
    or eax, ebx
    jz .cnx                         ; the centre is already queued
    lea edi, [rbp+r14]
    imul edi, GRID_W
    lea eax, [r13+rbx]
    add edi, eax
    mov esi, r12d
    call .queue_tile
.cnx:
    inc ebx
    cmp ebx, 1
    jle .cx
    inc r14d
    cmp r14d, 1
    jle .cy
    mov eax, 1
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 8
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.queue_tunnel:
    mov esi, U_TUNNEL
.queue_tile:                        ; edi = tile, esi = type
    lea rax, [under_tiles]
    cmp byte [rax+rdi], U_ROCK
    jne .qt_done
    push rsi
    push rdi
    call dq_has
    pop rdi
    pop rsi
    test eax, eax
    jnz .qt_done
    cmp edi, [nest_ty]              ; never dig under the nest entrance itself
    mov eax, [nest_ty]
    imul eax, GRID_W
    add eax, [nest_tx]
    cmp edi, eax
    je .qt_done
    call dq_add
.qt_done:
    ret

; dig_plan(): every DIG_PLAN_TICKS the colony looks at its needs (store almost
; full, brood chamber almost full, nest almost full of ants) and queues work:
; enlarge the chamber, or dig a new one when it is already big.
dig_plan:
    mov eax, [sim_ticks]
    test eax, DIG_PLAN_TICKS-1
    jnz .ret
    cmp dword [dig_pending], 8
    jae .ret
    cmp dword [carved_tiles], MAX_CARVED
    jae .ret
    push rbx
    push r12
    sub rsp, 8
    ; ---- storage
    cmp dword [storage_tiles], MAX_STORE_TILES
    jae .brood
    mov eax, [food_stored]
    imul eax, 100
    mov ecx, [store_cap]
    imul ecx, 75
    cmp eax, ecx
    jl .brood
    mov edi, U_STORAGE
    call dq_count
    test eax, eax
    jnz .brood
    mov r12d, U_STORAGE
    mov ebx, [storage_tiles]
    call .grow
.brood:
    cmp dword [brood_cells], MAX_BROOD_TILES
    jae .room
    mov eax, [brood_total]
    imul eax, 100
    mov ecx, [brood_cap]
    imul ecx, 75
    cmp eax, ecx
    jl .room
    mov edi, U_BROOD
    call dq_count
    test eax, eax
    jnz .room
    mov r12d, U_BROOD
    mov ebx, [brood_cells]
    call .grow
.room:
    mov eax, [ant_alive]
    imul eax, 100
    mov ecx, [housing_cap]
    imul ecx, 85
    cmp eax, ecx
    jl .out
    mov edi, U_ROOM
    call dq_count
    test eax, eax
    jnz .out
    mov r12d, U_ROOM
    mov ebx, [room_tiles]
    call .grow
.out:
    add rsp, 8
    pop r12
    pop rbx
.ret:
    ret
.grow:                              ; r12d = chamber type, ebx = its size
    cmp ebx, GROW_MAX
    jae .newc
    test ebx, ebx
    jz .newc
    mov edi, r12d
    mov esi, 3
    call grow_adjacent
    test eax, eax
    jnz .gdone
.newc:
    mov edi, r12d
    call new_chamber
.gdone:
    ret

; dig_take_job() -> eax = job slot, or -1: a worker accepts the first waiting
; tile that touches an already dug tile (tunnels advance one tile at a time)
dig_take_job:
    push rbx
    push r12
    push r13
    xor r12d, r12d
.fs:
    cmp r12d, MAX_JOBS
    jae .none
    lea rax, [job_used]
    cmp dword [rax+r12*4], 0
    je .slot
    inc r12d
    jmp .fs
.slot:
    lea rbx, [dig_queue]
    xor r13d, r13d
.q: cmp r13d, DIG_QUEUE_MAX
    jae .none
    imul eax, r13d, DQ_SIZE
    lea rdx, [rbx+rax]
    cmp dword [rdx+8], 1
    jne .qn
    mov ecx, [rdx]
    lea rax, [under_tiles]
    cmp byte [rax+rcx-1], U_ROCK
    jne .take
    cmp byte [rax+rcx+1], U_ROCK
    jne .take
    cmp byte [rax+rcx-GRID_W], U_ROCK
    jne .take
    cmp byte [rax+rcx+GRID_W], U_ROCK
    je .qn
.take:
    mov dword [rdx+8], 2
    dec dword [dig_pending]
    inc dword [jobs_busy]
    lea rax, [job_used]
    mov dword [rax+r12*4], 1
    lea rax, [job_q]
    mov [rax+r12*4], r13d
    lea rdi, [flow_dig]
    mov eax, r12d
    imul eax, GRID_CELLS
    add rdi, rax
    mov eax, ecx
    xor edx, edx
    mov ecx, GRID_W
    div ecx
    mov esi, edx
    mov edx, eax
    mov dword [flow_layer], 1
    call flow_build
    mov eax, r12d
    jmp .out
.qn:
    inc r13d
    jmp .q
.none:
    mov eax, -1
.out:
    pop r13
    pop r12
    pop rbx
    ret

; dig_abort(edi = job slot): the worker died; the tile goes back to the queue
dig_abort:
    cmp edi, 0
    jl .r
    cmp edi, MAX_JOBS
    jae .r
    lea rax, [job_used]
    cmp dword [rax+rdi*4], 0
    je .r
    mov dword [rax+rdi*4], 0
    dec dword [jobs_busy]
    lea rax, [job_q]
    mov eax, [rax+rdi*4]
    imul eax, eax, DQ_SIZE
    lea rdx, [dig_queue]
    mov dword [rdx+rax+8], 1
    inc dword [dig_pending]
.r: ret

; dig_finish(edi = job slot): the tile is excavated
dig_finish:
    cmp edi, 0
    jl .r
    cmp edi, MAX_JOBS
    jae .r
    lea rax, [job_used]
    cmp dword [rax+rdi*4], 0
    je .r
    mov dword [rax+rdi*4], 0
    dec dword [jobs_busy]
    lea rax, [job_q]
    mov eax, [rax+rdi*4]
    imul eax, eax, DQ_SIZE
    lea rdx, [dig_queue]
    add rdx, rax
    mov ecx, [rdx]                  ; tile
    mov esi, [rdx+4]                ; type
    mov dword [rdx+8], 0
    lea rax, [under_tiles]
    mov [rax+rcx], sil
    lea rax, [terrain]
    cmp byte [rax+rcx], T_STONE
    jne .nostone
    mov byte [rax+rcx], T_GRASS     ; the rock above the gallery is cleared
.nostone:
    inc dword [dug_total]
    push rsi
    call chambers_recount
    pop rsi
    push rsi
    call build_flows                ; new tiles must become reachable in every flow field
    pop rsi
    mov dword [ui_world_dirty], 1
    cmp esi, U_TUNNEL
    je .r                           ; no news for every tunnel tile
    mov edi, EVT_DUG
    call evt_push
.r: ret

; corpse_push(rbx = ant that has just died): remember where it fell
corpse_push:
    mov eax, [corpse_head]
    shl eax, 4
    lea rdx, [corpse]
    mov ecx, [rbx+ANT.x8]
    mov [rdx+rax], ecx
    mov ecx, [rbx+ANT.y8]
    mov [rdx+rax+4], ecx
    mov ecx, [rbx+ANT.caste]
    shl ecx, 8
    or ecx, [rbx+ANT.dir]
    mov [rdx+rax+8], ecx
    mov ecx, [sim_ticks]
    inc ecx
    mov [rdx+rax+12], ecx
    mov eax, [corpse_head]
    inc eax
    and eax, CORPSE_MAX-1
    mov [corpse_head], eax
    ret

; occ_update(): count the ants on every tile (crowding) and size the
; wander radius of idle ants to the population so a big colony spreads out
occ_update:
    lea rdi, [occ]
    xor eax, eax
    mov ecx, GRID_CELLS/4
    rep stosd
    lea r8, [occ]
    lea rsi, [ants]
    xor ecx, ecx
.l: cmp ecx, [ant_count]
    jae .d
    cmp dword [rsi+ANT.alive], 0
    je .n
    cmp dword [rsi+ANT.caste], CASTE_QUEEN
    je .n
    mov eax, [rsi+ANT.x8]
    sar eax, 3
    mov edx, [rsi+ANT.y8]
    sar edx, 3
    imul edx, GRID_W
    add edx, eax
    cmp byte [r8+rdx], 255
    jae .n
    inc byte [r8+rdx]
.n: add rsi, ANT_size
    inc ecx
    jmp .l
.d: mov eax, [ant_alive]
    shr eax, 7
    cmp eax, 9
    jle .p
    mov eax, 9
.p: add eax, PATROL_R
    mov [patrol_r], eax
    ret

; ---------------------------------------------------------------
; Calendar helpers (single source of truth for day/season math).
; calendar_day() -> eax = 0-based day index (sim_ticks / DAY_TICKS)
; season_of_day(edi = day) -> eax = 0..3 (spring, summer, autumn, winter)
; season_index() -> eax = current season
; day_in_season() -> eax = 1..SEASON_DAYS (day within the current season)
; ---------------------------------------------------------------
calendar_day:
    mov eax, [sim_ticks]
    shr eax, 10
    ret

season_of_day:
    mov eax, edi
    xor edx, edx
    mov ecx, SEASON_DAYS
    div ecx
    and eax, 3
    ret

season_index:
    sub rsp, 8
    call calendar_day
    mov edi, eax
    call season_of_day
    add rsp, 8
    ret

day_in_season:
    mov eax, [sim_ticks]
    shr eax, 10
    xor edx, edx
    mov ecx, SEASON_DAYS
    div ecx
    mov eax, edx
    inc eax
    ret

; climate_update(): air temperature from season + time of day (every 64
; ticks), metabolic rate, and whether foraging is possible right now.
; Rain cools the air and stops surface foraging.
climate_update:
    mov eax, [sim_ticks]
    test eax, 63
    jnz .flags
    mov ecx, eax
    shr ecx, 10                      ; day
    mov eax, ecx
    xor edx, edx
    mov r8d, SEASON_DAYS
    div r8d
    and eax, 3                       ; season
    lea rdx, [season_base]
    movsx r9d, byte [rdx+rax]
    mov eax, [sim_ticks]
    shr eax, 6
    and eax, 15
    lea rdx, [diurnal]
    movsx eax, byte [rdx+rax]
    add eax, r9d
    cmp dword [rain_level], 0        ; rain cools the air
    jle .no_rain_cool
    sub eax, 4
.no_rain_cool:
    mov [air_temp], eax
    mov dword [metab_mask], 63       ; cold: slow metabolism
    cmp eax, 10
    jl .flags
    mov dword [metab_mask], 31
    cmp eax, 18
    jl .flags
    mov dword [metab_mask], 15       ; warm: fast metabolism
.flags:
    xor ecx, ecx
    cmp dword [rain_level], 0        ; nobody forages on the surface while it rains
    jg .set
    cmp dword [air_temp], FORAGE_MIN_T
    jl .set
    mov eax, [store_cap]
    cmp [food_stored], eax
    jb .go
    cmp dword [recruit_level], 0     ; full store: only an alert (rich find) keeps them out
    jle .set
.go:
    mov ecx, 1
.set:
    mov [forage_ok], ecx
    ret

; try_eat(rbx = ant) -> eax = 1 if it was fed. One stored unit = MEALS_PER_UNIT meals.
try_eat:
    cmp dword [meal_credit], 0
    jg .have
    cmp dword [food_stored], 0
    je .fail
    dec dword [food_stored]
    inc dword [food_eaten]
    mov dword [meal_credit], MEALS_PER_UNIT
.have:
    dec dword [meal_credit]
    mov dword [rbx+ANT.hunger], 0
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

; brood_add(edi = initial fed) -> eax = 1 if an egg was laid
brood_add:
    lea rax, [brood]
    xor ecx, ecx
.f: cmp dword [rax+BR.stage], 0
    je .got
    add rax, BR_size
    inc ecx
    cmp ecx, BROOD_MAX
    jb .f
    xor eax, eax
    ret
.got:
    mov dword [rax+BR.stage], 1
    mov dword [rax+BR.timer], EGG_TICKS
    mov [rax+BR.fed], edi
    mov dword [rax+BR.starve], 0
    inc dword [brood_total]
    mov eax, 1
    ret

; feed_larva() -> eax = 1 if a hungry larva received one unit
feed_larva:
    lea rax, [brood]
    xor ecx, ecx
.f: cmp dword [rax+BR.stage], 2
    jne .n
    cmp dword [rax+BR.fed], LARVA_NEED
    jae .n
    inc dword [rax+BR.fed]
    mov dword [rax+BR.starve], 0
    mov eax, 1
    ret
.n: add rax, BR_size
    inc ecx
    cmp ecx, BROOD_MAX
    jb .f
    xor eax, eax
    ret

; brood_tick(): ages the brood, counts larvae and the food they still need
brood_tick:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    xor r12d, r12d                   ; larvae
    xor r13d, r13d                   ; units still needed
    xor r14d, r14d
    lea rbx, [brood]
.loop:
    mov eax, [rbx+BR.stage]
    test eax, eax
    jz .next
    cmp eax, 1
    je .egg
    cmp eax, 2
    je .larva
    dec dword [rbx+BR.timer]         ; pupa
    jg .next
    mov eax, [ants_born]
    xor edx, edx
    mov ecx, SOLDIER_EVERY
    div ecx
    mov r15d, CASTE_WORKER
    cmp edx, SOLDIER_EVERY-1
    jne .go
    mov r15d, CASTE_SOLDIER
.go:
    mov edi, r15d
    call spawn_ant
    cmp eax, -1
    je .next                         ; no room: stays a pupa for now
    mov dword [rbx+BR.stage], 0
    dec dword [brood_total]
    inc dword [ants_born]
    mov edi, EVT_BORN_W
    cmp r15d, CASTE_SOLDIER
    jne .ev
    mov edi, EVT_BORN_S
.ev:
    mov esi, [ant_alive]
    call evt_push
    jmp .next
.egg:
    dec dword [rbx+BR.timer]
    jg .next
    mov dword [rbx+BR.stage], 2
    mov dword [rbx+BR.starve], 0
    jmp .next
.larva:
    mov eax, [rbx+BR.fed]
    cmp eax, LARVA_NEED
    jb .hungry
    mov dword [rbx+BR.stage], 3
    mov dword [rbx+BR.timer], PUPA_TICKS
    jmp .next
.hungry:
    inc dword [rbx+BR.starve]
    cmp dword [rbx+BR.starve], LARVA_STARVE
    jb .alive
    mov dword [rbx+BR.stage], 0      ; starved
    dec dword [brood_total]
    mov edi, EVT_LARVA_DIED
    xor esi, esi
    call evt_push
    jmp .next
.alive:
    inc r12d
    mov edx, LARVA_NEED
    sub edx, eax
    add r13d, edx
.next:
    add rbx, BR_size
    inc r14d
    cmp r14d, BROOD_MAX
    jb .loop
    mov [larvae], r12d
    mov [need_units], r13d
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; queen_tick(): lays an egg every EGG_INTERVAL ticks when it is warm enough and
; the store can feed her; a nearly extinct colony gets one claustral egg a day.
queen_tick:
    inc dword [egg_timer]
    cmp dword [egg_timer], EGG_INTERVAL
    jb .rescue
    mov dword [egg_timer], 0
    cmp dword [air_temp], EGG_MIN_T
    jl .rescue
    cmp dword [brood_cells], 0
    je .rescue
    cmp dword [food_stored], EGG_RESERVE
    jb .rescue
    mov eax, [brood_cap]
    cmp [brood_total], eax
    jae .rescue
    mov eax, [ant_alive]
    add eax, [brood_total]
    cmp eax, MAX_ANTS
    jae .rescue
    cmp eax, [housing_cap]          ; no room in the nest: no new eggs
    jae .rescue
    dec dword [food_stored]          ; the queen's own meal
    inc dword [food_eaten]
    xor edi, edi
    call brood_add
.rescue:
    mov eax, [sim_ticks]
    test eax, DAY_TICKS-1
    jnz .ret
    cmp dword [ant_alive], RESCUE_POP
    jae .ret
    cmp dword [brood_total], 0
    jne .ret
    mov edi, LARVA_NEED              ; raised from her own reserves
    call brood_add
    inc dword [free_larvae]
.ret:
    ret

; flow_build(rdi = field, esi = target tx, edx = target ty): BFS distance
; from the target over dug tiles (underground layer, 4-neighbourhood),
; 255 = unreachable. All flow fields navigate inside the nest.
flow_build:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13d, esi
    mov r14d, edx
    mov al, 255
    mov ecx, GRID_CELLS
    rep stosb
    lea rbx, [flow_queue]
    imul eax, r14d, GRID_W
    add eax, r13d
    mov byte [r12+rax], 0
    mov [rbx], ax
    xor r8d, r8d                     ; head
    mov r9d, 1                       ; tail
.loop:
    cmp r8d, r9d
    jae .done
    movzx r11d, word [rbx+r8*2]      ; idx
    inc r8d
    mov eax, r11d
    xor edx, edx
    mov ecx, GRID_W
    div ecx                          ; eax = ty, edx = tx
    mov esi, edx                     ; tx
    mov edi, eax                     ; ty
    movzx r10d, byte [r12+r11]       ; current distance
    xor ecx, ecx
.nb:
    lea rax, [fl_dx]
    movsx edx, byte [rax+rcx]
    add edx, esi                     ; nx
    lea rax, [fl_dy]
    movsx eax, byte [rax+rcx]
    add eax, edi                     ; ny
    cmp edx, 0
    jl .skip
    cmp edx, GRID_W-1
    jg .skip
    cmp eax, 0
    jl .skip
    cmp eax, GRID_H-1
    jg .skip
    imul eax, GRID_W
    add eax, edx                     ; nidx
    cmp dword [flow_layer], 1
    je .nb_under
    lea rdx, [terrain]
    cmp byte [rdx+rax], T_STONE
    je .skip
    jmp .nb_ok
.nb_under:
    lea rdx, [under_tiles]
    cmp byte [rdx+rax], U_ROCK
    je .skip
.nb_ok:
    cmp byte [r12+rax], 255
    jne .skip
    lea edx, [r10+1]
    mov [r12+rax], dl
    mov [rbx+r9*2], ax
    inc r9d
.skip:
    inc ecx
    cmp ecx, 4
    jb .nb
    jmp .loop
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; flow_dir(edi = tx, esi = ty, rdx = field) -> eax = best direction, -1 if none
; Steepest legal descent among the 8 headings (corner rule via dir_open).
flow_dir:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    mov r12d, edi
    mov r13d, esi
    mov r14, rdx
    imul eax, esi, GRID_W
    add eax, edi
    movzx r15d, byte [r14+rax]       ; threshold = current value
    mov ebx, -1
    xor ebp, ebp
.d: cmp ebp, 8
    jae .done
    mov edi, r12d
    mov esi, r13d
    mov edx, ebp
    call dir_open
    test eax, eax
    jz .skip
    lea rcx, [dir_dx8]
    movsx edx, byte [rcx+rbp]
    add edx, r12d
    lea rcx, [dir_dy8]
    movsx eax, byte [rcx+rbp]
    add eax, r13d
    imul eax, GRID_W
    add eax, edx
    movzx eax, byte [r14+rax]
    cmp eax, r15d
    jae .skip
    mov r15d, eax
    mov ebx, ebp
.skip:
    inc ebp
    jmp .d
.done:
    mov eax, ebx
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
