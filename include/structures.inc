; FORMIC — data structures
%ifndef STRUCTURES_INC
%define STRUCTURES_INC

struc ANT
    .lifespan resd 1     ; death age (randomised per ant: no synchronised die-offs)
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
    .caste    resd 1     ; CASTE_*
    .hunger   resd 1     ; rises with time (faster when warm), reset by a meal
    .hvx      resd 1     ; path-integration home vector (1/8 tile), with odometer error
    .hvy      resd 1
    .role     resd 1     ; ROLE_*
    .job      resd 1     ; dig job slot while excavating
    .quality  resd 1     ; richness (1..8) of the food source this ant is carrying from
    .layer    resd 1     ; 0 = surface, 1 = underground (nest); movement legality follows the layer
endstruc
; ANT_size = (computed)

struc BUTTON
    .x      resd 1
    .y      resd 1
    .w      resd 1
    .h      resd 1
    .action resd 1
endstruc
; BUTTON_size = 20

%endif
