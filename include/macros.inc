; FORMIC — small helper macros
%ifndef MACROS_INC
%define MACROS_INC

; idx = ty*GRID_W + tx   (registers must be distinct from result usage)
%macro TILE_IDX 3      ; %1=result reg, %2=tx reg, %3=ty reg
    mov %1, %3
    imul %1, GRID_W
    add %1, %2
%endmacro

%macro CLAMP_RD 3      ; %1=reg, %2=min imm, %3=max imm
    cmp %1, %2
    jge %%ok1
    mov %1, %2
%%ok1:
    cmp %1, %3
    jle %%ok2
    mov %1, %3
%%ok2:
%endmacro

%endif
