; FORMIC / Vitsika — main.asm
; Owns the shared engine state (.bss) and the program entry point:
;   - headless runner:  ./vitsika --headless [ticks]
;   - SDL2 window loop: ./vitsika
; Engine and rendering are implemented in their own modules.

default rel
%include "include/constants.inc"
%include "include/structures.inc"
%include "include/macros.inc"

; engine entry points
extern rng_seed
extern gen_world
extern init_colony
extern sim_tick_all
; camera entry points
extern cam_center_nest
extern pick_tile
extern food_drop
extern hud_blocks
extern minimap_focus
extern cam_pan
; renderer entry points
extern render_init
extern render_shutdown
extern render_frame

%ifndef HEADLESS_TEST
extern printf
extern SDL_GetTicks
extern SDL_PollEvent
extern SDL_Delay
%endif

; engine state shared with the modules (and the test harness)
global ants
global ant_count
global terrain
global food_qty
global food_kind
global food_decay
global under_tiles
global phero_food
global phero_nest
global rng_state
global nest_tx
global nest_ty
global food_stored
global deliveries
global ant_deaths
global food_spent
global ants_born
global sim_ticks
global ant_alive
global food_eaten
global free_larvae
global larvae
global brood_cells
global rate_deliv
global day_mark
global evt_log
global evt_head
global evt_total
global phero_tmp
global cam_x
global cam_y

; UI / main-loop state
global ui_paused
global ui_speed
global ui_show_phero
global ui_show_under
global ui_show_stats
global ui_feed_mode
global ui_show_panel
global ui_mouse_x
global ui_mouse_y
global ui_drag
global ui_drag_x
global ui_drag_y
global food_spoiled
global NUM_BUTTONS_V
global ui_fps
global ui_world_dirty
global tick_accum
global buttons

; out-of-bounds guard canaries around the core arrays
global guard_ants_lo
global guard_ants_hi
global guard_terrain_lo
global guard_terrain_hi
global guard_food_lo
global guard_food_hi
global guard_under_lo
global guard_under_hi
global guard_pf_lo
global guard_pf_hi
global guard_pn_lo
global guard_pn_hi

%ifndef HEADLESS_TEST
global main
%endif

section .bss
alignb 16
guard_ants_lo:    resd 8
ants:             resb ANT_size*MAX_ANTS
guard_ants_hi:    resd 8
ant_count:        resd 1
alignb 16
guard_terrain_lo: resd 8
terrain:          resb GRID_CELLS
guard_terrain_hi: resd 8
alignb 16
guard_food_lo:    resd 8
food_qty:         resb GRID_CELLS
guard_food_hi:    resd 8
alignb 16
guard_under_lo:   resd 8
under_tiles:      resb GRID_CELLS
guard_under_hi:   resd 8
alignb 2
guard_pf_lo:      resd 8
phero_food:       resw GRID_CELLS
guard_pf_hi:      resd 8
alignb 16
guard_pn_lo:      resd 8
phero_nest:       resw GRID_CELLS
guard_pn_hi:      resd 8
alignb 16
phero_tmp:        resw GRID_CELLS      ; diffusion back buffer
alignb 16
food_kind:        resb GRID_CELLS      ; FK_* per tile (0 = none)
food_decay:       resb GRID_CELLS      ; rot countdown (rot evaluations) per tile
alignb 4
rng_state:     resd 1
nest_tx:       resd 1
nest_ty:       resd 1
food_stored:   resd 1
deliveries:    resd 1
ant_deaths:    resd 1
food_spent:    resd 1
ants_born:     resd 1
sim_ticks:     resd 1
ant_alive:     resd 1      ; living ants (all castes)
free_larvae:   resd 1      ; larvae laid by the queen for free (colony rescue)
food_eaten:    resd 1      ; stored food eaten by the colony (daily upkeep)
food_spoiled:  resd 1      ; natural food units lost to rot
larvae:        resd 1      ; larvae waiting to mature in the brood chamber
brood_cells:   resd 1      ; U_BROOD tiles in the underground map
rate_deliv:    resd 1      ; deliveries during the last full in-game day
day_mark:      resd 1      ; deliveries counter at the last day boundary
evt_head:      resd 1      ; next slot of the HUD event ring
evt_total:     resd 1      ; events ever pushed
evt_log:       resd EVT_LOG_SIZE*2   ; (code, value) pairs
cam_x:         resd 1
cam_y:         resd 1
ui_paused:     resd 1
ui_speed:      resd 1
ui_show_phero: resd 1
ui_show_under: resd 1
ui_show_stats: resd 1
ui_feed_mode:  resd 1
ui_show_panel: resd 1
ui_mouse_x:    resd 1
ui_mouse_y:    resd 1
ui_drag:       resd 1      ; 1 while the left button drags the camera across the map
ui_drag_x:     resd 1      ; last mouse x during a camera drag
ui_drag_y:     resd 1      ; last mouse y during a camera drag
ui_fps:        resd 1
ui_world_dirty: resd 1
tick_accum:    resd 1

