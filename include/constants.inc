; FORMIC — shared constants
%ifndef CONSTANTS_INC
%define CONSTANTS_INC

%define GRID_W        40
%define GRID_H        40
%define GRID_CELLS    (GRID_W*GRID_H)

%define MAX_ANTS      250
%define INIT_ANTS     120

%define TILE_W        64
%define TILE_H        32

; Isometric layout of the pre-rendered world texture
%define ISO_OX        (GRID_H*32)              ; 1280
%define ISO_OY        16
%define ISO_TEX_W     ((GRID_W+GRID_H)*32)     ; 2560
%define ISO_TEX_H     ((GRID_W+GRID_H)*16 + 32); 1312

; Window / layout
%define WIN_W         1280
%define WIN_H         720
%define VIEW_W        960
%define VIEW_H        672
%define BAR_Y         672

; Terrain ids
%define T_GRASS       0
%define T_SOIL        1
%define T_STONE       2
%define T_LEAF        3
%define T_NEST        4

; Underground tile ids
%define U_ROCK        0
%define U_TUNNEL      1
%define U_QUEEN       2
%define U_BROOD       3
%define U_STORAGE     4

; Ant behaviour states
%define ST_SEARCH     0
%define ST_COLLECT    1
%define ST_RETURN     2
%define ST_UNLOAD     3

%define ENERGY_MAX    900
%define MAX_AGE       30000        ; single-eighth steps
%define REPRO_COST    24           ; food units spent per new worker
; Pheromone field resolution: 16-bit fixed point (scale 64).
; A logical deposit of 10/26 becomes 640/1664, so the per-tick
; evaporation (127/128) stays meaningful for small trails.
%define PHERO_SCALE   64
%define PHERO_MAX     65535
%define PHERO_NEST_DEPOSIT (10*PHERO_SCALE)
%define PHERO_FOOD_DEPOSIT (26*PHERO_SCALE)
%define PHERO_WEIGHT_SHIFT 9

; UI actions (buttons)
%define BTN_NONE      0
%define BTN_PAUSE     1
%define BTN_SPEED     2
%define BTN_PHERO     3
%define BTN_LAYER     4
%define BTN_RESET     5

; SDL constants actually used
%define SDL_INIT_VIDEO    0x20
%define SDL_WINDOWPOS_UNDEFINED 0x1FFF0000
%define SDL_WINDOW_SHOWN   0x00000004
%define SDL_RENDERER_SOFTWARE   0x01
%define SDL_RENDERER_ACCELERATED 0x02
%define SDL_RENDERER_PRESENTVSYNC 0x04
%define SDL_TEXTUREACCESS_STATIC 1
%define SDL_TEXTUREACCESS_TARGET 2
%define SDL_TEXTUREACCESS_STREAMING 0
%define SDL_BLENDMODE_BLEND 1
%define SDL_PIXELFORMAT_ABGR8888 0x16762004
%define SDL_FLIP_NONE     0
%define SDL_BUTTON_LEFT   1

%define EV_QUIT           0x100
%define EV_KEYDOWN        0x300
%define EV_KEYUP          0x301
%define EV_MOUSEMOTION    0x400
%define EV_MOUSEBUTTONDOWN 0x401
%define EV_MOUSEBUTTONUP   0x402

%define SDLK_ESCAPE   27
%define SDLK_TAB      9
%define SDLK_SPACE    32
%define SDLK_LEFT     1073741904
%define SDLK_RIGHT    1073741903
%define SDLK_DOWN     1073741905
%define SDLK_UP       1073741906

%endif
