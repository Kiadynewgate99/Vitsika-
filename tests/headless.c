/* FORMIC / Vitsika — headless test harness
 * Links against the NASM engine objects (and a data-only build of main.asm).
 * Verifies the world generator, food spawning, environment tick, pheromone
 * fields, isometric conversions, the camera and 1,000,000 simulation ticks
 * with invariant + canary checks.
 */
#include <stdio.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

#define GRID_W 40
#define GRID_H 40
#define GRID_CELLS (GRID_W * GRID_H)
#define MAX_ANTS 8192
#define INIT_ANTS 120
#define MAX_AGE 90000
#define PHERO_MAX 65535
#define ISO_OX (GRID_H * 32)
#define ISO_OY 48
#define ISO_TEX_W ((GRID_W + GRID_H) * 32)
#define ISO_TEX_H ((GRID_W + GRID_H) * 16 + 88)
#define VIEW_W 1280
#define VIEW_H 720

#define T_GRASS 0
#define T_NEST 4
#define U_ROCK 0
#define U_TUNNEL 1
#define U_QUEEN 2
#define U_BROOD 3
#define U_STORAGE 4

#define ST_SEARCH 0
#define ST_IDLE 4
#define EVT_DEATH 3
#define EVT_FOOD_LOW 4
#define ST_GO_BROOD 7
#define ST_WORK 8
#define ST_GO_EAT 9
#define ST_DIG 10
#define ST_GO_DIG 11
#define STORE_PER_TILE 50
#define U_ROOM 5
#define MAX_JOBS 4
#define DIG_QUEUE_MAX 96
#define HOUSING_PER_TILE 10
#define DIG_TICKS 900
#define ROLE_FORAGER 0
#define ROLE_NURSE 1
#define NURSE_AGE 20000
#define HUNGER_EAT 400
#define HUNGER_MAX 2600
#define STORE_CAP 600
#define LARVA_NEED 1
#define LARVA_STARVE 3000
#define STORE_TX 20
#define STORE_TY 27
#define BROOD_TX 26
#define BROOD_TY 14
#define BROOD_MAX 64
#define ST_COLLECT 1
#define ST_RETURN 2
#define ST_UNLOAD 3
#define ENERGY_MAX 900
#define CASTE_WORKER 0
#define CASTE_SOLDIER 1
#define CASTE_QUEEN 2
#define SOLDIER_EVERY 6
#define PATROL_R 5
#define QUEEN_TX 13
#define QUEEN_TY 13
#define DAY_TICKS 1024
#define SEASON_DAYS 30
#define FK_NONE 0
#define FK_SEEDS 1
#define FK_INSECT 2
#define FK_CARCASS 3
#define FK_FRUIT 4
#define FK_PILE 5
#define WEATHER_CLEAR 0
#define WEATHER_RAIN 1

/* globals defined in main.asm */
extern unsigned char ants[];
extern int ant_count;
extern unsigned char terrain[GRID_CELLS];
extern unsigned char food_qty[GRID_CELLS];
extern unsigned char food_kind[GRID_CELLS];
extern unsigned char food_decay[GRID_CELLS];
extern int food_spoiled;
extern unsigned char under_tiles[GRID_CELLS];
extern unsigned short phero_food[GRID_CELLS];
extern unsigned short phero_nest[GRID_CELLS];
extern unsigned int rng_state;
extern int nest_tx, nest_ty;
extern int food_stored, deliveries, ant_deaths, food_spent, ants_born, sim_ticks;
extern int cam_x, cam_y;
extern int food_eaten, free_larvae;
extern int drop_active, drop_tick, drop_total, drop_delivered, drop_left, drop_noticed, recruit_level;
extern unsigned char food_mark[], scent[], scent_player[];
extern int food_drop(int idx);
extern void food_tick(void);
#define DROP_CENTER 40
#define DROP_SIDE 20
extern int patrol_r, corpse_head;
extern int store_cap, brood_cap, storage_tiles, dug_total, dig_pending, jobs_busy, housing_cap, carved_tiles, room_tiles, ui_world_dirty;
extern int dig_queue[], job_used[];
extern unsigned char flow_dig[], under_tiles[];
extern int corpse[];
extern int air_temp, forage_ok, brood_total, nurse_transit, need_units, ant_starved, metab_mask;
extern int brood[];
extern unsigned char flow_nest[], flow_store[], flow_brood[];
extern int ant_alive, larvae, brood_cells, rate_deliv, day_mark;
extern int evt_head, evt_total, evt_log[];
extern int census_w, census_s, census_q, census_health;
extern int ui_paused, ui_speed, ui_show_phero, ui_show_under;

extern uint32_t guard_ants_lo[8], guard_ants_hi[8];
extern uint32_t guard_terrain_lo[8], guard_terrain_hi[8];
extern uint32_t guard_food_lo[8], guard_food_hi[8];
extern uint32_t guard_under_lo[8], guard_under_hi[8];
extern uint32_t guard_pf_lo[8], guard_pf_hi[8];
extern uint32_t guard_pn_lo[8], guard_pn_hi[8];

/* engine functions */
extern void rng_seed(unsigned int seed);
extern unsigned int rng_next(void);
extern unsigned int rng_below(unsigned int bound);
extern void gen_world(void);
extern void init_colony(void);
extern void sim_tick_all(void);
extern void env_tick(void);
extern void spawn_food_cluster(void);
extern int spawn_food_source(int kind);
extern int spawn_food_pick(void);
extern void food_rot_tick(void);
extern void weather_reset(void);
extern void weather_tick(void);
extern int weather_kind, rain_level, humidity, weather_day, rain_start, rain_end, rain_intensity;
extern int calendar_day(void);
extern int season_of_day(int day);
extern int season_index(void);
extern int day_in_season(void);
extern void cam_focus(int tex_x, int tex_y);
extern int count_food_total(void);
extern void phero_clear(void);
extern void phero_tick(void);
extern void phero_deposit_food(int idx, int amount);
extern void phero_deposit_nest(int idx, int amount);
extern int phero_food_at(int tx, int ty);
extern int phero_nest_at(int tx, int ty);
extern void cam_center_nest(void);
extern void cam_pan(int dx, int dy);
extern void cam_clamp(void);
extern void climate_update(void);
extern int food_deposit_amount(int quality, int steps);
extern int spawn_ant(int caste);
extern void colony_census(void);

/* test wrappers (tests/wrappers.asm) */
extern void wrap_iso_tile_center(int tx, int ty, int *sx, int *sy);
extern void wrap_iso_fixed_to_screen(int x8, int y8, int *sx, int *sy);
extern void wrap_screen_to_tile(int px, int py, int *tx, int *ty);

struct ant {
    int lifespan, x8, y8, dir, state, energy, carrying;
    int age, alive, dist, timer, caste;
    int hunger, hvx, hvy, role, job, quality;
    int layer;            /* 0 surface, 1 underground */
};

static int failures = 0;
#define CHECK(cond, ...) do { \
    if (!(cond)) { \
        printf("FAIL %s:%d: ", __FILE__, __LINE__); \
        printf(__VA_ARGS__); \
        printf("\n"); \
        failures++; \
        if (failures > 20) exit(1); \
    } \
} while (0)

static void fill_guards(void)
{
    uint32_t *g[] = {
        guard_ants_lo, guard_ants_hi, guard_terrain_lo, guard_terrain_hi,
        guard_food_lo, guard_food_hi, guard_under_lo, guard_under_hi,
        guard_pf_lo, guard_pf_hi, guard_pn_lo, guard_pn_hi
    };
    for (unsigned i = 0; i < sizeof(g) / sizeof(g[0]); i++)
        for (int j = 0; j < 8; j++)
            g[i][j] = 0xA5A5A5A5u;
}

static void check_guards(const char *where)
{
    uint32_t *g[] = {
        guard_ants_lo, guard_ants_hi, guard_terrain_lo, guard_terrain_hi,
        guard_food_lo, guard_food_hi, guard_under_lo, guard_under_hi,
        guard_pf_lo, guard_pf_hi, guard_pn_lo, guard_pn_hi
    };
    const char *names[] = {
        "ants_lo", "ants_hi", "terrain_lo", "terrain_hi",
        "food_lo", "food_hi", "under_lo", "under_hi",
        "pf_lo", "pf_hi", "pn_lo", "pn_hi"
    };
    for (unsigned i = 0; i < sizeof(g) / sizeof(g[0]); i++) {
        for (int j = 0; j < 8; j++) {
            if (g[i][j] != 0xA5A5A5A5u) {
                printf("FAIL %s: guard %s[%d] = 0x%08x\n",
                       where, names[i], j, g[i][j]);
                failures++;
                exit(1);
            }
        }
    }
}

static long carried_total(void)
{
    struct ant *a = (struct ant *)ants;
    long c = 0;
    for (int i = 0; i < ant_count; i++)
        c += a[i].carrying;
    return c;
}