section .data
align 4
; Bottom action bar buttons: x, y, w, h, action (5 * BUTTON_size bytes)
; order matters: rendering/hud.asm draws icon/label per index
buttons:
    ; top-left toolbar (6)
    dd   6,   6, 40, 40, BTN_PAUSE
    dd  50,   6, 40, 40, BTN_SPEED
    dd  94,   6, 40, 40, BTN_RESET
    dd 138,   6, 40, 40, BTN_PHERO
    dd 182,   6, 40, 40, BTN_LAYER
    dd 226,   6, 40, 40, BTN_PANEL
    ; bottom bar (6): three management tools are not implemented yet
    dd 330, 646, 96, 70, BTN_FEED
    dd 430, 646, 96, 70, BTN_NONE
    dd 530, 646, 96, 70, BTN_NONE
    dd 630, 646, 96, 70, BTN_PHERO
    dd 730, 646, 96, 70, BTN_LAYER
    dd 830, 646, 96, 70, BTN_STATS
    ; Colonie panel close box
    dd 202,  57, 22, 22, BTN_PCLOSE
NUM_BUTTONS_V: dd NUM_BUTTONS

str_headless: db "--headless", 0
fmt_headless: db "headless: %d ticks, stored=%d, deliveries=%d, deaths=%d", 10, 0
fmt_sdl_fail: db "renderer initialisation failed", 10, 0

section .text

%ifndef HEADLESS_TEST
; ===============================================================
; main(edi = argc, rsi = argv) -> eax
; ===============================================================
main:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 80
    ; stack layout:
    ;   [rsp+0..55]   SDL_Event
    ;   [rsp+64]      last_time
    ;   [rsp+68]      fps window start
    ;   [rsp+72]      now

    mov r12d, edi
    mov r13, rsi

    ; initial state
    mov dword [ui_paused], 0
    mov dword [ui_speed], 1
    mov dword [ui_show_phero], 0
    mov dword [ui_show_under], 0
    mov dword [ui_fps], 0
    mov dword [ui_world_dirty], 1
    mov dword [tick_accum], 0
    mov dword [ui_show_stats], 0
    mov dword [ui_feed_mode], 0
    mov dword [ui_show_panel], 1
    mov dword [ui_mouse_x], -1
    mov dword [ui_mouse_y], -1
    mov dword [ui_drag], 0

    mov edi, 0x00C0FFEE
    call rng_seed
    call gen_world
    call init_colony
    call cam_center_nest

    ; ---- headless mode? argc >= 2 && argv[1] == "--headless"
    cmp r12d, 2
    jl .sdl_mode
    lea rdi, [str_headless]
    mov rsi, [r13+8]
    call str_eq
    test eax, eax
    jz .sdl_mode

    mov r14d, 100000
    cmp r12d, 3
    jl .hl_run
    mov rsi, [r13+16]
    xor r14d, r14d
.hl_parse:
    movzx ecx, byte [rsi]
    cmp cl, '0'
    jb .hl_parse_done
    cmp cl, '9'
    ja .hl_parse_done
    imul r14d, r14d, 10
    sub ecx, '0'
    add r14d, ecx
    inc rsi
    jmp .hl_parse
.hl_parse_done:
    test r14d, r14d
    jnz .hl_run
    mov r14d, 100000
.hl_run:
    xor ebx, ebx
.hl_loop:
    cmp ebx, r14d
    jae .hl_done
    call sim_tick_all
    inc ebx
    jmp .hl_loop
.hl_done:
    lea rdi, [fmt_headless]
    mov esi, [sim_ticks]
    mov edx, [food_stored]
    mov ecx, [deliveries]
    mov r8d, [ant_deaths]
    xor eax, eax
    call printf wrt ..plt
    xor eax, eax
    jmp .epilogue

    ; ---- SDL2 windowed mode
.sdl_mode:
    call render_init
    test eax, eax
    jnz .sdl_fail

    call SDL_GetTicks wrt ..plt
    mov [rsp+64], eax
    mov [rsp+68], eax
    mov dword [tick_accum], 0

.loop:
    call SDL_GetTicks wrt ..plt
    mov [rsp+72], eax

    ; ---- events
