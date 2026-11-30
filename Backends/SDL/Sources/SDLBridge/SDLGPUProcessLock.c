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

/* A lock domain: the real one covers every `direct3d12` device; the test one covers only the devices a test made while
   `mui_gpu_testing_force_next_make` was set on its thread, so a test's counters and its lock see no other suite's
   devices (ruling GA-T). */
typedef struct {
    SDL_AtomicInt live;       /* devices registered in the domain */
    SDL_AtomicInt creating;   /* makes and destroys in progress (they hold the mutex) */
    SDL_AtomicInt inflight;   /* regions running on the fast path, holding no lock */
    void *mutex_pointer;
} Domain;

static Domain real_domain, test_domain;
enum { FORCED_SLOTS = 32 };
static void *forced[FORCED_SLOTS];         /* test-domain devices, atomic slots */
static SDL_AtomicInt forced_count;
static _Thread_local bool force_next_make;

/* Test seam (ruling GA-T): off in production. */
static SDL_AtomicInt testing_dwell_ms, testing_inside, testing_max;
static SDL_AtomicInt testing_counts[MUI_GPU_REGION_COUNT][2];

enum { TOKEN_NONE = 0, TOKEN_FAST = 1, TOKEN_LOCKED = 2, TOKEN_TRACKED = 4, TOKEN_TEST = 8 };

static SDL_Mutex *the_mutex(Domain *d) {
    SDL_Mutex *m = SDL_GetAtomicPointer(&d->mutex_pointer);
    if (m) return m;
    SDL_Mutex *fresh = SDL_CreateMutex();
    if (!fresh) return NULL;
    if (SDL_CompareAndSwapAtomicPointer(&d->mutex_pointer, NULL, fresh)) return fresh;
    SDL_DestroyMutex(fresh);
    return SDL_GetAtomicPointer(&d->mutex_pointer);
}

static bool is_forced(void *device) {
    if (SDL_GetAtomicInt(&forced_count) == 0) return false;
    for (int i = 0; i < FORCED_SLOTS; i++) if (SDL_GetAtomicPointer(&forced[i]) == device) return true;
    return false;
}

/* The domain a device's regions belong to, or NULL when none applies (not direct3d12 and not forced). */
static Domain *domain_of(void *device) {
    if (is_forced(device)) return &test_domain;
    if (SDL_GetAtomicInt(&real_domain.live) == 0) return NULL;
    const char *driver = SDL_GetGPUDeviceDriver((SDL_GPUDevice *)device);
    return driver && !strcmp(driver, "direct3d12") ? &real_domain : NULL;
}

static int track(Domain *d, int32_t kind, int mode) {
    if (d != &test_domain) return 0;
    SDL_AddAtomicInt(&testing_counts[kind][mode == TOKEN_LOCKED], 1);
    if (mode != TOKEN_LOCKED) return 0;
    int now = SDL_AddAtomicInt(&testing_inside, 1) + 1;
    int seen = SDL_GetAtomicInt(&testing_max);
    while (now > seen && !SDL_CompareAndSwapAtomicInt(&testing_max, seen, now)) seen = SDL_GetAtomicInt(&testing_max);
    int dwell = SDL_GetAtomicInt(&testing_dwell_ms);
    if (dwell > 0) SDL_Delay((Uint32)dwell);
    return TOKEN_TRACKED;
}

static void drain(Domain *d) {
    while (SDL_GetAtomicInt(&d->inflight) > 0) SDL_Delay(1);
}

int32_t mui_gpu_enter(void *device, int32_t kind) {
    if (SDL_GetAtomicInt(&real_domain.live) == 0 && SDL_GetAtomicInt(&forced_count) == 0) return TOKEN_NONE;
    Domain *d = domain_of(device);
    if (!d) return TOKEN_NONE;
    int test = d == &test_domain ? TOKEN_TEST : 0;
    if (SDL_GetAtomicInt(&d->live) <= 1 && SDL_GetAtomicInt(&d->creating) == 0) {
        SDL_AddAtomicInt(&d->inflight, 1);
        if (SDL_GetAtomicInt(&d->live) <= 1 && SDL_GetAtomicInt(&d->creating) == 0) {
            track(d, kind, TOKEN_FAST);
            return TOKEN_FAST | test;
        }
        SDL_AddAtomicInt(&d->inflight, -1);
    }
    SDL_Mutex *m = the_mutex(d);
    if (m) SDL_LockMutex(m);
    return TOKEN_LOCKED | test | track(d, kind, TOKEN_LOCKED);
}

