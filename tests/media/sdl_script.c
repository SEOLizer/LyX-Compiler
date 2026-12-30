/* Test only, loaded with LD_PRELOAD into examples/media_player: feeds scripted
 * input and saves what is presented.
 *   SDL_SCRIPT="ms key CODE;ms down X Y;ms dbl X Y;ms up X Y;ms move X Y;ms quit"
 *   SDL_DUMP=file   RGBA pixels of the last presented picture
 *   SDL_TIMES=file  tick in ms of every presented picture, one per line
 *   SDL_CURSOR=file every SDL_ShowCursor argument, one per line
 * Coordinates are picture pixels. Offsets follow SDL2's event structs. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

uint64_t SDL_GetTicks64(void);
int SDL_GetRendererOutputSize(void *r, int *w, int *h);
int SDL_RenderReadPixels(void *r, const void *rect, uint32_t fmt, void *px, int pitch);

static void put(void *ev, int off, int32_t v) { memcpy((char *)ev + off, &v, 4); }

int SDL_PollEvent(void *ev) {
    static const char *next;
    static uint64_t t0;
    static int init;
    if (!init) { init = 1; next = getenv("SDL_SCRIPT"); t0 = SDL_GetTicks64(); }
    if (!getenv("SDL_SCRIPT")) {       /* only timing: the window still needs its events */
        static int (*real)(void *);
        if (!real) real = (int (*)(void *))dlsym(RTLD_NEXT, "SDL_PollEvent");
        return real(ev);
    }
    if (!next || !*next) return 0;
    unsigned ms; char what[8]; int a = 0, b = 0;
    if (sscanf(next, "%u %7s %d %d", &ms, what, &a, &b) < 2) return 0;
    if (SDL_GetTicks64() - t0 < ms) return 0;
    next = strchr(next, ';');
    if (next) next++;
    memset(ev, 0, 56);
    if (!strcmp(what, "quit")) { put(ev, 0, 0x100); return 1; }
    if (!strcmp(what, "key")) { put(ev, 0, 0x300); put(ev, 20, a); return 1; }
    put(ev, 0, !strcmp(what, "down") || !strcmp(what, "dbl") ? 0x401 : !strcmp(what, "up") ? 0x402 : 0x400);
    if (strcmp(what, "move")) { ((uint8_t *)ev)[16] = 1; ((uint8_t *)ev)[18] = !strcmp(what, "dbl") ? 2 : 1; }  /* button, clicks */
    put(ev, 20, a);
    put(ev, 24, b);
    return 1;
}

int SDL_ShowCursor(int toggle) {
    static int (*real)(int);
    if (!real) real = (int (*)(int))dlsym(RTLD_NEXT, "SDL_ShowCursor");
    const char *path = getenv("SDL_CURSOR");
    FILE *f = path ? fopen(path, "a") : NULL;
    if (f) { fprintf(f, "%d\n", toggle); fclose(f); }
    return real(toggle);
}

void SDL_RenderPresent(void *r) {
    static void (*real)(void *);
    if (!real) real = (void (*)(void *))dlsym(RTLD_NEXT, "SDL_RenderPresent");
    const char *path = getenv("SDL_DUMP");
    int w = 0, h = 0;
    if (path && SDL_GetRendererOutputSize(r, &w, &h) == 0 && w > 0 && h > 0) {
        void *px = malloc((size_t)w * h * 4);
        FILE *f = fopen(path, "wb");
        if (px && f && SDL_RenderReadPixels(r, NULL, 376840196u, px, w * 4) == 0) fwrite(px, 4, (size_t)w * h, f);
        if (f) fclose(f);
        free(px);
    }
    real(r);
    static FILE *times;
    if (!times && getenv("SDL_TIMES")) times = fopen(getenv("SDL_TIMES"), "w");
    if (times) { fprintf(times, "%llu\n", (unsigned long long)SDL_GetTicks64()); fflush(times); }  /* Lyx exits without atexit */
}