.poll:
    lea rdi, [rsp]
    call SDL_PollEvent wrt ..plt
    test eax, eax
    jz .events_done
    mov eax, [rsp]
    cmp eax, EV_QUIT
    je .quit
    cmp eax, EV_KEYDOWN
    je .keydown
    cmp eax, EV_MOUSEBUTTONDOWN
    je .mousedown
    cmp eax, EV_MOUSEBUTTONUP
    je .mouseup
    cmp eax, EV_MOUSEMOTION
    je .mousemove
    jmp .poll

.keydown:
    mov eax, [rsp+20]           ; keysym.sym
    cmp eax, SDLK_ESCAPE
    je .quit
    cmp eax, SDLK_TAB
    je .key_layer
    cmp eax, SDLK_SPACE
    je .key_pause
    cmp eax, SDLK_LEFT
    je .pan_left
    cmp eax, SDLK_RIGHT
    je .pan_right
    cmp eax, SDLK_UP
    je .pan_up
    cmp eax, SDLK_DOWN
    je .pan_down
    jmp .poll
.key_pause:
    xor dword [ui_paused], 1
    jmp .poll
.key_layer:
    xor dword [ui_show_under], 1
    mov dword [ui_world_dirty], 1
    jmp .poll
.pan_left:
    mov edi, -24
    xor esi, esi
    call cam_pan
    jmp .poll
.pan_right:
    mov edi, 24
    xor esi, esi
    call cam_pan
    jmp .poll
.pan_up:
    xor edi, edi
    mov esi, -24
    call cam_pan
    jmp .poll
.pan_down:
    xor edi, edi
    mov esi, 24
    call cam_pan
    jmp .poll

.mouseup:
    mov dword [ui_drag], 0
    jmp .poll

.mousemove:
    mov eax, [rsp+20]
    mov [ui_mouse_x], eax
    mov eax, [rsp+24]
    mov [ui_mouse_y], eax
    cmp dword [ui_drag], 0
    je .poll
    mov edi, [rsp+20]
    sub edi, [ui_drag_x]
    mov esi, [rsp+24]
    sub esi, [ui_drag_y]
    test edi, edi
    jnz .drag_pan
    test esi, esi
    jz .poll
.drag_pan:
    neg edi                                ; grab the world: it follows the mouse
    neg esi
    call cam_pan
    mov eax, [rsp+20]
    mov [ui_drag_x], eax
    mov eax, [rsp+24]
    mov [ui_drag_y], eax
    jmp .poll

.mousedown:
    cmp byte [rsp+16], 3        ; right button: leave the feeding tool
    jne .not_right
    mov dword [ui_feed_mode], 0
    jmp .poll
.not_right:
    cmp byte [rsp+16], 1        ; left button? (button byte at +16)
    jne .poll
    xor ecx, ecx
.btn_loop:
    cmp ecx, NUM_BUTTONS
    jae .map_click
    mov eax, ecx
    imul eax, BUTTON_size
    lea rbx, [buttons]
    add rbx, rax
    mov eax, [rsp+20]           ; mouse x
    cmp eax, [rbx+BUTTON.x]
    jl .btn_next
    mov edx, [rbx+BUTTON.x]
    add edx, [rbx+BUTTON.w]
    cmp eax, edx
    jge .btn_next
    mov eax, [rsp+24]           ; mouse y
    cmp eax, [rbx+BUTTON.y]
    jl .btn_next
    mov edx, [rbx+BUTTON.y]
    add edx, [rbx+BUTTON.h]
    cmp eax, edx
    jge .btn_next
    jmp .btn_hit
.btn_next:
    inc ecx
    jmp .btn_loop
.btn_hit:
    mov eax, [rbx+BUTTON.action]
    cmp eax, BTN_PCLOSE
    jne .not_close
    cmp dword [ui_show_panel], 0
    je .poll                    ; panel hidden: the X is not there
.not_close:
    cmp eax, BTN_PAUSE
    je .act_pause
    cmp eax, BTN_SPEED
    je .act_speed
    cmp eax, BTN_PHERO
    je .act_phero
    cmp eax, BTN_LAYER
    je .act_layer
    cmp eax, BTN_RESET
    je .act_reset
    cmp eax, BTN_STATS
    je .act_stats
    cmp eax, BTN_PANEL
    je .act_panel
    cmp eax, BTN_PCLOSE
    je .act_pclose
    cmp eax, BTN_FEED
    je .act_feed
    jmp .poll
.act_feed:
    xor dword [ui_feed_mode], 1
    jmp .poll