void mui_gpu_exit(int32_t token) {
    Domain *d = (token & TOKEN_TEST) ? &test_domain : &real_domain;
    if (token & TOKEN_TRACKED) SDL_AddAtomicInt(&testing_inside, -1);
    if (token & TOKEN_FAST) SDL_AddAtomicInt(&d->inflight, -1);
    else if (token & TOKEN_LOCKED) SDL_UnlockMutex(the_mutex(d));
}

int32_t mui_gpu_device_make_begin(void) {
    Domain *d = force_next_make ? &test_domain : &real_domain;
    SDL_Mutex *m = the_mutex(d);
    if (m) SDL_LockMutex(m);
    SDL_AddAtomicInt(&d->creating, 1);
    drain(d);
    return (d == &test_domain ? TOKEN_TEST : 0) | track(d, MUI_GPU_REGION_DEVICE_MAKE, TOKEN_LOCKED);
}

void mui_gpu_device_make_end(void *device, int32_t token) {
    Domain *d = (token & TOKEN_TEST) ? &test_domain : &real_domain;
    if (device && d == &test_domain) {
        for (int i = 0; i < FORCED_SLOTS; i++)
            if (SDL_CompareAndSwapAtomicPointer(&forced[i], NULL, device)) { SDL_AddAtomicInt(&forced_count, 1); SDL_AddAtomicInt(&d->live, 1); break; }
    } else if (device) {
        const char *driver = SDL_GetGPUDeviceDriver((SDL_GPUDevice *)device);
        if (driver && !strcmp(driver, "direct3d12")) SDL_AddAtomicInt(&d->live, 1);
    }
    SDL_AddAtomicInt(&d->creating, -1);
    if (token & TOKEN_TRACKED) SDL_AddAtomicInt(&testing_inside, -1);
    SDL_UnlockMutex(the_mutex(d));
}

int32_t mui_gpu_device_destroy_begin(void *device) {
    Domain *d = domain_of(device);
    int registered = d != NULL;
    Domain *lock_domain = d ? d : &real_domain;
    SDL_Mutex *m = the_mutex(lock_domain);
    if (m) SDL_LockMutex(m);
    SDL_AddAtomicInt(&lock_domain->creating, 1);
    drain(lock_domain);
    int32_t token = (registered ? 16 : 0) | (lock_domain == &test_domain ? TOKEN_TEST : 0)
        | track(lock_domain, MUI_GPU_REGION_DEVICE_DESTROY, TOKEN_LOCKED);
    if (d == &test_domain) {
        for (int i = 0; i < FORCED_SLOTS; i++)
            if (SDL_CompareAndSwapAtomicPointer(&forced[i], device, NULL)) { SDL_AddAtomicInt(&forced_count, -1); break; }
    }
    return token;
}

void mui_gpu_device_destroy_end(int32_t token) {
    Domain *d = (token & TOKEN_TEST) ? &test_domain : &real_domain;
    if (token & 16) SDL_AddAtomicInt(&d->live, -1);
    SDL_AddAtomicInt(&d->creating, -1);
    if (token & TOKEN_TRACKED) SDL_AddAtomicInt(&testing_inside, -1);
    SDL_UnlockMutex(the_mutex(d));
}

void mui_gpu_testing_force_next_make(bool force) { force_next_make = force; }

void mui_gpu_testing_begin(int32_t dwell_ms) {
    SDL_SetAtomicInt(&testing_dwell_ms, dwell_ms);
    SDL_SetAtomicInt(&testing_inside, 0);
    SDL_SetAtomicInt(&testing_max, 0);
    for (int k = 0; k < MUI_GPU_REGION_COUNT; k++) { SDL_SetAtomicInt(&testing_counts[k][0], 0); SDL_SetAtomicInt(&testing_counts[k][1], 0); }
}

void mui_gpu_testing_end(void) { SDL_SetAtomicInt(&testing_dwell_ms, 0); }
int32_t mui_gpu_testing_max_inside(void) { return SDL_GetAtomicInt(&testing_max); }
int32_t mui_gpu_testing_count(int32_t kind, bool locked) { return SDL_GetAtomicInt(&testing_counts[kind][locked ? 1 : 0]); }
int32_t mui_gpu_testing_live(void) { return SDL_GetAtomicInt(&test_domain.live); }
#endif
