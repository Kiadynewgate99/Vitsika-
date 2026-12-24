# Vitsika / FORMIC — x86-64 NASM + SDL2
NASM      ?= nasm
NASMFLAGS ?= -f elf64 -I include -I .
CC        ?= gcc
CFLAGS    ?= -O2 -Wall -Wextra -std=c11
LDFLAGS   ?= -no-pie

.DEFAULT_GOAL := all

SDL_CFLAGS ?= $(shell pkg-config --cflags sdl2 2>/dev/null)
SDL_LIBS   ?= $(shell pkg-config --libs sdl2 2>/dev/null || echo -lSDL2)

ENGINE_OBJS := engine/random.o engine/weather.o engine/pheromone.o engine/environment.o engine/colony.o engine/food.o engine/ant.o
RENDER_OBJS := rendering/isometric.o rendering/camera.o rendering/render.o rendering/hud.o rendering/sprites.o
ENGINE_ALL  := $(ENGINE_OBJS) rendering/isometric.o rendering/camera.o
VITSIKA_OBJS := main.o $(ENGINE_ALL) rendering/render.o rendering/hud.o rendering/sprites.o
TEST_OBJS    := main_test.o tests/wrappers.o $(ENGINE_ALL)

# Generated assets are committed: do NOT depend on tools/gen_*.py here, or a
# fresh clone (scripts checked out after the .inc files) would try to regenerate
# them and require numpy/Pillow/scipy just to build. Regenerate manually with
# `python3 tools/gen_<x>.py` (or `make -B assets/<x>.inc`) after editing a generator.
assets/ants.inc: assets/ant_atlas.png
	python3 tools/gen_ants.py

assets/decor.inc:
	python3 tools/gen_decor.py

assets/terrain.inc:
	python3 tools/gen_terrain.py

assets/assets.inc:
	python3 tools/gen_assets.py

# headless screenshot of the HUD (no SDL window): ./tools/shot out.ppm
tools/shot: tools/shot.c main_test.o tests/wrappers.o $(ENGINE_ALL) rendering/render.o rendering/hud.o rendering/sprites.o
	$(CC) $(CFLAGS) -fno-pie -no-pie -o $@ $^

.PHONY: all test run clean shot

all: vitsika

vitsika: $(VITSIKA_OBJS)
	$(CC) $(LDFLAGS) -o $@ $^ $(SDL_LIBS)

%.o: %.asm include/constants.inc include/structures.inc include/macros.inc assets/assets.inc assets/ants.inc assets/decor.inc assets/terrain.inc
	$(NASM) $(NASMFLAGS) -o $@ $<

main_test.o: main.asm include/constants.inc include/structures.inc include/macros.inc assets/assets.inc assets/ants.inc assets/decor.inc assets/terrain.inc include/constants.inc include/structures.inc include/macros.inc
	$(NASM) $(NASMFLAGS) -DHEADLESS_TEST -o $@ main.asm

tests/test_headless: LDLIBS += -lm
tests/test_headless: tests/headless.c $(TEST_OBJS)
	$(CC) $(CFLAGS) -fno-pie -no-pie -o $@ tests/headless.c $(TEST_OBJS) -lm

tests/ui_check: tests/ui_check.c main_test.o tests/wrappers.o $(ENGINE_ALL) rendering/isometric.o rendering/camera.o rendering/render.o rendering/hud.o rendering/sprites.o
	$(CC) $(CFLAGS) -Wno-unused-parameter -fno-pie -no-pie -o $@ $^

test: tests/test_headless tests/ui_check
	python3 tests/check_rig.py
	./tests/test_headless
	./tests/ui_check

run: vitsika
	./vitsika

clean:
	rm -f vitsika main.o main_test.o tests/test_headless tests/ui_check tests/wrappers.o
	rm -f engine/*.o rendering/*.o tools/shot
