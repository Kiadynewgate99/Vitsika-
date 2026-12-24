; FORMIC — shared constants
%ifndef CONSTANTS_INC
%define CONSTANTS_INC

%define GRID_W        40
%define GRID_H        40
%define GRID_CELLS    (GRID_W*GRID_H)

%define MAX_ANTS      8192        ; technical bound only: food and the queen limit the colony
%define INIT_ANTS     120

%define TILE_W        64
%define TILE_H        32

; Isometric layout of the pre-rendered world texture
%define ISO_OX        (GRID_H*32)              ; 1280
%define ISO_OY        48         ; room above the tiles for raised columns
%define ISO_TEX_W     ((GRID_W+GRID_H)*32)     ; 2560
%define ISO_TEX_H     ((GRID_W+GRID_H)*16 + 88); 1368 (columns + earth slab)

; Map art: the surface is a block of earth drawn as a height field
%define MA_SURF       24         ; height of ordinary ground (px above the base plane)
%define MA_STONE      0          ; extra height of rocks
%define MA_BUSH       0          ; extra height of vegetation / nest mound
%define MA_TUNNEL     5          ; floor height of a dug tunnel
%define MA_CHAMBER    2          ; floor height of a chamber
%define MA_SLAB       24         ; thickness of the earth slab under the map edge

; Window / layout: full-screen isometric view with overlay HUD panels
%define WIN_W         1280
%define WIN_H         720
%define VIEW_W        1280
%define VIEW_H        720
%define BAR_Y         0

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
%define U_ROOM        5          ; living quarters dug when the colony outgrows its nest

; Ant behaviour states
%define ST_SEARCH     0
%define ST_COLLECT    1
%define ST_RETURN     2
%define ST_UNLOAD     3
%define ST_IDLE       4          ; at/near the nest, waiting (cold, no work)
%define ST_EAT        5          ; timed: eating at the nest
%define ST_GO_STORE   6          ; nurse: walking to the food store
%define ST_GO_BROOD   7          ; nurse: carrying food to the brood chamber
%define ST_WORK       8          ; timed: picking up / feeding
%define ST_GO_EAT     9          ; hungry: walking to the nest to eat
%define ST_DIG        10         ; timed: excavating a tile
%define ST_GO_DIG     11         ; walking to the dig site

; Roles (workers only)
%define ROLE_FORAGER  0
%define ROLE_NURSE    1
%define NURSE_AGE     20000      ; young workers nurse the brood, older ones forage

; Metabolism, climate, brood
%define HUNGER_EAT    400        ; hunger at which an ant goes to eat
%define HUNGER_MAX    2600       ; death by starvation
%define MEALS_PER_UNIT 20        ; one stored food unit feeds four ants
%define STORE_CAP     600        ; capacity of the food store
%define FORAGE_MIN_T  10         ; deg C: below it nobody leaves the nest
%define EGG_MIN_T     12         ; deg C: the queen stops laying below it
%define EGG_RESERVE   10         ; the queen only lays when the store holds this much
%define EGG_INTERVAL  50         ; ticks between two eggs
%define EGG_TICKS     500
%define LARVA_NEED    1          ; food units a larva needs before pupating
%define LARVA_STARVE  3000       ; ticks without a meal before a larva dies
%define PUPA_TICKS    700
%define BROOD_MAX     64
%define STORE_TX      20         ; food store (storage chamber centre)
%define STORE_TY      27
%define BROOD_TX      26         ; brood chamber centre
%define BROOD_TY      14
%define CONG_K        4          ; congestion: a tile holding CONG_K ants is half as attractive
%define BADGE_MIN     14         ; the HUD shows a count above tiles holding at least this many ants
%define CORPSE_MAX    128        ; ring of recent corpses (death animation)
%define CORPSE_TICKS  600        ; how long a corpse stays on the ground
%define STORE_PER_TILE 50        ; food units one storage tile holds
%define BROOD_PER_TILE 7         ; brood one brood-chamber tile can house
%define MAX_STORE_TILES 48
%define MAX_BROOD_TILES 28
%define MAX_JOBS      4          ; workers that can excavate at the same time
%define DIG_QUEUE_MAX 96
%define DQ_SIZE       12         ; queue entry: tile, type, state (0 free, 1 waiting, 2 being dug)
%define HOUSING_PER_TILE 10      ; ants a dug tile can lodge
%define GROW_MAX      30         ; a chamber bigger than this is not enlarged any more: a new one is dug
%define MAX_CARVED    520
%define DIG_TICKS     900        ; time one worker needs to excavate one tile
%define DIG_PLAN_TICKS 256       ; the colony reviews its space needs this often
%define DROP_CENTER   40         ; units dropped on the clicked tile ...
%define DROP_SIDE     20         ; ... and on each of its 8 neighbours (200 in all)
%define SCENT_W       40         ; pull of the food odour per level (3 on the pile, 1 two tiles away)
%define RECRUIT_RICH_Q 3         ; a delivery from a source at least this rich alerts the nest
%define RECRUIT_TICKS 4000       ; how long an alert keeps foragers working even if the store is full
%define FOOD_REGEN_LOW 200       ; the world grows a new source when it holds less than this
%define NEST_SIGHT    3          ; tiles at which a returning ant recognises its nest
%define HOME_BIAS_PI  7          ; pull of the (noisy) path-integration home vector
%define PI_NOISE      5          ; odometer error per step: rng(5)-2 in 1/8 tile