static void check_ant_invariants(const char *where)
{
    struct ant *a = (struct ant *)ants;
    CHECK(ant_count >= 0 && ant_count <= MAX_ANTS,
          "%s: ant_count=%d", where, ant_count);
    int alive = 0, queens = 0;
    for (int i = 0; i < ant_count; i++) alive += a[i].alive ? 1 : 0;
    CHECK(alive == ant_alive, "%s: ant_alive=%d but %d slots alive", where, ant_alive, alive);
    CHECK(ant_alive + brood_total <= MAX_ANTS, "%s: alive %d + brood %d > MAX", where, ant_alive, brood_total);
    CHECK(larvae >= 0 && larvae <= brood_total, "%s: larvae=%d brood=%d", where, larvae, brood_total);
    int stages = 0, transit = 0;
    for (int i = 0; i < BROOD_MAX; i++) stages += brood[i * 4] != 0;
    CHECK(stages == brood_total, "%s: brood_total=%d but %d occupied entries", where, brood_total, stages);
    for (int i = 0; i < ant_count; i++) {
        if (!a[i].alive) continue;
        CHECK(a[i].caste >= CASTE_WORKER && a[i].caste <= CASTE_QUEEN,
              "%s: ant %d caste=%d", where, i, a[i].caste);
        if (a[i].caste == CASTE_QUEEN) {
            queens++;
            CHECK(a[i].x8 == QUEEN_TX * 8 + 4 && a[i].y8 == QUEEN_TY * 8 + 4,
                  "%s: queen moved to (%d,%d)", where, a[i].x8, a[i].y8);
        }
        if (a[i].caste != CASTE_WORKER)
            CHECK(a[i].carrying == 0, "%s: non-worker %d carries food", where, i);
        CHECK(a[i].x8 >= 0 && a[i].x8 < GRID_W * 8 && a[i].y8 >= 0 && a[i].y8 < GRID_H * 8,
              "%s: ant %d position x8=%d y8=%d", where, i, a[i].x8, a[i].y8);
        CHECK(a[i].dir >= 0 && a[i].dir <= 7,
              "%s: ant %d dir=%d", where, i, a[i].dir);
        CHECK(a[i].state >= ST_SEARCH && a[i].state <= ST_GO_DIG,
              "%s: ant %d state=%d", where, i, a[i].state);
        CHECK(a[i].carrying == 0 || a[i].carrying == 1,
              "%s: ant %d carrying=%d", where, i, a[i].carrying);
        CHECK(a[i].hunger >= 0 && a[i].hunger < HUNGER_MAX, "%s: ant %d hunger=%d", where, i, a[i].hunger);
        CHECK(a[i].role == ROLE_FORAGER || a[i].role == ROLE_NURSE, "%s: ant %d role=%d", where, i, a[i].role);
        CHECK(a[i].layer == 0 || a[i].layer == 1, "%s: ant %d layer=%d", where, i, a[i].layer);
        if (a[i].caste == CASTE_QUEEN)
            CHECK(a[i].layer == 1, "%s: queen layer=%d", where, a[i].layer);
        /* pipeline units only: a recruited nurse (still ROLE_NURSE) foraging
           carries picked food, which was never counted in nurse_transit */
        if (a[i].role == ROLE_NURSE && a[i].carrying &&
            (a[i].state == ST_GO_BROOD || a[i].state == ST_WORK)) transit++;
        if (a[i].carrying && a[i].state != ST_GO_BROOD && a[i].state != ST_WORK) {
            int q = a[i].quality & 15;   /* bit 16 = player-dropped food */
            CHECK(q >= 1 && q <= 8, "%s: ant %d carries picked food with quality %d", where, i, a[i].quality);
        }
        CHECK(a[i].age >= 0 && a[i].age <= a[i].lifespan && a[i].lifespan >= MAX_AGE * 3 / 4 && a[i].lifespan < MAX_AGE * 5 / 4,
              "%s: ant %d age=%d lifespan=%d", where, i, a[i].age, a[i].lifespan);
        CHECK(a[i].energy <= ENERGY_MAX,
              "%s: ant %d energy=%d", where, i, a[i].energy);
        if (a[i].x8 >= 0 && a[i].x8 < GRID_W * 8 &&
            a[i].y8 >= 0 && a[i].y8 < GRID_H * 8) {
            int tx = a[i].x8 >> 3, ty = a[i].y8 >> 3;
            int idx = ty * GRID_W + tx;
            if (a[i].caste != CASTE_QUEEN)
                CHECK(terrain[idx] != 2 /* T_STONE */,
                      "%s: ant %d stands on stone tile (%d,%d)", where, i, tx, ty);
            if (a[i].layer == 1)
                CHECK(under_tiles[idx] != U_ROCK,
                      "%s: underground ant %d stands on rock (%d,%d)", where, i, tx, ty);
        }
    }
    CHECK(queens == 1, "%s: %d queens alive", where, queens);
    {   int diggers = 0, q_wait = 0, q_busy = 0, used = 0;
        for (int i = 0; i < ant_count; i++) if (a[i].alive && (a[i].state == ST_GO_DIG || a[i].state == ST_DIG)) diggers++;
        for (int k = 0; k < DIG_QUEUE_MAX; k++) { q_wait += dig_queue[k * 3 + 2] == 1; q_busy += dig_queue[k * 3 + 2] == 2; }
        for (int k = 0; k < MAX_JOBS; k++) used += job_used[k] != 0;
        CHECK(diggers == jobs_busy && used == jobs_busy && q_busy == jobs_busy && q_wait == dig_pending,
              "%s: dig bookkeeping: workers %d busy %d slots %d busy-entries %d waiting %d/%d", where, diggers, jobs_busy, used, q_busy, q_wait, dig_pending);
    }
    CHECK(transit == nurse_transit, "%s: nurse_transit=%d but %d nurses carry a unit", where, nurse_transit, transit);
}

static void check_fields(const char *where)
{
    for (int i = 0; i < GRID_CELLS; i++) {
        CHECK(terrain[i] <= T_NEST, "%s: terrain[%d]=%d", where, i, terrain[i]);
        CHECK(under_tiles[i] <= U_ROOM, "%s: under_tiles[%d]=%d", where, i, under_tiles[i]);
        CHECK(phero_food[i] <= PHERO_MAX, "%s: phero_food[%d]=%d", where, i, phero_food[i]);
        CHECK(phero_nest[i] <= PHERO_MAX, "%s: phero_nest[%d]=%d", where, i, phero_nest[i]);
    }
}

static void test_world_gen(void)
{
    fill_guards();
    rng_seed(12345);
    gen_world();
    CHECK(nest_tx == 20 && nest_ty == 20, "nest at (%d,%d)", nest_tx, nest_ty);
    CHECK(terrain[nest_ty * GRID_W + nest_tx] == T_NEST, "nest tile missing");
    int total = count_food_total();
    CHECK(total > 500, "food total too small: %d", total);
    int cnt[5] = {0};
    for (int i = 0; i < GRID_CELLS; i++)
        cnt[under_tiles[i]]++;
    CHECK(cnt[U_QUEEN] == 9, "queen chamber tiles=%d", cnt[U_QUEEN]);
    CHECK(cnt[U_BROOD] == 9, "brood chamber tiles=%d", cnt[U_BROOD]);
    CHECK(cnt[U_STORAGE] == 12, "storage chamber tiles=%d", cnt[U_STORAGE]);
    CHECK(cnt[U_TUNNEL] > 0, "no tunnel tiles");
    CHECK(cnt[U_ROCK] > 0, "no rock tiles");
    CHECK(cnt[U_ROCK] + cnt[U_TUNNEL] + cnt[U_QUEEN] + cnt[U_BROOD] + cnt[U_STORAGE] == GRID_CELLS,
          "underground tile total mismatch");
    check_fields("gen_world");
    check_guards("gen_world");
    printf("ok world_gen: food=%d under=%d/%d/%d/%d/%d\n", total,
           cnt[U_ROCK], cnt[U_TUNNEL], cnt[U_QUEEN], cnt[U_BROOD], cnt[U_STORAGE]);
}

static void test_spawn_food_cluster(void)
{
    rng_seed(999);
    gen_world();
    int seen = 0;
    for (int round = 0; round < 20; round++) {
        memset(food_qty, 0, GRID_CELLS);
        spawn_food_cluster();
        int cells = 0;
        for (int i = 0; i < GRID_CELLS; i++) {
            if (food_qty[i] != 0) {
                cells++;
                CHECK(food_qty[i] >= 50 && food_qty[i] <= 119,
                      "cluster qty out of range: %d at %d", food_qty[i], i);
            }
        }
        if (cells > 0) seen++;
    }
    CHECK(seen == 20, "some clusters spawned no food (%d/20)", seen);

    /* clamp check: start from 250 everywhere, add another cluster */
    memset(food_qty, 250, GRID_CELLS);
    for (int round = 0; round < 20; round++)
        spawn_food_cluster();
    int saturated = 0;
    for (int i = 0; i < GRID_CELLS; i++) {
        CHECK(food_qty[i] >= 250, "clamp wrapped at %d: %d", i, food_qty[i]);
        if (food_qty[i] == 255) saturated++;
    }
    CHECK(saturated > 0, "clamp never saturated");
    check_guards("spawn_food_cluster");
    printf("ok spawn_food_cluster: range 50..119, clamp reached %d cells\n", saturated);
}

