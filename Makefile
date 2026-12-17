# Vitsika / FORMIC — x86-64 NASM + SDL2
NASM      ?= nasm
NASMFLAGS ?= -f elf64 -I include
CC        ?= gcc
CFLAGS    ?= -O2 -Wall -Wextra -std=c11
LDFLAGS   ?= -no-pie

SDL_CFLAGS ?= $(shell pkg-config --cflags sdl2 2>/dev/null)
SDL_LIBS   ?= $(shell pkg-config --libs sdl2 2>/dev/null || echo -lSDL2)

ENGINE_OBJS := engine/random.o engine/pheromone.o engine/environment.o engine/ant.o
RENDER_OBJS := rendering/isometric.o rendering/camera.o rendering/render.o
ENGINE_ALL  := $(ENGINE_OBJS) rendering/isometric.o rendering/camera.o
VITSIKA_OBJS := main.o $(ENGINE_ALL) rendering/render.o
TEST_OBJS    := main_test.o tests/wrappers.o $(ENGINE_ALL)

.PHONY: all test run clean

all: vitsika

vitsika: $(VITSIKA_OBJS)
	$(CC) $(LDFLAGS) -o $@ $^ $(SDL_LIBS)

%.o: %.asm include/constants.inc include/structures.inc include/macros.inc
	$(NASM) $(NASMFLAGS) -o $@ $<

main_test.o: main.asm include/constants.inc include/structures.inc include/macros.inc
	$(NASM) $(NASMFLAGS) -DHEADLESS_TEST -o $@ main.asm

tests/test_headless: tests/headless.c $(TEST_OBJS)
	$(CC) $(CFLAGS) -fno-pie -no-pie -o $@ tests/headless.c $(TEST_OBJS)

test: tests/test_headless
	./tests/test_headless

run: vitsika
	./vitsika

clean:
	rm -f vitsika main.o main_test.o tests/test_headless tests/wrappers.o
	rm -f engine/*.o rendering/*.o
