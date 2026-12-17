/* FORMIC / Vitsika — headless test harness
 * Links against the NASM engine objects (and a data-only build of main.asm).
 * Verifies the world generator, food spawning, environment tick, pheromone
 * fields, isometric conversions, the camera and 1,000,000 simulation ticks
 * with invariant + canary checks.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

#define GRID_W 40
#define GRID_H 40
#define GRID_CELLS (GRID_W * GRID_H)
#define MAX_ANTS 250
#define INIT_ANTS 120
#define MAX_AGE 30000
#define PHERO_MAX 65535
#define ISO_OX (GRID_H * 32)
#define ISO_OY 16
#define ISO_TEX_W ((GRID_W + GRID_H) * 32)
#define ISO_TEX_H ((GRID_W + GRID_H) * 16 + 32)
#define VIEW_W 960
#define VIEW_H 672

#define T_GRASS 0
#define T_NEST 4
#define U_ROCK 0
#define U_TUNNEL 1
#define U_QUEEN 2
#define U_BROOD 3
#define U_STORAGE 4

#define ST_SEARCH 0
#define ST_COLLECT 1
#define ST_RETURN 2
#define ST_UNLOAD 3
#define ENERGY_MAX 900
#define REPRO_COST 24

/* globals defined in main.asm */
extern unsigned char ants[];
extern int ant_count;
extern unsigned char terrain[GRID_CELLS];
extern unsigned char food_qty[GRID_CELLS];
extern unsigned char under_tiles[GRID_CELLS];
extern unsigned short phero_food[GRID_CELLS];
extern unsigned short phero_nest[GRID_CELLS];
extern unsigned int rng_state;
extern int nest_tx, nest_ty;
extern int food_stored, deliveries, ant_deaths, food_spent, ants_born, sim_ticks;
extern int cam_x, cam_y;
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

/* test wrappers (tests/wrappers.asm) */
extern void wrap_iso_tile_center(int tx, int ty, int *sx, int *sy);
extern void wrap_iso_fixed_to_screen(int x8, int y8, int *sx, int *sy);
extern void wrap_screen_to_tile(int px, int py, int *tx, int *ty);

struct ant {
    int id, x8, y8, dir, state, energy, carrying;
    int age, alive, dist, timer, pad;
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
    for (int i = 0; i < ant_count; i++) {
        if (!a[i].alive) continue;
        CHECK(a[i].x8 >= 0 && a[i].x8 < GRID_W * 8 && a[i].y8 >= 0 && a[i].y8 < GRID_H * 8,
              "%s: ant %d position x8=%d y8=%d", where, i, a[i].x8, a[i].y8);
        CHECK(a[i].dir >= 0 && a[i].dir <= 7,
              "%s: ant %d dir=%d", where, i, a[i].dir);
        CHECK(a[i].state >= ST_SEARCH && a[i].state <= ST_UNLOAD,
              "%s: ant %d state=%d", where, i, a[i].state);
        CHECK(a[i].carrying == 0 || a[i].carrying == 1,
              "%s: ant %d carrying=%d", where, i, a[i].carrying);
        CHECK(a[i].age >= 0 && a[i].age <= MAX_AGE,
              "%s: ant %d age=%d", where, i, a[i].age);
        CHECK(a[i].energy <= ENERGY_MAX,
              "%s: ant %d energy=%d", where, i, a[i].energy);
        if (a[i].x8 >= 0 && a[i].x8 < GRID_W * 8 &&
            a[i].y8 >= 0 && a[i].y8 < GRID_H * 8) {
            int tx = a[i].x8 >> 3, ty = a[i].y8 >> 3;
            int idx = ty * GRID_W + tx;
            CHECK(terrain[idx] != 2 /* T_STONE */,
                  "%s: ant %d stands on stone tile (%d,%d)", where, i, tx, ty);
        }
    }
}

static void check_fields(const char *where)
{
    for (int i = 0; i < GRID_CELLS; i++) {
        CHECK(terrain[i] <= T_NEST, "%s: terrain[%d]=%d", where, i, terrain[i]);
        CHECK(under_tiles[i] <= U_STORAGE, "%s: under_tiles[%d]=%d", where, i, under_tiles[i]);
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
    sim_ticks = 8;               /* diffusion tick */
    phero_deposit_food(820, 30000);
    phero_deposit_nest(820, 30000);
    phero_tick();
    int neighbor = 819;
    CHECK(phero_food[neighbor] > 0, "food pheromone did not diffuse");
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

static void test_simulation_1m(void)
{
    fill_guards();
    rng_seed(0x00C0FFEEu);
    gen_world();
    init_colony();
    CHECK(ant_count == INIT_ANTS, "ant_count=%d", ant_count);
    check_guards("sim init");
    check_ant_invariants("sim init");
    check_fields("sim init");

    long prev_total = food_stored + food_spent + count_food_total() + carried_total();
    const int TICKS = 1000000;
    for (int t = 1; t <= TICKS; t++) {
        sim_tick_all();
        if ((t % 1000) == 0) {
            check_guards("sim tick");
            check_ant_invariants("sim tick");
            if ((t % 10000) == 0) check_fields("sim tick");
            long total = food_stored + food_spent + count_food_total() + carried_total();
            CHECK(total >= prev_total,
                  "food conservation decreased at tick %d: %ld -> %ld", t, prev_total, total);
            prev_total = total;
            CHECK(deliveries == food_stored + food_spent,
                  "deliveries (%d) != stored (%d) + spent (%d) at tick %d",
                  deliveries, food_stored, food_spent, t);
            CHECK(food_spent == ants_born * REPRO_COST,
                  "spent (%d) != births (%d) * cost at tick %d",
                  food_spent, ants_born, t);
        }
    }
    CHECK(deliveries > 100, "too few deliveries after 1M ticks: %d", deliveries);
    CHECK(ants_born > 0, "no new ants after 1M ticks");
    CHECK(food_spent == ants_born * REPRO_COST,
          "food_spent=%d ants_born=%d", food_spent, ants_born);
    CHECK(ant_count > INIT_ANTS && ant_count <= MAX_ANTS,
          "colony growth out of range: ant_count=%d", ant_count);
    CHECK(sim_ticks >= TICKS, "sim_ticks did not advance: %d", sim_ticks);
    int st[4] = {0};
    struct ant *a = (struct ant *)ants;
    for (int i = 0; i < ant_count; i++) st[a[i].state]++;
    printf("ok sim_1m: stored=%d deliveries=%d deaths=%d births=%d spent=%d food=%d states=%d/%d/%d/%d\n",
           food_stored, deliveries, ant_deaths, ants_born, food_spent,
           count_food_total(), st[0], st[1], st[2], st[3]);
}

int main(void)
{
    printf("== Vitsika headless test suite ==\n");
    test_world_gen();
    test_spawn_food_cluster();
    test_env_tick();
    test_pheromones();
    test_iso_camera();
    test_simulation_1m();
    if (failures) {
        printf("FAILED: %d failure(s)\n", failures);
        return 1;
    }
    printf("ALL TESTS PASSED\n");
    return 0;
}
