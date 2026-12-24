; FORMIC — engine/random.asm
; xorshift32 PRNG. State lives in main.asm (.data).

default rel
%include "include/constants.inc"

extern rng_state

global rng_next
global rng_below
global rng_seed

section .text

; rng_seed(edi = seed) : void
rng_seed:
    mov eax, edi
    or eax, eax
    jnz .ok
    mov eax, 0x2545F491
.ok:
    mov [rng_state], eax
    ret

; rng_next() -> eax : uint32
rng_next:
    mov eax, [rng_state]
    mov edx, eax
    shl eax, 13
    xor eax, edx
    mov edx, eax
    shr eax, 17
    xor eax, edx
    mov edx, eax
    shl eax, 5
    xor eax, edx
    mov [rng_state], eax
    ret

; rng_below(edi = bound > 0) -> eax in [0,bound)
; Clobbers edx.
rng_below:
    push rbx
    mov ebx, edi
    call rng_next
    xor edx, edx
    div ebx
    mov eax, edx
    pop rbx
    ret

section .note.GNU-stack noalloc noexec nowrite progbits