static void test_env_tick(void)
{
    rng_seed(4242);
    gen_world();
    int before = count_food_total();
    for (int i = 0; i < 300; i++) env_tick();
    CHECK(count_food_total() == before, "env_tick spawned food while still plentiful");

    memset(food_qty, 0, GRID_CELLS);
    int waited = 0;
    while (count_food_total() == 0 && waited < 300) {
        env_tick();
        waited++;
    }
    CHECK(count_food_total() > 0, "no regeneration after 300 env_tick calls");
    CHECK(waited < 300, "regeneration took %d ticks", waited);
    check_guards("env_tick");
    printf("ok env_tick: regenerated after %d ticks (total now %d)\n",
           waited, count_food_total());
}

static void fresh_colony(unsigned seed);

static void test_calendar(void)
{
    sim_ticks = 0;
    CHECK(calendar_day() == 0 && season_index() == 0 && day_in_season() == 1, "day 1 must be spring day 1");
    sim_ticks = 29 * DAY_TICKS;
    CHECK(calendar_day() == 29 && season_index() == 0 && day_in_season() == 30, "day 30 must end spring");
    sim_ticks = 30 * DAY_TICKS;
    CHECK(calendar_day() == 30 && season_index() == 1 && day_in_season() == 1, "day 31 must start summer");
    sim_ticks = 90 * DAY_TICKS;
    CHECK(season_index() == 3 && day_in_season() == 1, "day 91 must start winter");
    sim_ticks = 120 * DAY_TICKS;
    CHECK(season_index() == 0 && day_in_season() == 1, "day 121 must wrap to spring");
    CHECK(season_of_day(95) == 3 && season_of_day(119) == 3 && season_of_day(120) == 0, "season_of_day boundaries");
    sim_ticks = 0;
    printf("ok calendar: continuous day counter, 30-day seasons, no year wrap in helpers\n");
}

static void test_food_types(void)
{
    static const struct { int kind, lo, hi; } tab[4] = {
        { FK_SEEDS, 50, 119 }, { FK_INSECT, 15, 35 }, { FK_CARCASS, 80, 140 }, { FK_FRUIT, 30, 60 }
    };
    for (int k = 0; k < 4; k++) {
        rng_seed(1000 + (unsigned)tab[k].kind);
        gen_world();
        memset(food_qty, 0, GRID_CELLS);
        memset(food_kind, 0, GRID_CELLS);
        memset(food_decay, 0, GRID_CELLS);
        int placed = spawn_food_source(tab[k].kind);
        CHECK(placed == tab[k].kind, "spawn_food_source returned %d for kind %d", placed, tab[k].kind);
        int cells = 0;
        for (int i = 0; i < GRID_CELLS; i++) {
            if (food_kind[i] != tab[k].kind) continue;
            cells++;
            CHECK(food_qty[i] >= tab[k].lo && food_qty[i] <= tab[k].hi,
                  "kind %d qty %d out of range %d..%d", tab[k].kind, food_qty[i], tab[k].lo, tab[k].hi);
            CHECK(food_decay[i] > 0, "kind %d tile %d has no decay timer", tab[k].kind, i);
        }
        CHECK(cells > 0, "kind %d spawned no tiles", tab[k].kind);
    }

    /* pickup: kind decides the carried quality and the collect time */
    fresh_colony(2024);
    struct ant *a = (struct ant *)ants;
    int w = -1;
    for (int i = 0; i < ant_count; i++)
        if (a[i].alive && a[i].caste == CASTE_WORKER) { w = i; break; }
    CHECK(w >= 0, "no worker for the pickup test");
    static const int kinds[4] = { FK_SEEDS, FK_INSECT, FK_CARCASS, FK_FRUIT };
    static const int expq[4] = { 3, 6, 8, 5 };
    static const int expt[4] = { 6, 8, 12, 8 };
    rain_level = 0;
    for (int k = 0; k < 4; k++) {
        memset(food_qty, 0, GRID_CELLS);
        memset(food_kind, 0, GRID_CELLS);
        memset(food_decay, 0, GRID_CELLS);
        int idx = 5 * GRID_W + 5;
        terrain[idx] = T_GRASS;
        food_qty[idx] = 50; food_kind[idx] = kinds[k]; food_decay[idx] = 10;
        sim_ticks = 5 * 64; food_stored = 0; climate_update();
        a[w].x8 = 5 * 8 + 4; a[w].y8 = 5 * 8 + 4;
        a[w].layer = 0; a[w].state = ST_SEARCH; a[w].role = ROLE_FORAGER;
        a[w].hunger = 0; a[w].energy = ENERGY_MAX; a[w].carrying = 0; a[w].quality = 0; a[w].timer = 0;
        a[w].age = 0; a[w].lifespan = MAX_AGE;
        a[w].hvx = (5 - nest_tx) * 8; a[w].hvy = (5 - nest_ty) * 8;
        int got = -1, q = -1, timer = -1;
        for (int t = 0; t < 30 && got < 0; t++) {
            sim_tick_all();
            if (a[w].carrying) { got = t; q = a[w].quality & 15; timer = a[w].timer; }
        }
        CHECK(got >= 0, "kind %d was never picked up", kinds[k]);
        CHECK(q == expq[k], "kind %d quality %d (expected %d)", kinds[k], q, expq[k]);
        CHECK(timer >= expt[k] - 1 && timer <= expt[k], "kind %d collect timer %d (expected ~%d)", kinds[k], timer, expt[k]);
        CHECK(food_qty[idx] == 49, "kind %d pickup did not take one unit (left %d)", kinds[k], food_qty[idx]);
    }
    check_guards("food_types");
    printf("ok food_types: seeds/insect/carcass/fruit ranges, kind quality + collect times\n");
}

static void test_weather_rot(void)
{
    fresh_colony(777);
    CHECK(rain_level == 0 && weather_kind == WEATHER_CLEAR, "day 0 must start clear");

    /* rain cools the air and stops surface foraging */
    sim_ticks = 5 * 64; food_stored = 0; rain_level = 0; climate_update();
    int clear_temp = air_temp;
    CHECK(forage_ok == 1 && clear_temp >= 18, "spring noon clear: T=%d forage=%d", clear_temp, forage_ok);
    rain_level = 2; climate_update();
    CHECK(air_temp == clear_temp - 4 && forage_ok == 0, "rain: T=%d (was %d) forage=%d", air_temp, clear_temp, forage_ok);
    rain_level = 0; climate_update();
    CHECK(air_temp == clear_temp && forage_ok == 1, "rain cleared: T=%d forage=%d", air_temp, forage_ok);

    /* rain washes pheromone trails out faster */
    long sums[2];
    for (int k = 0; k < 2; k++) {
        phero_clear();
        air_temp = 20;
        rain_level = k ? 2 : 0;
        phero_deposit_food(20 * GRID_W + 20, 60000);
        for (int t = 1; t <= 120; t++) { sim_ticks = t; phero_tick(); }
        long sum = 0;
        for (int i = 0; i < GRID_CELLS; i++) sum += phero_food[i];
        sums[k] = sum;
    }
    rain_level = 0;
    CHECK(sums[0] > 0 && sums[1] * 100 < sums[0] * 85, "rain evaporation: clear %ld vs rain %ld", sums[0], sums[1]);

    /* forced rain window drives rain_level/humidity deterministically */
    sim_ticks = 100; weather_day = 0;
    weather_kind = WEATHER_RAIN; rain_start = 0; rain_end = 1024; rain_intensity = 3;
    weather_tick();
    CHECK(rain_level == 3 && humidity == 93, "forced rain: level=%d humidity=%d", rain_level, humidity);
    weather_reset();
    CHECK(rain_level == 0 && weather_kind == WEATHER_CLEAR, "weather_reset must clear the sky");

    /* rot: countdown, reset, kind clearing, pile immunity, frozen preservation */
    memset(food_qty, 0, GRID_CELLS);
    memset(food_kind, 0, GRID_CELLS);
    memset(food_decay, 0, GRID_CELLS);
    air_temp = 20; rain_level = 0; food_spoiled = 0;
    int idx = 7 * GRID_W + 7;
    food_qty[idx] = 3; food_kind[idx] = FK_INSECT; food_decay[idx] = 1;
    food_rot_tick();
    CHECK(food_qty[idx] == 2 && food_spoiled == 1 && food_decay[idx] == 6,
          "rot step: qty=%d spoiled=%d decay=%d", food_qty[idx], food_spoiled, food_decay[idx]);
    food_decay[idx] = 1; rain_level = 2;              /* faster in rain */
    food_rot_tick();
    CHECK(food_qty[idx] == 1 && food_spoiled == 2, "rain rot: qty=%d spoiled=%d", food_qty[idx], food_spoiled);
    rain_level = 0;
    food_qty[idx] = 1; food_decay[idx] = 1;
    food_rot_tick();
    CHECK(food_qty[idx] == 0 && food_kind[idx] == FK_NONE && food_spoiled == 3,
          "rot to zero: qty=%d kind=%d spoiled=%d", food_qty[idx], food_kind[idx], food_spoiled);
    int pidx = 8 * GRID_W + 8;
    food_qty[pidx] = 5; food_kind[pidx] = FK_PILE; food_decay[pidx] = 1;
    food_rot_tick();
    CHECK(food_qty[pidx] == 5 && food_spoiled == 3, "player pile rotted: qty=%d spoiled=%d", food_qty[pidx], food_spoiled);
    food_qty[idx] = 2; food_kind[idx] = FK_INSECT; food_decay[idx] = 1;
    air_temp = 0;                                     /* frozen: preserved */
    food_rot_tick();
    CHECK(food_qty[idx] == 2 && food_spoiled == 3, "frozen food rotted: qty=%d spoiled=%d", food_qty[idx], food_spoiled);
    air_temp = 20;
    check_guards("weather_rot");
    printf("ok weather+rot: rain cools/blocks/washes out, rot by kind, pile immune, frozen kept (wash %.2fx)\n",
           (double)sums[1] / (double)sums[0]);
}