.map_click:
    ; a click on the minimap recentres the camera there (never drops food)
    mov edi, [rsp+20]
    mov esi, [rsp+24]
    call minimap_focus
    test eax, eax
    jnz .poll
    ; a left-drag on the world (tool off) moves the camera
    cmp dword [ui_feed_mode], 0
    jne .feed_click
    mov edi, [rsp+20]
    mov esi, [rsp+24]
    call hud_blocks
    test eax, eax
    jnz .poll
    mov dword [ui_drag], 1
    mov eax, [rsp+20]
    mov [ui_drag_x], eax
    mov eax, [rsp+24]
    mov [ui_drag_y], eax
    jmp .poll
.feed_click:
    ; a click on the world with the feeding tool: drop a pile of food there
    ; (fallthrough)
    mov edi, [rsp+20]
    mov esi, [rsp+24]
    call hud_blocks
    test eax, eax
    jnz .poll                   ; the click was on a panel, not on the map
    mov edi, [rsp+20]
    mov esi, [rsp+24]
    call pick_tile
    test eax, eax
    js .poll
    mov edi, eax
    call food_drop
    jmp .poll
.act_stats:
    xor dword [ui_show_stats], 1
    jmp .poll
.act_panel:
    xor dword [ui_show_panel], 1
    jmp .poll
.act_pclose:
    mov dword [ui_show_panel], 0
    jmp .poll
.act_pause:
    xor dword [ui_paused], 1
    jmp .poll
.act_speed:
    mov eax, [ui_speed]
    shl eax, 1
    cmp eax, 4
    jbe .speed_store
    mov eax, 1
.speed_store:
    mov [ui_speed], eax
    jmp .poll
.act_phero:
    xor dword [ui_show_phero], 1
    jmp .poll
.act_layer:
    xor dword [ui_show_under], 1
    mov dword [ui_world_dirty], 1
    jmp .poll
.act_reset:
    call do_reset
    jmp .poll

.events_done:
    ; ---- simulation stepping
    mov eax, [rsp+72]
    mov edx, [rsp+64]
    mov ecx, eax
    sub ecx, edx
    mov [rsp+64], eax
    test ecx, ecx
    jg .elapsed_ok
    xor ecx, ecx
.elapsed_ok:
    cmp ecx, 100
    jbe .elapsed_clamped
    mov ecx, 100
.elapsed_clamped:
    cmp dword [ui_paused], 0
    jne .no_sim
    mov eax, ecx
    imul eax, 60
    imul eax, [ui_speed]
    add [tick_accum], eax
    xor r14d, r14d
.sim_loop:
    cmp dword [tick_accum], 1000
    jb .no_sim
    sub dword [tick_accum], 1000
    call sim_tick_all
    inc r14d
    cmp r14d, 32
    jb .sim_loop
    mov dword [tick_accum], 0
.no_sim:
    call render_frame

    ; ---- FPS counter (once per second)
    inc dword [frame_count]
    call SDL_GetTicks wrt ..plt
    mov edx, eax
    sub edx, [rsp+68]
    cmp edx, 1000
    jb .fps_done
    mov [rsp+68], eax
    mov eax, [frame_count]
    mov [ui_fps], eax
    mov dword [frame_count], 0
.fps_done:

    ; ---- frame limiter ~60 Hz
    call SDL_GetTicks wrt ..plt
    sub eax, [rsp+72]
    cmp eax, 16
    jae .loop
    mov edi, 16
    sub edi, eax
    call SDL_Delay wrt ..plt
    jmp .loop

.quit:
    call render_shutdown
    xor eax, eax
    jmp .epilogue

.sdl_fail:
    lea rdi, [fmt_sdl_fail]
    xor eax, eax
    call printf wrt ..plt
    mov eax, 1
.epilogue:
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
%endif

; ---------------------------------------------------------------
; do_reset() : clean new game (same deterministic seed)
; ---------------------------------------------------------------
do_reset:
    push rbx
    mov edi, 0x00C0FFEE
    call rng_seed
    call gen_world
    call init_colony
    call cam_center_nest
    mov dword [ui_paused], 0
    mov dword [ui_speed], 1
    mov dword [ui_show_phero], 0
    mov dword [ui_show_under], 0
    mov dword [ui_world_dirty], 1
    mov dword [ui_drag], 0
    mov dword [tick_accum], 0
    pop rbx
    ret

; ---------------------------------------------------------------
; str_eq(rdi, rsi) -> eax = 1 if equal, 0 otherwise
; ---------------------------------------------------------------
str_eq:
.loop:
    mov al, [rdi]
    mov cl, [rsi]
    cmp al, cl
    jne .no
    test al, al
    jz .yes
    inc rdi
    inc rsi
    jmp .loop
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

section .bss
frame_count: resd 1

section .note.GNU-stack noalloc noexec nowrite progbits
