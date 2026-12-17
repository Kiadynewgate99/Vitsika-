; FORMIC — data structures
%ifndef STRUCTURES_INC
%define STRUCTURES_INC

struc ANT
    .id       resd 1     ; unique id
    .x8       resd 1     ; fixed point position, tile*8 (1/8 tile steps)
    .y8       resd 1
    .dir      resd 1     ; 0..7  E SE S SW W NW N NE
    .state    resd 1     ; ST_*
    .energy   resd 1
    .carrying resd 1     ; 0/1
    .age      resd 1     ; steps lived
    .alive    resd 1
    .dist     resd 1     ; tiles traversed (statistic)
    .timer    resd 1     ; COLLECT / UNLOAD countdown
    .pad      resd 1
endstruc
; ANT_size = 48

struc BUTTON
    .x      resd 1
    .y      resd 1
    .w      resd 1
    .h      resd 1
    .action resd 1
endstruc
; BUTTON_size = 20

%endif