static void test_pheromones(void)
{
    phero_clear();
    for (int i = 0; i < GRID_CELLS; i++)
        CHECK(phero_food[i] == 0 && phero_nest[i] == 0, "phero_clear left data");
    phero_deposit_food(123, 100000);
    CHECK(phero_food[123] == PHERO_MAX, "food deposit not clamped: %d", phero_food[123]);
    phero_deposit_nest(456, 100000);
    CHECK(phero_nest[456] == PHERO_MAX, "nest deposit not clamped: %d", phero_nest[456]);
    CHECK(phero_food_at(123 % GRID_W, 123 / GRID_W) == PHERO_MAX, "phero_food_at mismatch");
    CHECK(phero_nest_at(456 % GRID_W, 456 / GRID_W) == PHERO_MAX, "phero_nest_at mismatch");
    CHECK(phero_food_at(-1, 0) == 0 && phero_food_at(GRID_W, 0) == 0 &&
          phero_food_at(0, -1) == 0 && phero_food_at(0, GRID_H) == 0,
          "phero_food_at out-of-bounds not zero");
    CHECK(phero_nest_at(-1, 0) == 0 && phero_nest_at(GRID_W, 0) == 0,
          "phero_nest_at out-of-bounds not zero");

    phero_clear();
    sim_ticks = 1;               /* not a diffusion tick */
    phero_deposit_food(820, 1000);
    phero_tick();
    CHECK(phero_food[820] < 1000 && phero_food[820] > 0,
          "evaporation unexpected: %d", phero_food[820]);

    phero_clear();
    sim_ticks = 32;              /* diffusion tick for both fields (food: every 32) */
    phero_deposit_food(820, 30000);
    phero_deposit_nest(820, 30000);
    phero_tick();
    int neighbor = 819;
    CHECK(phero_food[neighbor] > 0, "food pheromone did not diffuse (neighbour %d)", phero_food[neighbor]);
    CHECK(phero_food[neighbor] < phero_food[820], "diffusion must attenuate away from the deposit");
    CHECK(phero_nest[neighbor] > 0, "nest pheromone did not diffuse");
    for (int i = 0; i < GRID_CELLS; i++) {
        CHECK(phero_food[i] <= PHERO_MAX && phero_nest[i] <= PHERO_MAX,
              "diffusion exceeded bounds at %d: %d/%d", i, phero_food[i], phero_nest[i]);
    }
    check_guards("pheromones");
    printf("ok pheromones: clamp, bounds, evaporation, diffusion\n");
}

static void test_iso_camera(void)
{
    int maxerr = 0;
    for (int ty = 0; ty < GRID_H; ty++) {
        for (int tx = 0; tx < GRID_W; tx++) {
            int sx, sy, tx2, ty2, fx, fy;
            wrap_iso_tile_center(tx, ty, &sx, &sy);
            wrap_screen_to_tile(sx, sy, &tx2, &ty2);
            int ex = abs(tx2 - tx), ey = abs(ty2 - ty);
            if (ex > maxerr) maxerr = ex;
            if (ey > maxerr) maxerr = ey;
            CHECK(tx2 == tx && ty2 == ty,
                  "iso roundtrip (%d,%d) -> (%d,%d) -> (%d,%d)",
                  tx, ty, sx, sy, tx2, ty2);
            wrap_iso_fixed_to_screen(tx * 8 + 4, ty * 8 + 4, &fx, &fy);
            CHECK(fx == sx && fy == sy,
                  "fixed centre mismatch (%d,%d): %d,%d vs %d,%d",
                  tx, ty, fx, fy, sx, sy);
        }
    }

    nest_tx = 20; nest_ty = 20;
    cam_center_nest();
    int nsx, nsy;
    wrap_iso_tile_center(nest_tx, nest_ty, &nsx, &nsy);
    CHECK(cam_x == nsx - VIEW_W / 2 && cam_y == nsy - VIEW_H / 2,
          "cam_center_nest: cam=(%d,%d) expected (%d,%d)",
          cam_x, cam_y, nsx - VIEW_W / 2, nsy - VIEW_H / 2);
    int cam_max_x = ISO_TEX_W - VIEW_W + 320;
    int cam_max_y = ISO_TEX_H - VIEW_H + 160;
    CHECK(cam_x >= -320 && cam_x <= cam_max_x && cam_y >= -160 && cam_y <= cam_max_y,
          "camera out of clamp range (%d,%d)", cam_x, cam_y);
    cam_pan(10000, 10000);
    CHECK(cam_x == cam_max_x && cam_y == cam_max_y,
          "camera pan high clamp (%d,%d)", cam_x, cam_y);
    cam_pan(-10000, -10000);
    CHECK(cam_x == -320 && cam_y == -160,
          "camera pan low clamp (%d,%d)", cam_x, cam_y);
    check_guards("iso_camera");
    printf("ok iso_camera: 1600 roundtrips (max err %d), camera clamps\n", maxerr);
}


static void test_diffusion_symmetry(void)
{
    /* A point source must spread identically in all four directions.
     * (The old in-place pass drifted towards the bottom-right.) */
    phero_clear();
    const int cx = 20, cy = 20, c = cy * GRID_W + cx;
    phero_deposit_nest(c, 60000);          /* both fields diffuse through the double buffer */
    for (int round = 1; round <= 5; round++) {
        sim_ticks = round * 8;           /* diffusion happens on multiples of 8 */
        phero_tick();
    }
    int spread = 0;
    for (int dy = -6; dy <= 6; dy++) {
        for (int dx = -6; dx <= 6; dx++) {
            int v   = phero_nest[(cy + dy) * GRID_W + cx + dx];
            int mx  = phero_nest[(cy + dy) * GRID_W + cx - dx];
            int my  = phero_nest[(cy - dy) * GRID_W + cx + dx];
            int tr  = phero_nest[(cy + dx) * GRID_W + cx + dy];
            CHECK(v == mx && v == my && v == tr,
                  "diffusion asymmetric at (%+d,%+d): %d / %d / %d / %d", dx, dy, v, mx, my, tr);
            if (v > 0) spread++;
        }
    }
    CHECK(spread > 20, "diffusion barely spread (%d cells)", spread);

    /* the food trail field must diffuse symmetrically too (every 32 ticks) */
    phero_clear();
    phero_deposit_food(c, 60000);
    for (int round = 1; round <= 5; round++) { sim_ticks = round * 32; phero_tick(); }
    int spread_f = 0;
    for (int dy = -6; dy <= 6; dy++) for (int dx = -6; dx <= 6; dx++) {
        int v  = phero_food[(cy + dy) * GRID_W + cx + dx];
        int mx = phero_food[(cy + dy) * GRID_W + cx - dx];
        int my = phero_food[(cy - dy) * GRID_W + cx + dx];
        int tr = phero_food[(cy + dx) * GRID_W + cx + dy];
        CHECK(v == mx && v == my && v == tr, "food diffusion asymmetric at (%+d,%+d)", dx, dy);
        if (v > 0) spread_f++;
    }
    CHECK(spread_f > 20, "food diffusion barely spread (%d cells)", spread_f);
    printf("   food diffusion: %d cells reached, 4-fold symmetric\n", spread_f);
    check_guards("diffusion");
    printf("ok diffusion_symmetry: 5 passes, %d cells reached, 4-fold symmetric\n", spread);
}

static void meal_credit_reset(void) { extern int meal_credit; meal_credit = 0; }
static void fresh_colony(unsigned seed)
{
    fill_guards();
    rng_seed(seed);
    gen_world();
    init_colony();
}

