/* Headless screenshot: run N ticks, compose one frame, write a PPM.
 * usage: tools/shot out.ppm [ticks] [under] [phero] [stats] [paused]
 * SDL is not needed: the SDL entry points are stubbed out below. */
#include <stdio.h>
#include <stdlib.h>
extern void rng_seed(unsigned); extern void gen_world(void); extern void init_colony(void);
extern void sim_tick_all(void); extern void cam_center_nest(void); extern void render_compose(void);
extern unsigned int screen_buf[]; extern int ui_show_under, ui_show_phero, ui_show_stats, ui_show_panel,
    ui_paused, ui_speed, ui_world_dirty, ui_mouse_x, ui_mouse_y, ui_fps;
int SDL_Init(unsigned f){(void)f;return 0;} void SDL_Quit(void){}
void *SDL_CreateWindow(){return 0;} void SDL_DestroyWindow(void*w){(void)w;}
void *SDL_CreateRenderer(){return 0;} void SDL_DestroyRenderer(void*r){(void)r;}
void *SDL_CreateTexture(){return 0;} void SDL_DestroyTexture(void*t){(void)t;}
int SDL_UpdateTexture(){return 0;} int SDL_RenderClear(){return 0;} int SDL_RenderCopy(){return 0;} void SDL_RenderPresent(){}
int main(int argc, char **argv) {
    int ticks = argc > 2 ? atoi(argv[2]) : 20000;
    ui_show_under = argc > 3 ? atoi(argv[3]) : 0; ui_show_phero = argc > 4 ? atoi(argv[4]) : 0;
    ui_show_stats = argc > 5 ? atoi(argv[5]) : 0; ui_paused = argc > 6 ? atoi(argv[6]) : 0;
    ui_show_panel = 1; ui_speed = 2; ui_fps = 60; ui_mouse_x = argc > 7 ? atoi(argv[7]) : -1; ui_mouse_y = argc > 8 ? atoi(argv[8]) : -1;
    rng_seed(0x00C0FFEE); gen_world(); init_colony(); cam_center_nest(); ui_world_dirty = 1;
    for (int t = 0; t < ticks; t++) sim_tick_all();
    render_compose();
    FILE *f = fopen(argv[1], "wb"); fprintf(f, "P6\n1280 720\n255\n");
    for (int i = 0; i < 1280 * 720; i++) { unsigned p = screen_buf[i]; fputc(p & 255, f); fputc((p >> 8) & 255, f); fputc((p >> 16) & 255, f); }
    fclose(f); return 0;
}
