#include "SDLBridge.h"
/* The process-wide SDL_GPU lock (ruling GA-T). Compiled only under the `SDL` trait. */
#ifdef METALUI_SDL
#include <SDL3/SDL.h>
#include <string.h>

/* Why it exists: on Windows every SDL_GPU device on the WARP adapter shares one ID3D12Device and one shader JIT cache,
   and WARP compiles a compute pipeline lazily inside ExecuteCommandLists. Two devices creating, submitting and
   destroying at once crashed it (record 458). The lock is therefore taken only for a `direct3d12` device (or any
   device while a test forces it), and then only while two such devices are live; a process with one pays two atomic
   operations per region and takes no lock.

   Regions are leaves: a region is one bare SDL call (never a fence wait, never another region), so a plain mutex is
   enough and the lock order is: this lock, then a device's own lock, then SDL's `submitLock`.

   The single-device fast path is a Dekker handshake with the creator. An enterer adds to `inflight`, then reads
   `creating` and `live`; a creator adds to `creating`, then waits for `inflight` to drain. SDL's atomics are full
   barriers, so one of the two always sees the other. */

static SDL_AtomicInt live;       /* applicable (direct3d12 or forced) devices registered */
static SDL_AtomicInt creating;   /* device creations and destructions in progress (they hold `mutex`) */
static SDL_AtomicInt inflight;   /* regions running on the fast path, holding no lock */
static void *mutex_pointer;

/* Test seam (ruling GA-T): off in production. */
static SDL_AtomicInt testing_on, testing_force, testing_dwell_ms, testing_inside, testing_max;
static SDL_AtomicInt testing_counts[MUI_GPU_REGION_COUNT][2];

enum { TOKEN_NONE = 0, TOKEN_FAST = 1, TOKEN_LOCKED = 2, TOKEN_TRACKED = 4 };

static SDL_Mutex *the_mutex(void) {
    SDL_Mutex *m = SDL_GetAtomicPointer(&mutex_pointer);
    if (m) return m;
    SDL_Mutex *fresh = SDL_CreateMutex();
    if (!fresh) return NULL;
    if (SDL_CompareAndSwapAtomicPointer(&mutex_pointer, NULL, fresh)) return fresh;
    SDL_DestroyMutex(fresh);
    return SDL_GetAtomicPointer(&mutex_pointer);
}

static bool applies(void *device) {
    if (SDL_GetAtomicInt(&testing_force)) return true;
    const char *driver = SDL_GetGPUDeviceDriver((SDL_GPUDevice *)device);
    return driver && !strcmp(driver, "direct3d12");
}

static int track(int32_t kind, int mode) {
    if (!SDL_GetAtomicInt(&testing_on)) return 0;
    SDL_AddAtomicInt(&testing_counts[kind][mode == TOKEN_LOCKED], 1);
    if (mode != TOKEN_LOCKED) return 0;
    int now = SDL_AddAtomicInt(&testing_inside, 1) + 1;
    int seen = SDL_GetAtomicInt(&testing_max);
    while (now > seen && !SDL_CompareAndSwapAtomicInt(&testing_max, seen, now)) seen = SDL_GetAtomicInt(&testing_max);
    int dwell = SDL_GetAtomicInt(&testing_dwell_ms);
    if (dwell > 0) SDL_Delay((Uint32)dwell);
    return TOKEN_TRACKED;
}

static void lock_mutex(void) {
    SDL_Mutex *m = the_mutex();
    if (m) SDL_LockMutex(m);
}

static void drain(void) {
    while (SDL_GetAtomicInt(&inflight) > 0) SDL_Delay(1);
}

int32_t mui_gpu_enter(void *device, int32_t kind) {
    if (SDL_GetAtomicInt(&live) == 0 || !applies(device)) return TOKEN_NONE;
    if (SDL_GetAtomicInt(&live) <= 1 && SDL_GetAtomicInt(&creating) == 0) {
        SDL_AddAtomicInt(&inflight, 1);
        if (SDL_GetAtomicInt(&live) <= 1 && SDL_GetAtomicInt(&creating) == 0) {
            track(kind, TOKEN_FAST);
            return TOKEN_FAST;
        }
        SDL_AddAtomicInt(&inflight, -1);
    }
    lock_mutex();
    return TOKEN_LOCKED | track(kind, TOKEN_LOCKED);
}

void mui_gpu_exit(int32_t token) {
    if (token & TOKEN_TRACKED) SDL_AddAtomicInt(&testing_inside, -1);
    if (token & TOKEN_FAST) SDL_AddAtomicInt(&inflight, -1);
    else if (token & TOKEN_LOCKED) SDL_UnlockMutex(the_mutex());
}

int32_t mui_gpu_device_make_begin(void) {
    lock_mutex();
    SDL_AddAtomicInt(&creating, 1);
    drain();
    return track(MUI_GPU_REGION_DEVICE_MAKE, TOKEN_LOCKED);
}

void mui_gpu_device_make_end(void *device, int32_t token) {
    if (device && applies(device)) SDL_AddAtomicInt(&live, 1);
    SDL_AddAtomicInt(&creating, -1);
    if (token & TOKEN_TRACKED) SDL_AddAtomicInt(&testing_inside, -1);
    SDL_UnlockMutex(the_mutex());
}

int32_t mui_gpu_device_destroy_begin(void *device) {
    bool applicable = applies(device);
    lock_mutex();
    SDL_AddAtomicInt(&creating, 1);
    drain();
    return (applicable ? 1 : 0) | (track(MUI_GPU_REGION_DEVICE_DESTROY, TOKEN_LOCKED) << 8);
}

void mui_gpu_device_destroy_end(int32_t token) {
    if (token & 1) SDL_AddAtomicInt(&live, -1);
    SDL_AddAtomicInt(&creating, -1);
    if ((token >> 8) & TOKEN_TRACKED) SDL_AddAtomicInt(&testing_inside, -1);
    SDL_UnlockMutex(the_mutex());
}

void mui_gpu_testing_begin(bool force_all, int32_t dwell_ms) {
    SDL_SetAtomicInt(&testing_force, force_all);
    SDL_SetAtomicInt(&testing_dwell_ms, dwell_ms);
    SDL_SetAtomicInt(&testing_inside, 0);
    SDL_SetAtomicInt(&testing_max, 0);
    for (int k = 0; k < MUI_GPU_REGION_COUNT; k++) { SDL_SetAtomicInt(&testing_counts[k][0], 0); SDL_SetAtomicInt(&testing_counts[k][1], 0); }
    SDL_SetAtomicInt(&testing_on, 1);
}

void mui_gpu_testing_end(void) {
    SDL_SetAtomicInt(&testing_on, 0);
    SDL_SetAtomicInt(&testing_force, 0);
    SDL_SetAtomicInt(&testing_dwell_ms, 0);
}

int32_t mui_gpu_testing_max_inside(void) { return SDL_GetAtomicInt(&testing_max); }
int32_t mui_gpu_testing_count(int32_t kind, bool locked) { return SDL_GetAtomicInt(&testing_counts[kind][locked ? 1 : 0]); }
int32_t mui_gpu_testing_live(void) { return SDL_GetAtomicInt(&live); }
#endif
