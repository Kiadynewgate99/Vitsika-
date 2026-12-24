/* UI checks without a window: tile picking, HUD hit zones, the feeding cursor.
 * SDL entry points are stubbed; the software renderer draws into screen_buf. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define GRID_W 40
#define GRID_H 40
extern unsigned int screen_buf[];
extern unsigned char hmap[];
extern int cam_x, cam_y, ui_world_dirty, ui_show_panel, ui_show_stats, ui_feed_mode, ui_mouse_x, ui_mouse_y, ui_show_under;
extern int drop_total, drop_active;
extern int rain_level;
extern void rng_seed(unsigned); extern void gen_world(void); extern void init_colony(void); extern void sim_tick_all(void);
extern void cam_center_nest(void); extern void cam_focus(int tex_x, int tex_y); extern int minimap_focus(int x, int y);
extern void render_compose(void);
extern int pick_tile(int x, int y); extern int hud_blocks(int x, int y); extern int food_drop(int idx);
int SDL_Init(unsigned f){(void)f;return 0;} void SDL_Quit(void){} void *SDL_CreateWindow(){return 0;} void SDL_DestroyWindow(void*w){(void)w;}
void *SDL_CreateRenderer(){return 0;} void SDL_DestroyRenderer(void*r){(void)r;} void *SDL_CreateTexture(){return 0;} void SDL_DestroyTexture(void*t){(void)t;}
int SDL_UpdateTexture(){return 0;} int SDL_RenderClear(){return 0;} int SDL_RenderCopy(){return 0;} void SDL_RenderPresent(){}
static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL ui_check.c:%d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)
int main(void)
{
    rng_seed(0xC0FFEE); gen_world(); init_colony(); cam_center_nest(); ui_world_dirty = 1; ui_show_panel = 1; ui_show_stats = 0;
    ui_mouse_x = ui_mouse_y = -1; ui_feed_mode = 0;
    render_compose();                                   /* builds hmap */

    int total = 0, exact = 0;
    for (int ty = 0; ty < GRID_H; ty++) for (int tx = 0; tx < GRID_W; tx++) {
        int sx = (tx - ty) * 32 + 40 * 32 - cam_x;
        int sy = (tx + ty) * 16 + 48 + 16 - hmap[ty * GRID_W + tx] - cam_y;
        if (sx < 40 || sx > 1240 || sy < 70 || sy > 620 || hud_blocks(sx, sy)) continue;
        if (hmap[ty * GRID_W + tx] != 24) continue;     /* open ground: nothing can hide it (pits are hidden by design) */
        total++;
        if (pick_tile(sx, sy) == ty * GRID_W + tx) exact++;
    }
    CHECK(total > 150 && exact * 100 >= total * 99, "tile picking: %d of %d tile centres picked back exactly", exact, total);
    CHECK(pick_tile(-500, -500) == -1, "a point far outside the world must pick nothing");
    CHECK(hud_blocks(100, 100) == 1 && hud_blocks(640, 660) == 1 && hud_blocks(1200, 600) == 1 && hud_blocks(640, 20) == 1, "HUD zones");
    CHECK(hud_blocks(700, 300) == 0 && hud_blocks(1000, 300) == 0, "world area must not be blocked");

    /* what a click does: pick the tile, drop a pile */
    int idx = pick_tile(900, 330);
    CHECK(idx >= 0, "no tile at (900,330)");
    int units = food_drop(idx);
    CHECK(units > 0 && drop_total == units && drop_active == 1, "click-drop placed %d units", units);

    /* the feeding cursor draws something only while the tool is active over the map */
    static unsigned int a[1280 * 720];
    ui_mouse_x = 700; ui_mouse_y = 330; ui_feed_mode = 0; render_compose(); memcpy(a, screen_buf, sizeof a);
    ui_feed_mode = 1; render_compose();
    int diff = 0; for (int i = 0; i < 1280 * 720; i++) diff += a[i] != screen_buf[i];
    CHECK(diff > 600, "feeding cursor not drawn (%d pixels changed)", diff);
    ui_mouse_x = 100; ui_mouse_y = 100; render_compose(); memcpy(a, screen_buf, sizeof a);
    ui_feed_mode = 0; render_compose();
    int diff2 = 0;                                  /* the world area only: the tool button itself changes the HUD */
    for (int y = 60; y < 530; y++) for (int x = 470; x < 1130; x++) diff2 += a[y * 1280 + x] != screen_buf[y * 1280 + x];
    CHECK(diff2 < 100, "the cursor must not draw over the HUD (%d pixels)", diff2);

    /* rain overlay: drawn on the surface view, and only there */
    ui_feed_mode = 0; ui_mouse_x = ui_mouse_y = -1; rain_level = 0; render_compose(); memcpy(a, screen_buf, sizeof a);
    rain_level = 3; render_compose();
    int raindiff = 0;
    for (int y = 60; y < 530; y++) for (int x = 470; x < 1130; x++) raindiff += a[y * 1280 + x] != screen_buf[y * 1280 + x];
    CHECK(raindiff > 200, "rain not drawn on the surface view (%d px)", raindiff);
    rain_level = 0;

    /* free camera: focus clamps, minimap click recentres, outside misses */
    cam_focus(0, 0);
    CHECK(cam_x == -320 && cam_y == -160, "cam_focus clamps low: (%d,%d)", cam_x, cam_y);
    cam_focus(100000, 100000);
    CHECK(cam_x == 1600 && cam_y == 808, "cam_focus clamps high: (%d,%d)", cam_x, cam_y);
    CHECK(minimap_focus(10, 10) == 0, "minimap hit outside the panel");
    CHECK(minimap_focus(640, 300) == 0, "world click must not count as minimap");
    int hit = minimap_focus(1138 + 67, 582 + 36);
    CHECK(hit == 1 && cam_x >= -320 && cam_x <= 1600 && cam_y >= -160 && cam_y <= 808,
          "minimap click recentres: hit=%d cam=(%d,%d)", hit, cam_x, cam_y);
    cam_center_nest();
    if (failures) { printf("FAILED: %d ui failure(s)\n", failures); return 1; }
    printf("ok ui: %d/%d tile centres picked exactly, HUD zones, click-drop (%d units), feeding cursor (%d px)\n", exact, total, units, diff);
    return 0;
}