static void test_climate_and_flows(void)
{
    fresh_colony(4242);
    /* temperature: season base + time of day. day 0 = spring, noon = slot 5 */
    sim_ticks = 5 * 64; food_stored = 0; climate_update();
    CHECK(air_temp >= 18 && air_temp <= 22 && forage_ok == 1 && metab_mask == 15,
          "spring noon: T=%d forage=%d mask=%d", air_temp, forage_ok, metab_mask);
    sim_ticks = 13 * 64; climate_update();                       /* spring night */
    CHECK(air_temp < 10 && forage_ok == 0 && metab_mask == 63, "spring night: T=%d forage=%d", air_temp, forage_ok);
    sim_ticks = (95u << 10) + 5 * 64; climate_update();          /* winter noon */
    CHECK(air_temp <= 9 && forage_ok == 0, "winter noon: T=%d forage=%d (nobody leaves the nest)", air_temp, forage_ok);
    sim_ticks = (40u << 10) + 5 * 64; climate_update();          /* summer noon */
    CHECK(air_temp >= 30 && forage_ok == 1, "summer noon: T=%d", air_temp);
    food_stored = STORE_CAP; climate_update();
    CHECK(forage_ok == 0, "full store must stop foraging");
    food_stored = 0;

    /* flow fields: targets at 0, every reachable tile has a strictly lower neighbour */
    CHECK(flow_nest[nest_ty * GRID_W + nest_tx] == 0, "flow_nest target");
    CHECK(flow_nest[STORE_TY * GRID_W + STORE_TX] < 255 && flow_nest[BROOD_TY * GRID_W + BROOD_TX] < 255,
          "store/brood unreachable from the nest");
    CHECK(flow_store[STORE_TY * GRID_W + STORE_TX] == 0 && flow_brood[BROOD_TY * GRID_W + BROOD_TX] == 0, "flow targets");
    int checked = 0;
    unsigned char *fields[3] = { flow_nest, flow_store, flow_brood };
    for (int f = 0; f < 3; f++)
        for (int y = 0; y < GRID_H; y++)
            for (int x = 0; x < GRID_W; x++) {
                int v = fields[f][y * GRID_W + x];
                if (v == 0 || v == 255) continue;
                int ok = 0;
                const int dx[4] = {1, 0, -1, 0}, dy[4] = {0, 1, 0, -1};
                for (int k = 0; k < 4; k++) {
                    int nx = x + dx[k], ny = y + dy[k];
                    if (nx >= 0 && nx < GRID_W && ny >= 0 && ny < GRID_H && fields[f][ny * GRID_W + nx] == v - 1) ok = 1;
                }
                CHECK(ok, "flow field %d: tile (%d,%d)=%d has no way down", f, x, y, v);
                CHECK(terrain[y * GRID_W + x] != 2, "flow reaches a stone tile");
                checked++;
            }
    printf("ok climate+flows: seasons/day-night gate foraging, %d flow tiles consistent\n", checked);
}


static int carved_connected(void)
{   /* every dug tile must be 4-connected to the storage chamber; returns the number NOT reached */
    static unsigned char seen[GRID_CELLS];
    static int stack[GRID_CELLS];
    memset(seen, 0, sizeof seen);
    int sp = 0, start = STORE_TY * GRID_W + STORE_TX, n = 0, total = 0;
    stack[sp++] = start; seen[start] = 1;
    while (sp) {
        int i = stack[--sp]; n++;
        int x = i % GRID_W, y = i / GRID_W;
        const int dx[4] = {1, -1, 0, 0}, dy[4] = {0, 0, 1, -1};
        for (int k = 0; k < 4; k++) {
            int nx = x + dx[k], ny = y + dy[k];
            if (nx < 0 || ny < 0 || nx >= GRID_W || ny >= GRID_H) continue;
            int j = ny * GRID_W + nx;
            if (!seen[j] && under_tiles[j] != U_ROCK) { seen[j] = 1; stack[sp++] = j; }
        }
    }
    for (int i = 0; i < GRID_CELLS; i++) total += under_tiles[i] != U_ROCK;
    return total - n;
}

static void test_digging(void)
{
    fresh_colony(9090);
    CHECK(storage_tiles == 12 && store_cap == 12 * STORE_PER_TILE && brood_cap == 63,
          "initial capacities: %d tiles, store %d, brood %d", storage_tiles, store_cap, brood_cap);
    CHECK(housing_cap == room_tiles * HOUSING_PER_TILE && carved_tiles > 60, "housing %d for %d carved tiles (%d rooms)", housing_cap, carved_tiles, room_tiles);
    CHECK(room_tiles == 0 && housing_cap == 0, "generated nest has no living quarters yet: rooms=%d housing=%d", room_tiles, housing_cap);
    CHECK(carved_connected() == 0, "the generated nest is not connected");

    /* 1. a nearly full store -> tiles next to the store are queued and dug in parallel.
       Housing is raised first so dig_plan queues storage only (rooms are scenario 2). */
    sim_ticks = 5 * 64;
    housing_cap = 1000000;
    food_stored = 560;
    int guard = 0;
    while (dig_pending + jobs_busy == 0 && guard++ < 600) { food_stored = 560; sim_tick_all(); }
    CHECK(dig_pending + jobs_busy > 0, "nothing queued although the store is nearly full");
    int queued = 0;
    for (int k = 0; k < DIG_QUEUE_MAX; k++) if (dig_queue[k * 3 + 2]) {
        int idx = dig_queue[k * 3], type = dig_queue[k * 3 + 1];
        CHECK(type == U_STORAGE && under_tiles[idx] == U_ROCK, "queued tile %d: type %d", idx, type);
        CHECK(under_tiles[idx - 1] == U_STORAGE || under_tiles[idx + 1] == U_STORAGE ||
              under_tiles[idx - GRID_W] == U_STORAGE || under_tiles[idx + GRID_W] == U_STORAGE, "queued tile %d not next to the store", idx);
        queued++;
    }
    CHECK(queued >= 2 && queued <= 3, "%d tiles queued", queued);
    int max_parallel = 0;
    for (int t = 0; t < 4000 && dug_total < 3; t++) {
        if (t % 50 == 0) food_stored = 560;
        sim_tick_all();
        if (jobs_busy > max_parallel) max_parallel = jobs_busy;
    }
    CHECK(dug_total >= 3, "only %d tiles dug", dug_total);
    CHECK(max_parallel >= 2, "digging was never parallel (max %d)", max_parallel);
    CHECK(storage_tiles == 12 + dug_total && store_cap == storage_tiles * STORE_PER_TILE, "capacity after digging: %d tiles, %d", storage_tiles, store_cap);
    CHECK(ui_world_dirty == 1, "world not flagged for rebuild");
    CHECK(carved_connected() == 0, "dug tiles are disconnected");
    printf("ok digging (parallel): %d tiles dug, up to %d workers at once, store capacity %d -> %d\n", dug_total, max_parallel, 12 * STORE_PER_TILE, store_cap);

    /* 2. the nest is full of ants -> a tunnel and a new chamber of living quarters */
    fresh_colony(9091);
    sim_ticks = 5 * 64;
    housing_cap = ant_alive;                                         /* as if the colony had outgrown its nest */
    guard = 0;
    while (dig_pending + jobs_busy == 0 && guard++ < 600) { housing_cap = ant_alive; food_stored = 100; sim_tick_all(); }
    int tunnels = 0, rooms = 0;
    for (int k = 0; k < DIG_QUEUE_MAX; k++) if (dig_queue[k * 3 + 2]) {
        int type = dig_queue[k * 3 + 1];
        tunnels += type == U_TUNNEL; rooms += type == U_ROOM;
    }
    CHECK(rooms >= 7 && rooms <= 9 && tunnels >= 1, "new chamber: %d room tiles, %d tunnel tiles queued", rooms, tunnels);
    int done_t = 0;
    for (int t = 0; t < 60000 && (dig_pending + jobs_busy) > 0; t++) { food_stored = 100; sim_tick_all(); done_t = t; }
    CHECK(dig_pending + jobs_busy == 0, "the chamber was not finished (%d waiting, %d busy)", dig_pending, jobs_busy);
    CHECK(room_tiles >= 7, "room tiles = %d", room_tiles);
    {   /* flows rebuilt after excavation: the new room is reachable from the nest */
        int room_idx = -1;
        for (int i = 0; i < GRID_CELLS; i++) if (under_tiles[i] == U_ROOM) { room_idx = i; break; }
        CHECK(room_idx >= 0 && flow_nest[room_idx] < 255 && flow_store[room_idx] < 255,
              "new room unreachable in flows (nest=%d store=%d)", flow_nest[room_idx], flow_store[room_idx]);
    }
    CHECK(carved_connected() == 0, "the new chamber is not connected to the nest (%d tiles cut off)", carved_connected());
    CHECK(housing_cap == room_tiles * HOUSING_PER_TILE && room_tiles >= 7, "housing after digging = %d (rooms %d)", housing_cap, room_tiles);
    printf("ok new chamber: %d tunnel tiles + %d room tiles dug in %d ticks, all connected, housing %d\n", tunnels, room_tiles, done_t, housing_cap);

    /* 3. a worker that dies on the job gives it back */
    fresh_colony(9092);
    sim_ticks = 5 * 64; food_stored = 560;
    struct ant *a = (struct ant *)ants;
    int victim = -1;
    for (int k = 0; k < 4000 && victim < 0; k++) {
        food_stored = 560; sim_tick_all();
        for (int i = 1; i < ant_count; i++) if (a[i].alive && (a[i].state == ST_GO_DIG || a[i].state == ST_DIG)) { victim = i; break; }
    }
    CHECK(victim >= 0, "nobody took a job");
    int pend0 = dig_pending, busy0 = jobs_busy;
    a[victim].age = a[victim].lifespan;
    sim_tick_all();
    CHECK(!a[victim].alive, "victim survived");
    CHECK(dig_pending + jobs_busy >= pend0 + busy0, "the dead worker's job was lost (%d+%d before, %d+%d after)", pend0, busy0, dig_pending, jobs_busy);
    check_ant_invariants("digging");
    check_guards("digging");
}


