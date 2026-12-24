; FORMIC / Vitsika — engine/weather.asm
; Daily weather: clear or rain windows, by season. Uses its own RNG stream
; so the ants' random sequence is not perturbed by weather rolls.
; rain_level is 0 when dry, 1..3 while a rain window is active.

default rel
%include "include/constants.inc"

extern sim_ticks
extern rng_state

global weather_reset
global weather_tick
global weather_kind
global rain_level
global humidity
global rain_start
global rain_end
global rain_intensity
global weather_day

section .bss
weather_kind:    resd 1      ; WEATHER_CLEAR / WEATHER_RAIN (today's kind)
rain_level:      resd 1      ; 0 dry, 1..3 raining right now
humidity:        resd 1      ; 0..100, flavour for HUD/effects
weather_day:     resd 1      ; day the current forecast was rolled for
rain_start:      resd 1      ; tick within the day the rain starts
rain_end:        resd 1      ; tick within the day the rain stops
rain_intensity:  resd 1      ; 1..3 while raining
weather_rng:     resd 1

section .rodata
rain_pct: dd 35, 15, 35, 10          ; spring, summer, autumn, winter

section .text

; weather_reset(): re-seed the weather RNG from the world RNG state.
; Day 0 always starts clear so the first morning is playable.
weather_reset:
    mov eax, [rng_state]
    xor eax, 0x9E3779B9
    test eax, eax
    jnz .ok
    mov eax, 0x2545F491
.ok:
    mov [weather_rng], eax
    mov dword [weather_kind], WEATHER_CLEAR
    mov dword [rain_level], 0
    mov dword [humidity], 40
    mov dword [weather_day], 0
    mov dword [rain_start], 0
    mov dword [rain_end], 0
    mov dword [rain_intensity], 0
    ret

; weather_rng_below(edi = bound > 0) -> eax in [0,bound). Leaf routine.
weather_rng_below:
    mov ecx, edi
    mov eax, [weather_rng]
    mov edx, eax
    shl eax, 13
    xor eax, edx
    mov edx, eax
    shr eax, 17
    xor eax, edx
    mov edx, eax
    shl eax, 5
    xor eax, edx
    mov [weather_rng], eax
    xor edx, edx
    div ecx
    mov eax, edx
    ret

; weather_tick(): roll a new forecast on each day boundary, then expose the
; current rain_level/humidity from today's window.
weather_tick:
    push rbx
    mov eax, [sim_ticks]
    shr eax, 10                      ; 0-based day
    cmp eax, [weather_day]
    je .window
    mov [weather_day], eax
    xor edx, edx
    mov ecx, SEASON_DAYS
    div ecx
    and eax, 3                       ; season
    lea rdx, [rain_pct]
    mov ebx, [rdx+rax*4]             ; rain probability for the season
    mov edi, 100
    call weather_rng_below
    cmp eax, ebx
    jae .clear
    mov dword [weather_kind], WEATHER_RAIN
    mov edi, 16
    call weather_rng_below
    shl eax, 6                       ; start slot (90-min steps) -> ticks
    mov [rain_start], eax
    mov edi, 6
    call weather_rng_below
    add eax, 4
    shl eax, 6                       ; duration 256..576 ticks
    add eax, [rain_start]
    cmp eax, DAY_TICKS
    jle .end_ok
    mov eax, DAY_TICKS
.end_ok:
    mov [rain_end], eax
    mov edi, 3
    call weather_rng_below
    inc eax
    mov [rain_intensity], eax
    jmp .window
.clear:
    mov dword [weather_kind], WEATHER_CLEAR
    mov dword [rain_start], 0
    mov dword [rain_end], 0
    mov dword [rain_intensity], 0
.window:
    mov dword [rain_level], 0
    mov dword [humidity], 40
    cmp dword [weather_kind], WEATHER_RAIN
    jne .done
    mov eax, [sim_ticks]
    and eax, DAY_TICKS-1
    cmp eax, [rain_start]
    jb .done
    cmp eax, [rain_end]
    jae .done
    mov eax, [rain_intensity]
    mov [rain_level], eax
    shl eax, 4
    add eax, 45
    mov [humidity], eax
.done:
    pop rbx
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