; Castes
%define CASTE_WORKER  0
%define CASTE_SOLDIER 1
%define CASTE_QUEEN   2

; Colony life cycle
%define SOLDIER_EVERY 6            ; every 6th adult born is a soldier
%define PATROL_R      5            ; soldiers stay within this Manhattan radius of the nest
%define QUEEN_TX      13           ; queen chamber centre (see gen_underground)
%define QUEEN_TY      13
%define DAY_TICKS     1024         ; one in-game day (power of 2)
%define SEASON_DAYS   30           ; days per season (4 seasons per 120-day year)
%define YEAR_DAYS     (SEASON_DAYS*4)
%define RESCUE_POP    30           ; below this the queen lays one free larva per day

; Food source kinds (food_kind[], parallel to food_qty[])
%define FK_NONE       0            ; no food on the tile
%define FK_SEEDS      1            ; grain/seed patch
%define FK_INSECT     2            ; dead insect / grub carcass
%define FK_CARCASS    3            ; small animal carcass
%define FK_FRUIT      4            ; fallen fruit / berries
%define FK_PILE       5            ; player-dropped pile (does not rot)

; Weather (engine/weather.asm)
%define WEATHER_CLEAR 0
%define WEATHER_RAIN  1

; Event log codes (engine -> HUD)
%define EVT_NONE      0
%define EVT_BORN_W    1
%define EVT_BORN_S    2
%define EVT_DEATH     3
%define EVT_FOOD_LOW  4
%define EVT_SOURCE    5
%define EVT_LARVA_DIED 6
%define EVT_DROP      8          ; the player dropped food (value = units)
%define EVT_DROP_FOUND 9         ; an ant noticed it (value = ticks after the drop)
%define EVT_DROP_DONE 10         ; all of it was carried home (value = ticks)
%define EVT_DUG       7          ; value = chamber type that grew
%define EVT_LOG_SIZE  3

%define ENERGY_MAX    900
%define MAX_AGE       90000        ; ticks lived
; Pheromone field resolution: 16-bit fixed point (scale 64).
; A logical deposit of 10/26 becomes 640/1664, so the per-tick
; evaporation (127/128) stays meaningful for small trails.
%define PHERO_SCALE   64
%define PHERO_MAX     65535
%define PHERO_NEST_DEPOSIT (10*PHERO_SCALE)
%define PHERO_FOOD_DEPOSIT (26*PHERO_SCALE*3)     ; a laden ant lays a strong, narrow trail
%define PHERO_WEIGHT_SHIFT 8
%define PHERO_QMAX    8          ; richness levels of a food source
%define PHERO_DECAY_STEPS 64     ; steps at which a returning ant lays half as much
%define EXPLORER_ODDS 16          ; 1 decision in 16 ignores the trail (scouting)

; UI actions (buttons)
%define BTN_NONE      0
%define BTN_PAUSE     1
%define BTN_SPEED     2
%define BTN_PHERO     3
%define BTN_LAYER     4
%define BTN_RESET     5
%define BTN_STATS     6
%define BTN_FEED      9          ; tool: drop food on the map
%define BTN_PANEL     7          ; toolbar: show/hide the Colonie panel
%define BTN_PCLOSE    8          ; the X of the Colonie panel
%define NUM_BUTTONS   13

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