static void test_food_drop(void)
{
    fresh_colony(2024);
    int stone = -1;
    for (int i = 0; i < GRID_CELLS && stone < 0; i++) if (terrain[i] == 2) stone = i;
    CHECK(stone >= 0 && food_drop(stone) == 0 && drop_total == 0, "dropping on a stone must do nothing");

    for (int i = 0; i < GRID_CELLS; i++) food_qty[i] = 0;
    const int cx = 33, cy = 20, idx = cy * GRID_W + cx;
    for (int dy = -3; dy <= 3; dy++) for (int dx = -3; dx <= 3; dx++) terrain[(cy + dy) * GRID_W + cx + dx] = 0;
    int units = food_drop(idx);
    CHECK(units == DROP_CENTER + 8 * DROP_SIDE && drop_total == units && drop_active == 1,
          "drop: %d units, total %d, active %d", units, drop_total, drop_active);
    CHECK(food_qty[idx] == DROP_CENTER && food_qty[idx + 1] == DROP_SIDE && food_mark[idx] == 1 && food_mark[idx + GRID_W - 1] == 1,
          "pile layout / marks");

    /* its smell reaches 2 tiles: level 3 on it, 1 two tiles away, nothing at 3 */
    sim_ticks = 8; food_tick();
    /* (the pile covers idx-1 .. idx+1, so the edge tile is still level 3) */
    CHECK(scent_player[idx] == 3 && scent_player[idx + 1] == 3 && scent_player[idx + 2] == 2 && scent_player[idx + 3] == 1 && scent_player[idx + 4] == 0,
          "odour levels %d %d %d %d %d", scent_player[idx], scent_player[idx + 1], scent_player[idx + 2], scent_player[idx + 3], scent_player[idx + 4]);

    /* the transport: discovery, then an organised carry-home */
    sim_ticks = 0; climate_update();                    /* spring morning */
    int noticed = -1, done = -1, half = -1, maxrec = 0, peak = 0, last_del = 0;
    for (int t = 1; t <= 45000 && done < 0; t++) {
        sim_tick_all();
        if (noticed < 0 && drop_noticed) noticed = t;
        if (half < 0 && drop_delivered >= units / 2) half = t;
        if (recruit_level > maxrec) maxrec = recruit_level;
        if (!drop_active) done = t;
        if (t % 500 == 0) { if (drop_delivered - last_del > peak) peak = drop_delivered - last_del; last_del = drop_delivered; }
    }
    CHECK(noticed > 0, "nobody ever noticed the food");
    CHECK(done > noticed, "the pile was never emptied (left %d, delivered %d)", drop_left, drop_delivered);
    CHECK(maxrec > 0, "a rich delivery must alert the nest");
    for (int t = 0; t < 600; t++) sim_tick_all();       /* the last carriers arrive */
    CHECK(drop_delivered >= units - 6 && drop_delivered <= units,
          "delivered %d of %d units of dropped food", drop_delivered, units);
    printf("ok food_drop: noticed after %d ticks, half home at %d, emptied at %d, peak %d units / 500 ticks, delivered %d/%d, alert %d\n",
           noticed, half, done, peak, drop_delivered, units, maxrec);
    /* a second drop starts its own statistics (per-drop, not cumulative) */
    int units2 = food_drop(idx);
    CHECK(units2 == units && drop_total == units2 && drop_delivered == 0 && drop_active == 1,
          "second drop stats: total=%d delivered=%d", drop_total, drop_delivered);
    check_ant_invariants("food drop");
    check_guards("food drop");
}

static void test_lifecycle(void)
{
    fresh_colony(777);
    CHECK(brood_cells == 9, "brood_cells=%d", brood_cells);
    colony_census();
    CHECK(census_q == 1, "queens=%d", census_q);
    int exp_s = 0;
    for (int i = 1; i < INIT_ANTS; i++) if (i % SOLDIER_EVERY == SOLDIER_EVERY - 1) exp_s++;
    CHECK(census_s == exp_s, "soldiers=%d expected %d", census_s, exp_s);
    CHECK(census_w + census_s + census_q == INIT_ANTS && ant_alive == INIT_ANTS,
          "census %d+%d+%d vs alive %d", census_w, census_s, census_q, ant_alive);
    struct ant *a = (struct ant *)ants;
    int nurses = 0, foragers = 0;
    for (int i = 1; i < INIT_ANTS; i++) if (a[i].caste == CASTE_WORKER) {
        CHECK((a[i].age < NURSE_AGE) == (a[i].role == ROLE_NURSE), "ant %d: age %d role %d", i, a[i].age, a[i].role);
        if (a[i].role == ROLE_NURSE) nurses++; else foragers++;
    }
    CHECK(nurses > 10 && foragers > 30, "age-based task split: %d nurses / %d foragers", nurses, foragers);

    /* 1. death by old age frees the slot */
    CHECK(a[1].caste == CASTE_WORKER && a[1].state == ST_IDLE, "slot 1 not an idle worker");
    a[1].age = a[1].lifespan;
    int deaths0 = ant_deaths;
    sim_tick_all();
    CHECK(a[1].alive == 0 && ant_alive == INIT_ANTS - 1 && ant_deaths == deaths0 + 1, "old-age death bookkeeping");
    {   int h = (corpse_head + 127) & 127;                       /* the body is remembered where it fell */
        CHECK(corpse[h * 4] == a[1].x8 && corpse[h * 4 + 1] == a[1].y8 && corpse[h * 4 + 3] == sim_ticks + 1,
              "corpse record: (%d,%d) tick %d vs ant (%d,%d) tick %d", corpse[h * 4], corpse[h * 4 + 1], corpse[h * 4 + 3] - 1, a[1].x8, a[1].y8, sim_ticks);
    }

    /* 2. a pupa emerges into the freed slot */
    brood_cells = 0;                    /* keep the queen from laying during the test */
    brood[0] = 3; brood[1] = 1; brood[2] = 0; brood[3] = 0; brood_total = 1;
    int born0 = ants_born;
    sim_tick_all();
    CHECK(ants_born == born0 + 1 && brood_total == 0 && brood[0] == 0, "pupa did not emerge");
    CHECK(a[1].alive == 1 && a[1].age <= 2 && a[1].role == ROLE_NURSE && ant_alive == INIT_ANTS,
          "newborn: alive=%d age=%d role=%d pop=%d", a[1].alive, a[1].age, a[1].role, ant_alive);
    CHECK(ant_count == INIT_ANTS, "array grew although a slot was free");

    /* 3. a hungry larva is fed by a nurse, carried unit by unit from the store */
    sim_ticks = 5 * 64; food_stored = 50; climate_update();
    for (int i = 1; i < ant_count; i++) a[i].hunger = 0;
    int spent0 = food_spent, stock0 = food_stored;
    brood[0] = 2; brood[1] = 0; brood[2] = 0; brood[3] = 0; brood_total = 1;     /* larva, fed 0 */
    int fed_at = -1;
    for (int t = 0; t < 4000 && fed_at < 0; t++) {
        sim_tick_all();
        if (brood[0] == 3 || brood[0] == 0) fed_at = t;
    }
    CHECK(fed_at >= 0, "the larva was never fed (stage %d fed %d need %d transit %d)", brood[0], brood[2], need_units, nurse_transit);
    CHECK(food_spent - spent0 == LARVA_NEED, "food spent on the larva: %d (expected %d)", food_spent - spent0, LARVA_NEED);
    CHECK(nurse_transit >= 0 && nurse_transit <= 1, "nurse_transit=%d", nurse_transit);
    printf("   nurse fed the larva after %d ticks (stock %d -> %d)\n", fed_at, stock0, food_stored);

    /* 4. an unfed larva starves */
    for (int i = 0; i < BROOD_MAX * 4; i++) brood[i] = 0;
    brood_total = 0; food_stored = 0; meal_credit_reset();
    brood[0] = 2; brood[1] = 0; brood[2] = 0; brood[3] = 0; brood_total = 1;
    for (int t = 0; t < LARVA_STARVE + 50; t++) sim_tick_all();
    CHECK(brood_total == 0 && brood[0] == 0, "an unfed larva survived (stage %d)", brood[0]);

    /* 5. a hungry ant goes to the nest and eats; one with no food dies of hunger */
    food_stored = 40; sim_ticks = 5 * 64; climate_update();
    CHECK(a[2].caste == CASTE_WORKER, "slot 2 not a worker");
    a[2].hunger = HUNGER_EAT + 10; a[2].state = ST_IDLE;
    int eaten0 = food_eaten;
    for (int t = 0; t < 1500 && a[2].hunger > 100; t++) sim_tick_all();
    CHECK(a[2].alive && a[2].hunger <= 100, "hungry ant never ate (hunger %d, state %d)", a[2].hunger, a[2].state);
    (void)eaten0;
    food_stored = 0; meal_credit_reset();
    sim_ticks = (95u << 10) + 5 * 64; climate_update();     /* winter: nobody forages, so nothing can feed it */
    a[3].hunger = HUNGER_MAX - 3; a[3].state = ST_IDLE;
    int starved0 = ant_starved;
    for (int t = 0; t < 4000 && a[3].alive; t++) { food_stored = 0; meal_credit_reset(); sim_tick_all(); }   /* cold nights slow hunger: be patient */
    CHECK(!a[3].alive && ant_starved == starved0 + 1, "starvation death (alive=%d starved=%d)", a[3].alive, ant_starved - starved0);

    brood_cells = 9;
    check_ant_invariants("lifecycle");
    check_guards("lifecycle");
    printf("ok lifecycle: castes+roles, old-age death, pupa emergence, nurse feeding, larval starvation, eating, starvation\n");
}

static void test_recruitment(void)
{
    /* the trail laid on the way home: richer source -> stronger, farther -> weaker */
    int rich = food_deposit_amount(8, 0), poor = food_deposit_amount(1, 0);
    int near = food_deposit_amount(4, 0), far = food_deposit_amount(4, 128), half = food_deposit_amount(4, 64);
    CHECK(rich > poor * 4, "richness must scale the mark: %d vs %d", rich, poor);
    CHECK(near > far * 2, "mark must fade with distance: %d vs %d", near, far);
    CHECK(abs(half * 2 - near) <= 2, "half-life of the mark at 64 steps: %d vs %d", half, near);
    CHECK(food_deposit_amount(1, 100000) >= 1, "a mark is never zero");

    /* evaporation: cold keeps the trail, heat erases it (the same deposit, 120 ticks) */
    int sums[3];
    const int temps[3] = { 0, 20, 35 };
    for (int k = 0; k < 3; k++) {
        phero_clear();
        air_temp = temps[k];
        phero_deposit_food(20 * GRID_W + 20, 60000);
        for (int t = 1; t <= 120; t++) { sim_ticks = t; phero_tick(); }
        long sum = 0;
        for (int i = 0; i < GRID_CELLS; i++) sum += phero_food[i];
        sums[k] = (int)sum;
    }
    CHECK(sums[0] > sums[1] && sums[1] > sums[2], "evaporation must grow with temperature: %d / %d / %d", sums[0], sums[1], sums[2]);
    check_guards("recruitment");
    printf("ok recruitment: deposit rich/poor=%d/%d, near/far=%d/%d, trail left after 120 ticks cold/mild/hot=%d/%d/%d\n",
           rich, poor, near, far, sums[0], sums[1], sums[2]);
}

static void test_foraging_speed(void)
{
    /* the colony must still find and deliver food quickly (guards against regressions of trails) */
    long total = 0;
    for (unsigned sd = 1; sd <= 6; sd++) {
        fresh_colony(sd * 2654435761u);
        int t = 0;
        while (deliveries < 300 && t < 60000) { sim_tick_all(); t++; }
        CHECK(deliveries >= 300, "seed %u: only %d deliveries after %d ticks", sd, deliveries, t);
        total += t;
    }
    CHECK(total / 6 < 20000, "mean time to 300 deliveries too slow: %ld ticks", total / 6);
    printf("ok foraging_speed: 300 deliveries in %ld ticks on average (6 seeds)\n", total / 6);
}

static void test_movement_rules(void)
{
    /* corner cutting + diagonal speed + soldier patrol, over 80k ticks */
    fill_guards();
    rng_seed(31337);
    gen_world();
    init_colony();
    struct ant *a = (struct ant *)ants;
    static int px[MAX_ANTS], py[MAX_ANTS], pa[MAX_ANTS], pal[MAX_ANTS];
    double len_s = 0, len_d = 0; long n_s = 0, n_d = 0;
    long ld_n = 0, ld_d = 0, ul_n = 0, ul_d = 0;   /* straight moves, loaded vs unloaded */
    int cuts = 0, diag_tile_changes = 0, maxpatrol = 0, lost = 0, worst_gap = 0;
    long sold_ticks = 0, sold_far = 0, pi_n = 0;
    double pi_sx = 0, pi_sy = 0, pi_s2 = 0;
    static int last_centre[MAX_ANTS];
    for (int t = 0; t < 80000; t++) {
        for (int i = 0; i < ant_count; i++) {
            px[i] = a[i].x8; py[i] = a[i].y8; pa[i] = a[i].age; pal[i] = a[i].alive;
        }
        sim_tick_all();
        for (int i = 0; i < ant_count; i++) {
            /* grid alignment: every ant must pass through a tile centre regularly,
             * otherwise it never decides anything (the original spawn jitter bug) */
            if (a[i].alive && !pal[i]) last_centre[i] = t;
            if (a[i].alive && a[i].caste != CASTE_QUEEN) {
                if ((a[i].x8 & 7) == 4 && (a[i].y8 & 7) == 4) last_centre[i] = t;
                int gap = t - last_centre[i];
                if (gap > worst_gap) worst_gap = gap;
                if (gap > 40) lost++;
            }
            if (!pal[i] || !a[i].alive || a[i].age != pa[i] + 1) continue;
            if (a[i].caste == CASTE_QUEEN) continue;
            int dx = a[i].x8 - px[i], dy = a[i].y8 - py[i];
            if (abs(dx) > 1 || abs(dy) > 1) continue;      /* respawn, not a step */
            int moved = (dx != 0 || dy != 0);
            /* speed accounting (ticks where the ant stood still count too) */
            if (a[i].caste == CASTE_WORKER && (a[i].state == ST_SEARCH || a[i].state == 2)) {
                double ex = a[i].hvx - (a[i].x8 - (nest_tx * 8 + 4)), ey = a[i].hvy - (a[i].y8 - (nest_ty * 8 + 4));
                pi_sx += ex; pi_sy += ey; pi_s2 += ex * ex + ey * ey; pi_n++;
            }
            if (a[i].state == ST_SEARCH || a[i].state == ST_RETURN) {
                double l = moved ? (dx && dy ? 1.41421356 : 1.0) : 0.0;
                if (a[i].dir & 1) { len_d += l; n_d++; } else { len_s += l; n_s++; }
                if (!(a[i].dir & 1)) {          /* straight headings: loaded vs unloaded speed */
                    if (a[i].carrying) { ld_d++; if (moved) ld_n++; }
                    else               { ul_d++; if (moved) ul_n++; }
                }
            }
            int tx0 = px[i] >> 3, ty0 = py[i] >> 3, tx1 = a[i].x8 >> 3, ty1 = a[i].y8 >> 3;
            if (tx0 != tx1 && ty0 != ty1) {
                diag_tile_changes++;
                if (terrain[ty0 * GRID_W + tx1] == 2 || terrain[ty1 * GRID_W + tx0] == 2) cuts++;
            }
            if (a[i].caste == CASTE_SOLDIER) {
                int d = abs((a[i].x8 >> 3) - nest_tx) + abs((a[i].y8 >> 3) - nest_ty);
                if (d > maxpatrol) maxpatrol = d;
                sold_ticks++;
                if (d > patrol_r + 4) sold_far++;
            }
        }
    }
    {
        double rms = sqrt(pi_s2 / (double)pi_n), mx = pi_sx / pi_n, my = pi_sy / pi_n;
        CHECK(pi_n > 1000, "too few forager samples");
        CHECK(rms > 3.0 && rms < 120.0, "path-integration error rms %.1f (1/8 tile): must be real but bounded", rms);
        CHECK(fabs(mx) < 6.0 && fabs(my) < 6.0, "path-integration error is biased: (%.2f, %.2f)", mx, my);
        printf("   path integration error: rms %.1f/8 tile (%.1f tiles), mean (%.2f,%.2f)\n", rms, rms / 8, mx, my);
    }
    CHECK(lost == 0, "%d ant-ticks spent off the grid (worst gap %d ticks without reaching a tile centre)", lost, worst_gap);
    CHECK(cuts == 0, "%d steps cut across the corner of two stones (of %d diagonal tile changes)",
          cuts, diag_tile_changes);
    double v_s = len_s / n_s, v_d = len_d / n_d;
    CHECK(v_d / v_s > 0.85 && v_d / v_s < 1.15,
          "diagonal/straight speed ratio %.3f (straight %.3f, diagonal %.3f)", v_d / v_s, v_s, v_d);
    CHECK(ul_d > 1000 && ld_d > 1000, "loaded-speed samples: unloaded %ld loaded %ld", ul_d, ld_d);
    double lr = (ld_d && ul_d) ? ((double)ld_n / ld_d) / ((double)ul_n / ul_d) : 0;
    CHECK(lr > 0.75 && lr < 0.97, "loaded straight speed ratio %.3f (expected ~0.875)", lr);
    printf("   loaded speed: %.2f of unloaded (straight headings)\n", lr);
    CHECK(sold_ticks > 0 && sold_far * 100 < sold_ticks * 8,
          "soldiers spend %ld/%ld ticks more than %d tiles from the nest", sold_far, sold_ticks, patrol_r + 4);
    check_ant_invariants("movement");
    check_guards("movement");
    printf("ok movement: always on grid (worst gap %d ticks), 0 corner cuts in %d diagonal tile changes, speed diag/straight=%.2f, soldiers beyond R+4: %.1f%% of the time (max %d)\n",
           worst_gap, diag_tile_changes, v_d / v_s, 100.0 * sold_far / sold_ticks, maxpatrol);
}

static void test_layers(void)
{
    /* two navigable layers: surface ants walk on terrain, underground ants
       only inside dug tiles; both populations exist while the colony runs */
    fresh_colony(777);
    struct ant *a = (struct ant *)ants;
    CHECK(a[0].caste == CASTE_QUEEN && a[0].layer == 1, "queen layer=%d", a[0].layer);
    for (int i = 1; i < INIT_ANTS; i++)
        if (a[i].caste == CASTE_SOLDIER)
            CHECK(a[i].layer == 0, "soldier %d spawns underground (layer=%d)", i, a[i].layer);
    /* journal events: a forced death and an empty store must both be pushed */
    a[1].age = a[1].lifespan;
    sim_tick_all();
    CHECK(!a[1].alive, "ant 1 should have died of old age");
    int saw_death = 0, saw_low = 0;
    for (int k = 0; k < 3; k++) {
        if (evt_log[k * 2] == EVT_DEATH) saw_death = 1;
        if (evt_log[k * 2] == EVT_FOOD_LOW) saw_low = 1;
    }
    CHECK(saw_death, "EVT_DEATH never pushed");
    CHECK(saw_low, "EVT_FOOD_LOW never pushed (store=%d cap=%d)", food_stored, store_cap);
    int saw_search_surface = 0;
    for (int t = 1; t <= 30000; t++) {
        sim_tick_all();
        if (t % 1000 == 0) {
            int surf = 0, under = 0;
            for (int i = 0; i < ant_count; i++) {
                if (!a[i].alive || a[i].caste == CASTE_QUEEN) continue;
                int idx = (a[i].y8 >> 3) * GRID_W + (a[i].x8 >> 3);
                if (a[i].layer == 1) { under++; CHECK(under_tiles[idx] != U_ROCK, "t=%d ant %d underground on rock", t, i); }
                else { surf++; CHECK(terrain[idx] != 2, "t=%d ant %d on surface stone", t, i);
                       if (a[i].state == ST_SEARCH) saw_search_surface = 1; }
            }
            CHECK(surf > 0 && under > 0, "t=%d: surface=%d underground=%d", t, surf, under);
        }
    }
    CHECK(saw_search_surface, "no surface SEARCH ant ever sampled");
    check_ant_invariants("layers");
    check_guards("layers");
    printf("ok layers: queen+workers underground, soldiers/foragers on surface, both layers populated\n");
}

static void test_simulation_1m(void)
{
    fill_guards();
    rng_seed(0x00C0FFEEu);
    gen_world();
    init_colony();
    CHECK(ant_count == INIT_ANTS && ant_alive == INIT_ANTS, "ant_count=%d alive=%d", ant_count, ant_alive);
    check_guards("sim init");
    check_ant_invariants("sim init");
    check_fields("sim init");

    long prev_total = food_stored + food_spent + food_eaten + food_spoiled + count_food_total() + carried_total();
    const int TICKS = 1000000;
    int peak_alive = 0;
    for (int t = 1; t <= TICKS; t++) {
        sim_tick_all();
        if (ant_alive > peak_alive) peak_alive = ant_alive;
        if ((t % 1000) == 0) {
            check_guards("sim tick");
            check_ant_invariants("sim tick");
            if ((t % 10000) == 0) check_fields("sim tick");
            long total = food_stored + food_spent + food_eaten + food_spoiled + count_food_total() + carried_total();
            CHECK(total >= prev_total,
                  "food conservation decreased at tick %d: %ld -> %ld", t, prev_total, total);
            prev_total = total;
            CHECK(deliveries == food_stored + food_spent + food_eaten + nurse_transit,
                  "deliveries (%d) != stored (%d) + spent (%d) + eaten (%d) + in transit (%d) at tick %d",
                  deliveries, food_stored, food_spent, food_eaten, nurse_transit, t);
            CHECK(food_spent >= (ants_born - free_larvae) * LARVA_NEED,
                  "spent (%d) < food needed by the %d births (free %d) at tick %d",
                  food_spent, ants_born, free_larvae, t);
            CHECK(ant_alive >= 1, "colony extinct at tick %d", t);
        }
    }
    CHECK(deliveries > 100, "too few deliveries after 1M ticks: %d", deliveries);
    CHECK(ants_born > 0, "no new ants after 1M ticks");
    CHECK(ant_count <= MAX_ANTS, "ant_count=%d", ant_count);
    CHECK(ant_alive >= 40, "colony nearly extinct: %d alive", ant_alive);
    {   /* crowding: a big colony must spread out, not pile up on a few tiles */
        static int occ_t[GRID_CELLS];
        struct ant *aa = (struct ant *)ants;
        int n = 0, in10 = 0, mx = 0;
        for (int i = 0; i < ant_count; i++) if (aa[i].alive && aa[i].caste != CASTE_QUEEN) {
            occ_t[(aa[i].y8 >> 3) * GRID_W + (aa[i].x8 >> 3)]++; n++;
        }
        for (int k = 0; k < GRID_CELLS; k++) { if (occ_t[k] >= 10) in10 += occ_t[k]; if (occ_t[k] > mx) mx = occ_t[k]; }
        CHECK(n > 0 && in10 * 100 < n * 15, "%d of %d ants stand on tiles holding 10 or more (max %d on one tile)", in10, n, mx);
        printf("   crowding: %.1f%% of %d ants on tiles holding >= 10 (max %d)\n", 100.0 * in10 / n, n, mx);
    }
    CHECK(carved_tiles > 100 && dug_total > 10, "the nest never grew: %d dug tiles", dug_total);
    CHECK(carved_connected() == 0, "dug tiles disconnected after 1M ticks");
    CHECK(peak_alive > 250, "population never exceeded the old cap of 250 (peak %d)", peak_alive);
    CHECK(peak_alive < MAX_ANTS, "population hit the technical bound (%d)", peak_alive);
    CHECK(ant_deaths > 0, "nobody ever died");
    CHECK(sim_ticks >= TICKS, "sim_ticks did not advance: %d", sim_ticks);
    int st[4] = {0};
    struct ant *a = (struct ant *)ants;
    for (int i = 0; i < ant_count; i++) st[a[i].state]++;
    colony_census();
    printf("   nest: %d storage tiles (capacity %d), %d room tiles, %d tiles dug, housing %d\n", storage_tiles, store_cap, room_tiles, dug_total, housing_cap);
    printf("ok sim_1m (%d days): peak=%d alive=%d (w%d s%d q%d) brood=%d free_eggs=%d stored=%d eaten=%d fed_larvae=%d deliveries=%d deaths=%d (starved %d) births=%d health=%d%%\n",
           sim_ticks >> 10, peak_alive, ant_alive, census_w, census_s, census_q, brood_total, free_larvae, food_stored, food_eaten, food_spent,
           deliveries, ant_deaths, ant_starved, ants_born, census_health);
    (void)st;
}

int main(void)
{
    printf("== Vitsika headless test suite ==\n");
    test_world_gen();
    test_spawn_food_cluster();
    test_env_tick();
    test_calendar();
    test_food_types();
    test_pheromones();
    test_iso_camera();
    test_diffusion_symmetry();
    test_climate_and_flows();
    test_weather_rot();
    test_digging();
    test_food_drop();
    test_lifecycle();
    test_recruitment();
    test_foraging_speed();
    test_movement_rules();
    test_layers();
    test_simulation_1m();
    if (failures) {
        printf("FAILED: %d failure(s)\n", failures);
        return 1;
    }
    printf("ALL TESTS PASSED\n");
    return 0;
}
