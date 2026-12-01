#pragma once
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

typedef struct ReplayGPU ReplayGPU;
// kind: 0 rect, 1 glyph, 2 image (ruling TE-AF), 3 backdrop (ruling BB-J). An
// image run samples one texture: the one its first record's `texture` field
// names. A backdrop run's `start`/`count` index the backdrop records (256 bytes
// each, `MUIBackdrop`, `LG-B`); the run is a segment break (ruling BB-C).
typedef struct { uint32_t kind, start, count; } ReplayRun;
// The device-pixel rectangle one backdrop record blurs: `Scene.backdropRegion`'s
// answer (ruling BB-D 3), clamped to the target; `width` 0 means none (the
// record then draws its flat tint, ruling BB-I). The blur's level count is
// derived from the record's own `sigma` (`mui_backdrop_levels`).
typedef struct { int32_t x, y, width, height; } ReplayRegion;
// One offscreen opacity group (ruling GO-F): rendered, before the frame's own passes, into a pooled target of
// `width` x `height` whose pixel (0, 0) is the device point (`x`, `y`) (a post-NDC translation as the projection),
// by `run_count` runs from `run_start` of the frame's run array (the main runs come first, then each group's, in
// post-order: a group's runs name only earlier groups). A run that draws a group is an image run whose records name
// the texture `texture_count + group index`.
typedef struct { float x, y; uint32_t width, height, run_start, run_count; uint32_t filter_kind; float sigma; float tint[4]; uint32_t mask_run_start, mask_run_count; } ReplayGroup;
// A group's filter (ruling GF-E), `filter_kind`: 0 none, 1 blur, 2 shadow. After its pass the group's target goes through
// L downsamples and two Gaussians at `sigma` (device pixels of the target; none when 0) and, for a shadow, a tint pass
// writing `tint` (premultiplied) times the blurred alpha; the quad samples the result.
// A group's mask (ruling CM-A): `mask_run_count` runs from `mask_run_start` of the same run array (after the group's own;
// rects, glyphs and images only) are drawn into a scratch of the group's size with the group's projection, and one pass multiplies
// the group's target by the scratch's alpha (a destination-in blend), before the filter. 0 runs is no mask.
// One surface's `drawText` glyphs (ruling DT-G): `count` glyph records from `start` (an index into the
// frame's glyph buffer, the scene's own glyphs first), drawn into `target` (a surface target, `width` x
// `height` texels) in one load-op pass after the atlas copy pass and before the scene's pass.
typedef struct { void *target; uint32_t start, count, width, height; } ReplaySurfaceText;
// The number of 2x downsample levels a sigma (device pixels) takes before its
// Gaussian: the smallest L >= 0 with sigma / 2^L <= 4, at most 6
// (`MUIBackdropBlurMaxLevel`). `BackdropBlurReference.levels`, restated; a
// test pins the two together.
uint32_t mui_backdrop_levels(float sigma);
// A texture an image record samples: premultiplied RGBA8, row-major, borrowed.
typedef struct { const uint8_t *rgba; uint32_t width, height; } ReplayTexture;
ReplayGPU *replay_create(const char *msl);
// shader_dir contains the eleven compiled stages (six drawing, five backdrop blur); driver: metal, vulkan, direct3d12.
ReplayGPU *replay_create_portable(const char *shader_dir, const char *driver);
const char *replay_error(void);
const char *replay_driver(ReplayGPU *gpu);
void replay_destroy(ReplayGPU *gpu);
// Replaces the linear atlas sampler with a nearest one (diagnostic arm).
bool replay_use_nearest_filter(ReplayGPU *gpu);
// Synchronous diagnostic renderer. Copies caller bytes before returning.
// Buffers are opaque: Swift supplies the existing MetalUI shader ABI.
// `transforms` is the scene's MUITransform table (80 bytes a record, rulings PJ-A and
// GX-F); 0 bytes binds one zero record, which index 0 never reads.
// `backdrops` is the scene's MUIBackdrop table (256 bytes a record, rulings BB-B, LG-B)
// with one `regions` entry per record; a frame holding a backdrop run renders
// into a frame target in segments and blits it to the result (ruling BB-C),
// and needs the portable shaders (replay_create_portable).
bool replay_render(ReplayGPU *gpu, uint32_t width, uint32_t height,
    const void *rects, uint32_t rect_bytes, const void *glyphs, uint32_t glyph_bytes,
    const void *images, uint32_t image_bytes, const void *transforms, uint32_t transform_bytes,
    const void *backdrops, uint32_t backdrop_bytes, const ReplayRegion *regions, uint32_t region_count,
    const ReplayTexture *textures, uint32_t texture_count,
    const ReplayRun *runs, uint32_t run_count,
    const uint8_t *atlas, uint32_t atlas_width, uint32_t atlas_height,
    const ReplayGroup *groups, uint32_t group_count, uint32_t main_run_count,
    const float *projection, uint8_t *bgra);
// Shows the most recently rendered texture in an SDL window for bounded seconds.
bool replay_show(ReplayGPU *gpu, uint32_t seconds);

// ---- The MetalUI window renderer (ruling RS-D) ----------------------------
// One SDL GPU device drawing MetalUI frames into a claimed SDL window's
// swapchain, or — with no window — into an offscreen target a caller can read
// back. Unlike replay_render it keeps its atlas texture between frames and
// does not wait for the GPU after submitting a window frame.
typedef struct MUIRenderer MUIRenderer;
MUIRenderer *mui_renderer_create(const char *shader_dir, const char *driver);
void mui_renderer_destroy(MUIRenderer *r);
const char *mui_renderer_driver(MUIRenderer *r);
// `window` is an SDL_Window *. Afterwards frames go to its swapchain.
bool mui_renderer_claim_window(MUIRenderer *r, void *window);
// The offscreen target's size, used while no window is claimed.
bool mui_renderer_set_offscreen_size(MUIRenderer *r, uint32_t width, uint32_t height);
// 1: a target was acquired, its pixel size written; 0: none this frame (retry);
// -1: an error (replay_error()).
int mui_renderer_begin(MUIRenderer *r, uint32_t *width, uint32_t *height);
// An image texture the renderer keeps until released (ruling TE-AF): created
// and uploaded at once (its own command buffer, submitted before the frame's),
// never written again. Returns an SDL_GPUTexture *, or NULL (replay_error()).
void *mui_renderer_create_texture(MUIRenderer *r, const uint8_t *rgba, uint32_t width, uint32_t height);
// SDL frees it once no submitted frame uses it.
void mui_renderer_release_texture(MUIRenderer *r, void *texture);
// Draws into the target `begin` acquired and submits. The atlas is uploaded
// whole when its size changed; otherwise only `atlas_rects` (x, y, width, height
// as four uint32 each, `atlas_rect_count` of them) are packed tightly into one
// transfer buffer and copied one upload per rect (ruling RG-H). `textures[i]` is the
// texture an image record's `texture` field `i` names (from create_texture).
// `transforms`: the scene's MUITransform table, as for replay_render;
// `backdrops` and `regions`, likewise (ruling BB-C: a frame with a backdrop run
// renders into this renderer's frame target in segments and blits it to the
// target `begin` acquired; one without takes the single pass, byte for byte).
bool mui_renderer_finish(MUIRenderer *r,
    const void *rects, uint32_t rect_bytes, const void *glyphs, uint32_t glyph_bytes,
    const void *images, uint32_t image_bytes, const void *transforms, uint32_t transform_bytes,
    const void *backdrops, uint32_t backdrop_bytes, const ReplayRegion *regions, uint32_t region_count,
    void *const *textures, uint32_t texture_count,
    const ReplayRun *runs, uint32_t run_count,
    const uint8_t *atlas, uint32_t atlas_width, uint32_t atlas_height,
    const uint32_t *atlas_rects, uint32_t atlas_rect_count,
    const ReplaySurfaceText *texts, uint32_t text_count,
    const ReplayGroup *groups, uint32_t group_count, uint32_t main_run_count,
    const float *projection);
// The text passes the last finished frame ran (ruling DT-G): one per `ReplaySurfaceText`, 0 for a
// frame with none. A test recorder.
uint32_t mui_renderer_last_text_passes(MUIRenderer *r);
// The last frame's backdrop work (ruling BB-S): `out` = splits (backdrop runs),
// blurs (records), passes (L + 2 a record), frame-target copies (1 for a
// backdrop frame, else 0), textures made (frame target and pool; 0 on a steady
// frame), glass records encoded and sharp copies of the frame region made for
// their lens (ruling LG-D). All 0 on a frame without a backdrop run.
void mui_renderer_backdrop_counters(MUIRenderer *r, uint32_t out[7]);
// The last frame's offscreen group work (ruling GO-F): `out` = group passes, groups dropped for want of a target,
// textures made (a pool texture made this frame, groups' and backdrops' together; 0 on a steady frame).
void mui_renderer_group_counters(MUIRenderer *r, uint32_t out[3]);
// Test hook (ruling GO-F): every group target allocation fails, so each group draws nothing.
void mui_renderer_set_group_hook(MUIRenderer *r, bool pool_fails);
// The last frame's filtered group work (ruling GF-E): `out` = filter passes (L downsamples, two Gaussians when sigma is
// above 0, and a shadow's tint pass), groups filtered, filter allocation failures.
void mui_renderer_filter_counters(MUIRenderer *r, uint32_t out[3]);
// Test hook (ruling GF-E): every filter intermediate allocation fails; a blur then draws its unfiltered target and a
// shadow draws nothing.
void mui_renderer_set_filter_hook(MUIRenderer *r, bool pool_fails);
// The last frame's masked group work (ruling CM-A): `out` = mask passes, masks that degraded to an unmasked group (no
// portable pipelines or no scratch target).
void mui_renderer_mask_counters(MUIRenderer *r, uint32_t out[2]);
// Test hook (ruling CM-A): every mask scratch allocation fails; a masked group then draws unmasked (counted as a failure).
void mui_renderer_set_mask_hook(MUIRenderer *r, bool pool_fails);
// The atlas bytes the last finished frame moved to the GPU (0 for a clean
// atlas; the whole atlas for a new or resized one). A test recorder (RG-H).
uint64_t mui_renderer_last_atlas_bytes(MUIRenderer *r);
// Whether the renderer holds a frame target.
bool mui_renderer_has_frame_target(MUIRenderer *r);
// Test hooks (ruling BB-K): every pool allocation fails (the records draw their
// flat tint, test 3.3d); every frame, backdrop or not, goes through the frame
// target (test 3.3b).
void mui_renderer_set_backdrop_hooks(MUIRenderer *r, bool pool_fails, bool route_every_frame, bool sharp_fails);
// The last offscreen frame as BGRA rows (waits for it).
bool mui_renderer_read_offscreen(MUIRenderer *r, uint8_t *bgra);
// How many times the renderer has released an offscreen frame's fence before
// the GPU signalled it — always 0 (SDL recycles a released fence while the
// submitted command buffer still points at it; record §61 §10).
uint32_t mui_renderer_unsignaled_fence_releases(MUIRenderer *r);
// How many command buffers this renderer has submitted, ever: every SDL_Submit…
// in the mui_renderer_* functions (finish, create_texture, read_offscreen) —
// so a test sees that an app surface adds no submission (MV-L item 4).
uint32_t mui_renderer_submission_count(MUIRenderer *r);
// ---- App-owned GPU surfaces (MetalView, ruling MV-H item 2) ---------------
// The renderer's SDL_GPUDevice *.
void *mui_renderer_device(MUIRenderer *r);
// The frame's SDL_GPUCommandBuffer * — valid between a successful begin and
// finish, NULL otherwise. App surface draws record into it; finish submits it.
void *mui_renderer_command_buffer(MUIRenderer *r);
// A surface's render target (SDL_GPUTexture *): B8G8R8A8_UNORM, colour target
// and sampler, w×h in 1…8192, contents undefined. No upload, so no submission
// and no fence. Release with mui_renderer_release_texture. NULL on failure.
void *mui_renderer_create_target(MUIRenderer *r, uint32_t width, uint32_t height);
// Records one render pass clearing `texture` to the premultiplied colour into
// `cmd` (an SDL_GPUCommandBuffer *), ended at once; submits nothing.
bool mui_gpu_clear_texture(void *cmd, void *texture, float red, float green, float blue, float alpha);
// Records one nearest-filtered blit of all of `source` (sw×sh, sampler usage)
// over the region (0, 0, dw, dh) of `destination` (colour-target usage),
// loading what is outside it, into `cmd`; submits nothing. A test's
// non-uniform surface fill (MV-Q): placed by the draw's pixelSize, so a
// target made at any other size composites a different pattern.
bool mui_gpu_blit_texture(void *cmd, void *source, uint32_t sw, uint32_t sh,
                          void *destination, uint32_t dw, uint32_t dh);
// The window's device pixels per point (SDL_GetWindowPixelDensity).
float mui_window_pixel_density(void *window);

// ---- The SDL platform (ruling SP-A) --------------------------------------
// Windows and events for MetalUIPlatform's `Platform`/`PlatformWindow`,
// flattened so Swift never touches SDL's event union.
enum {
    MUI_EVENT_NONE = 0, MUI_EVENT_QUIT, MUI_EVENT_CLOSE, MUI_EVENT_RESIZE,
    MUI_EVENT_MOUSE_DOWN, MUI_EVENT_MOUSE_UP, MUI_EVENT_MOUSE_MOVE, MUI_EVENT_WHEEL,
    MUI_EVENT_KEY_DOWN, MUI_EVENT_KEY_UP, MUI_EVENT_THEME, MUI_EVENT_EXPOSED,
    MUI_EVENT_ACCESSIBILITY, MUI_EVENT_MOUSE_DRAG, MUI_EVENT_TEXT_INPUT, MUI_EVENT_TEXT_EDITING,
    // Keyboard focus (ruling EV-AB). Appended, so no earlier kind renumbers.
    MUI_EVENT_FOCUS_GAINED, MUI_EVENT_FOCUS_LOST,
    // Drops from other applications (ruling DN-M). Appended after FOCUS_LOST,
    // so no earlier kind renumbers. `x`, `y` are window points where SDL gives
    // them (not on BEGIN); FILE's `text` is the path, TEXT's the text — both
    // owned by SDL until the next poll, so copy them at once.
    MUI_EVENT_DROP_BEGIN, MUI_EVENT_DROP_POSITION, MUI_EVENT_DROP_FILE, MUI_EVENT_DROP_TEXT,
    MUI_EVENT_DROP_COMPLETE,
    // The secondary (right) button (ruling MN-B item 3). Appended after
    // DROP_COMPLETE, so no earlier kind renumbers.
    MUI_EVENT_RIGHT_DOWN, MUI_EVENT_RIGHT_UP,
    // Platform services (rulings SV-G, SV-N item 7). Appended after RIGHT_UP,
    // so no earlier kind renumbers. DIALOG: a file dialog answered — `start`
    // is the request's token, `window_id` its parent window (0 for none);
    // take the answer with mui_take_dialog_result. MOUSE_LEAVE: the pointer
    // left `window_id` (SDL_EVENT_WINDOW_MOUSE_LEAVE).
    MUI_EVENT_DIALOG, MUI_EVENT_MOUSE_LEAVE,
    // Input APIs (rulings CI-E item 4, CI-K item 1). Appended after
    // MOUSE_LEAVE, so no earlier kind renumbers. OTHER_DOWN/OTHER_UP: a button
    // but the left and the right, `button` its SDL number (SDL_BUTTON_*).
    // RIGHT_DRAG: motion with the right button held and not the left.
    // OTHER_DRAG: motion with neither the left nor the right held but the
    // middle, X1 or X2 — `button` the lowest held one's SDL number. PINCH:
    // SDL_EVENT_PINCH_*, `scale` SDL's, `phase` a MUI_PINCH_*.
    MUI_EVENT_OTHER_DOWN, MUI_EVENT_OTHER_UP, MUI_EVENT_RIGHT_DRAG, MUI_EVENT_OTHER_DRAG,
    MUI_EVENT_PINCH,
    // Single-instance launch (ruling SN-G). Appended after PINCH, so no earlier
    // kind renumbers. INSTANCE: the listener thread queued a forwarded message;
    // the platform drains the queue (mui_instance_next).
    MUI_EVENT_INSTANCE,
    // The clipboard changed (ruling CP-G): SDL_EVENT_CLIPBOARD_UPDATE, which SDL posts for an own set,
    // a text set and a clear alike, with no window. Appended, so no earlier kind renumbers.
    MUI_EVENT_CLIPBOARD
};
enum { MUI_PINCH_BEGIN = 0, MUI_PINCH_UPDATE = 1, MUI_PINCH_END = 2 };
enum { MUI_MOD_SHIFT = 1, MUI_MOD_CONTROL = 2, MUI_MOD_OPTION = 4, MUI_MOD_COMMAND = 8 };
typedef struct {
    uint32_t kind;
    uint32_t window_id;
    float x, y;            // pointer position in points, top-left origin
    float dx, dy;          // wheel, in lines (SDL's unit), direction applied
    uint32_t modifiers;    // MUI_MOD_*
    int32_t clicks;
    uint32_t keycode;      // SDL_Keycode
    bool repeat;
    double timestamp;      // seconds
    // TEXT_INPUT / TEXT_EDITING: UTF-8 owned by SDL, valid until the next
    // poll — copy it at once. EDITING's selection is `start`, `length` in
    // Unicode code points (SDL's unit).
    const char *text;
    int32_t start, length;
    // Appended for the input APIs (CI-E item 4, CI-K item 1); no earlier field
    // moves. `button`: OTHER_DOWN/UP/DRAG's SDL button number. `scale`,
    // `phase`: PINCH's.
    int32_t button;
    float scale;
    int32_t phase;
    // Appended for the terminal's key coverage (TRM-BJ): KEY_DOWN/UP's SDL_Scancode, the physical key, which
    // says "keypad" however the layout, Num Lock or the platform spelled the keycode.
    uint32_t scancode;
} MUIEvent;
// `app_id`: the application id for SDL_HINT_APP_ID, set immediately before
// SDL_Init, or NULL to touch nothing (ruling AP-E). The recorders read back
// what the last call did: the number of hints set, the last value, and whether
// the last call set its hint before SDL_Init.
bool mui_platform_init(const char *app_id);
uint32_t mui_app_id_set_count(void);
const char *mui_app_id_last(void);
bool mui_app_id_hint_precedes_init(void);
// SDL_GetHint(SDL_HINT_APP_ID) read immediately before the last SDL_Init ("" when unset).
const char *mui_app_id_hint_seen_at_init(void);
bool mui_poll_event(MUIEvent *event);
bool mui_wait_event(MUIEvent *event, int32_t timeout_ms);
// Pushes a synthetic SDL event built from `event` — for tests. MUI_EVENT_QUIT
// pushes SDL_EVENT_QUIT (ruling AS-C item 8).
bool mui_push_event(const MUIEvent *event);
// Pushes an unflattened SDL_EVENT_WINDOW_* of type `sdl_type` for `window_id`,
// so a test reaches translate's arms for kinds mui_push_event cannot spell
// (the scale and pixel-size changes, ruling EV-AA). For tests.
bool mui_push_raw_window_event(uint32_t sdl_type, uint32_t window_id);
// SDL's event types for the two window events above, for tests.
extern const uint32_t mui_sdl_event_window_display_scale_changed;
extern const uint32_t mui_sdl_event_window_pixel_size_changed;
// Pushes an unflattened SDL_EVENT_DROP_* of type `sdl_type` (one of the
// mui_sdl_event_drop_* constants below) for `window_id` at (x, y), carrying a
// copy of `data` (NULL for BEGIN, POSITION and COMPLETE) — so a test reaches
// translate's drop arms through SDL's own queue (ruling DN-M, DN-U item 4).
// For tests.
bool mui_push_raw_drop_event(uint32_t sdl_type, uint32_t window_id, float x, float y, const char *data);
// SDL's event types for the five drop events, for tests. Exported from C so
// Swift never spells `SDL_EVENT_DROP_*.rawValue`, which is Int32 on Windows
// and UInt32 on Apple (DN-U item 4).
extern const uint32_t mui_sdl_event_drop_begin;
extern const uint32_t mui_sdl_event_drop_position;
extern const uint32_t mui_sdl_event_drop_file;
extern const uint32_t mui_sdl_event_drop_text;
extern const uint32_t mui_sdl_event_drop_complete;
// Pushes an unflattened SDL_EVENT_MOUSE_BUTTON_DOWN/UP (`sdl_type`, one of the
// mui_sdl_event_mouse_button_* constants below) for `button`, or an
// SDL_EVENT_MOUSE_MOTION with `state` (a mask of the mui_sdl_button_*mask
// constants), for `window_id` at (x, y) — so a test reaches translate's
// pointer arms through SDL's own queue (ruling MN-B item 3). For tests.
bool mui_push_raw_mouse_event(uint32_t sdl_type, uint32_t window_id, uint8_t button, uint32_t state,
                              float x, float y);
// SDL's pointer event types, buttons and masks, for tests. Exported from C so
// Swift never spells an SDL enum's `rawValue` (Int32 on Windows, MN-AD).
extern const uint32_t mui_sdl_event_mouse_button_down;
extern const uint32_t mui_sdl_event_mouse_button_up;
extern const uint32_t mui_sdl_event_mouse_motion;
extern const uint8_t mui_sdl_button_left;
extern const uint8_t mui_sdl_button_right;
extern const uint32_t mui_sdl_button_lmask;
extern const uint32_t mui_sdl_button_rmask;
// The middle and extra buttons and their masks (ruling CI-E item 4), for the
// translation's numbering and for tests.
extern const uint8_t mui_sdl_button_middle;
extern const uint8_t mui_sdl_button_x1;
extern const uint8_t mui_sdl_button_x2;
extern const uint32_t mui_sdl_button_mmask;
extern const uint32_t mui_sdl_button_x1mask;
extern const uint32_t mui_sdl_button_x2mask;
// Pushes an unflattened SDL_EVENT_PINCH_* (`sdl_type`, one of the
// mui_sdl_event_pinch_* constants) for `window_id` with `scale` — so a test
// reaches translate's pinch arm through SDL's own queue (ruling CI-K). For
// tests.
bool mui_push_raw_pinch_event(uint32_t sdl_type, uint32_t window_id, float scale);
extern const uint32_t mui_sdl_event_pinch_begin;
extern const uint32_t mui_sdl_event_pinch_update;
extern const uint32_t mui_sdl_event_pinch_end;
// The window with mouse focus (SDL_GetMouseFocus), 0 for none — where a pinch
// SDL names no window for goes (ruling CI-K item 2).
uint32_t mui_mouse_focus_window_id(void);

// ---- The pointer style (ruling CI-H item 8) --------------------------------
// MetalUI's names for the SDL system cursors it uses, mapped to
// SDL_SystemCursor in C so Swift never spells that enum's rawValue.
enum {
    MUI_CURSOR_DEFAULT = 0, MUI_CURSOR_TEXT, MUI_CURSOR_CROSSHAIR, MUI_CURSOR_MOVE, MUI_CURSOR_POINTER,
    MUI_CURSOR_EW_RESIZE, MUI_CURSOR_NS_RESIZE, MUI_CURSOR_N_RESIZE, MUI_CURSOR_S_RESIZE,
    MUI_CURSOR_E_RESIZE, MUI_CURSOR_W_RESIZE, MUI_CURSOR_NE_RESIZE, MUI_CURSOR_NW_RESIZE,
    MUI_CURSOR_SE_RESIZE, MUI_CURSOR_SW_RESIZE, MUI_CURSOR_COUNT
};
// SDL_SetCursor with the system cursor `cursor` names (a MUI_CURSOR_*),
// created once per kind and kept for the process. False when the kind is out
// of range or SDL cannot create it (the offscreen driver may not).
bool mui_set_system_cursor(int32_t cursor);
// SDL_ShowCursor / SDL_HideCursor (PH-G): SDL's visibility is process-global and
// idempotent. False when SDL refuses (a driver without cursors).
bool mui_set_cursor_visible(bool visible);
// SDL_CursorVisible: whether SDL currently shows the pointer.
bool mui_cursor_visible(void);
// ---- Image cursors (rulings IC-E, IC-O) ------------------------------------
// SDL_CreateColorCursor over a straight-alpha RGBA32 `surface` (built with
// mui_icon_surface_create, alternates added with mui_icon_surface_add_alternate;
// the caller still destroys the surface), the hot spot in surface pixels. NULL
// when SDL refuses (the offscreen driver may); the attempt is recorded either way.
void *mui_cursor_create(void *surface, int32_t hot_x, int32_t hot_y);
// SDL_DestroyCursor; counted.
void mui_cursor_destroy(void *cursor);
// SDL_SetCursor with a cursor mui_cursor_create made; counted. False for NULL.
bool mui_cursor_set(void *cursor);
// Recorders for tests (the production path writes them): attempts, successful
// creations, destroys, live (created - destroyed), SDL_SetCursor calls through
// mui_cursor_set, and the last attempt's surface size, hot spot, alternate
// image count and texel `index` packed R<<24 | G<<16 | B<<8 | A (0 out of range).
uint32_t mui_cursor_attempt_count(void);
uint32_t mui_cursor_created_count(void);
uint32_t mui_cursor_destroyed_count(void);
uint32_t mui_cursor_live_count(void);
uint32_t mui_cursor_set_count(void);
int32_t mui_cursor_last_width(void);
int32_t mui_cursor_last_height(void);
int32_t mui_cursor_last_hot_x(void);
int32_t mui_cursor_last_hot_y(void);
int32_t mui_cursor_last_alternate_count(void);
uint32_t mui_cursor_last_pixel(int32_t index);
// SDL's SDL_EVENT_WINDOW_MOUSE_LEAVE, for tests (ruling SV-N item 7; pushed
// with mui_push_raw_window_event). Exported from C so Swift never spells an
// SDL enum's `rawValue` (Int32 on Windows).
extern const uint32_t mui_sdl_event_window_mouse_leave;

// ---- File dialogs (ruling SV-G) --------------------------------------------
// One request, built then shown: mui_dialog_request_new, a filter per
// mui_dialog_request_add_filter (copied), then mui_dialog_request_show, which
// consumes the request whatever it answers. SDL's callback may run on any
// thread: it copies the answer into a mutex-guarded queue and pushes
// MUI_EVENT_DIALOG (SDL_PushEvent is thread-safe), so no Swift code runs off
// the main thread and the request's filters live until the callback frees
// them (SDL requires them valid until then).
typedef struct MUIDialogRequest MUIDialogRequest;
// `default_location` (copied, may be NULL): a save dialog's suggested name.
MUIDialogRequest *mui_dialog_request_new(int32_t token, bool is_save, bool allow_many,
                                         const char *default_location);
// Makes an open request choose folders: mui_dialog_request_show then calls
// SDL_ShowOpenFolderDialog, which takes no filters (ruling SV-AM).
void mui_dialog_request_choose_folders(MUIDialogRequest *request);
// Gives the request a dialog title and an accept-button label (either may be
// NULL; both copied; ruling SV-AO). With either set, mui_dialog_request_show
// calls SDL_ShowFileDialogWithProperties, the only form that takes them; a
// platform's dialog may ignore either.
void mui_dialog_request_set_labels(MUIDialogRequest *request, const char *title, const char *accept);
// One SDL_DialogFileFilter: `name` and `pattern` (extensions joined by ';'),
// both copied.
bool mui_dialog_request_add_filter(MUIDialogRequest *request, const char *name, const char *pattern);
// Calls SDL_ShowOpenFileDialog, SDL_ShowOpenFolderDialog (a folder request)
// or SDL_ShowSaveFileDialog with `window` (an
// SDL_Window *, may be NULL) as parent; NULL filters when none were added.
// Answers true: the outcome always arrives through the callback.
bool mui_dialog_request_show(MUIDialogRequest *request, void *window);
// The queued answer for `token`, removed from the queue, or NULL when none is
// queued. Read it with the accessors below, then mui_dialog_result_free.
typedef struct MUIDialogResult MUIDialogResult;
MUIDialogResult *mui_take_dialog_result(int32_t token);
// 1: files chosen; 0: cancelled (an empty list); -1: failed (SDL passed
// NULL; mui_dialog_result_error holds SDL_GetError()'s text).
int32_t mui_dialog_result_status(const MUIDialogResult *result);
int32_t mui_dialog_result_count(const MUIDialogResult *result);
const char *mui_dialog_result_path(const MUIDialogResult *result, int32_t index);
const char *mui_dialog_result_error(const MUIDialogResult *result);
void mui_dialog_result_free(MUIDialogResult *result);
// Runs the dialog callback — the same function SDL calls — from a new thread
// (SDL_CreateThread, detached), answering request `token` of `window_id` with
// `count` paths joined by '\n' in `joined_paths`; `count` 0 is an empty list
// (a cancel), -1 a NULL list after SDL_SetError("test dialog failure") on
// that thread (a failure). For tests (SV-G item 3).
bool mui_test_complete_dialog(uint32_t window_id, int32_t token, const char *joined_paths, int32_t count);

// ---- Window size limits (ruling SV-M) --------------------------------------
// SDL_SetWindowMinimumSize / SDL_SetWindowMaximumSize, in points; 0 is "no
// limit" on that axis. SDL resizes a window outside the new limits itself.
bool mui_window_set_size_limits(void *window, int32_t min_w, int32_t min_h, int32_t max_w, int32_t max_h);
// SDL_GetWindowMinimumSize / SDL_GetWindowMaximumSize, read back for tests.
void mui_window_size_limits(void *window, int32_t *min_w, int32_t *min_h, int32_t *max_w, int32_t *max_h);
// ---- Window chrome (item S1, rulings CW-B, CW-E, CW-G, CW-H, CW-O) ----------
// SDL_SetWindowBordered; false for a fullscreen window (SDL cannot change its border) and where the
// driver leaves the flag unchanged (the offscreen driver).
bool mui_window_set_bordered(void *window, bool bordered);
// Whether SDL_WINDOW_BORDERLESS is set (SDL_GetWindowFlags) — read back for tests.
bool mui_window_is_borderless(void *window);
// SDL_SetWindowSize, in points — for tests.
bool mui_window_set_size(void *window, int32_t width, int32_t height);
// Minimise, maximise, restore; the flags read back. SDL's answers.
bool mui_window_minimize(void *window);
bool mui_window_maximize(void *window);
bool mui_window_restore(void *window);
bool mui_window_is_maximized(void *window);
bool mui_window_is_minimized(void *window);
bool mui_window_is_fullscreen(void *window);

// What the hit-test callback reads: an immutable value copied under a lock. The Swift
// `ChromeHitSnapshot.hit(at:)` is its specification; `mui_chrome_hit` is checked against it.
// Rects are in window points. Filled only through the two functions below.
enum { MUI_CHROME_MAX_RECTS = 64 };
typedef struct { float x, y, w, h; } MUIChromeRect;
typedef struct {
    float width, height;
    int32_t count;
    bool borderless, zoomed_or_fullscreen, resizable_h, resizable_v;
    MUIChromeRect rects[MUI_CHROME_MAX_RECTS];
} MUIChromeSnapshot;
// The answers, as Int32 (never an SDL enum's rawValue in Swift).
enum {
    MUI_CHROME_HIT_NORMAL = 0, MUI_CHROME_HIT_DRAGGABLE,
    MUI_CHROME_HIT_TOP_LEFT, MUI_CHROME_HIT_TOP, MUI_CHROME_HIT_TOP_RIGHT, MUI_CHROME_HIT_RIGHT,
    MUI_CHROME_HIT_BOTTOM_RIGHT, MUI_CHROME_HIT_BOTTOM, MUI_CHROME_HIT_BOTTOM_LEFT, MUI_CHROME_HIT_LEFT
};
void mui_chrome_snapshot_init(MUIChromeSnapshot *snapshot, float width, float height, bool borderless,
                              bool zoomed_or_fullscreen, bool resizable_h, bool resizable_v);
// false (and nothing added) past MUI_CHROME_MAX_RECTS.
bool mui_chrome_snapshot_add_rect(MUIChromeSnapshot *snapshot, float x, float y, float w, float h);
int32_t mui_chrome_hit(const MUIChromeSnapshot *snapshot, float x, float y);
float mui_chrome_resize_border(void);
int32_t mui_chrome_max_rects(void);
// Publishes a copy under the window's lock and installs SDL_SetWindowHitTest on the first
// non-NULL call; NULL clears the callback (the state and its lock live until the window is
// destroyed). Main thread only (SDL's rule). false when SDL refuses.
bool mui_window_set_hit_test(void *window, const MUIChromeSnapshot *snapshot);
bool mui_window_hit_test_installed(void *window);
// The callback's own body: lock, copy, unlock, evaluate — callable from any thread.
int32_t mui_window_chrome_hit(void *window, float x, float y);
// Publishes, callback copies, and lock/unlock pairs taken so far (CW-O); 0 for a window never
// published to.
void mui_window_chrome_counters(void *window, uint32_t *publishes, uint32_t *copies, uint32_t *lock_pairs);

// SDL_GetCurrentVideoDriver(), "" before video is initialised.
const char *mui_current_video_driver(void);

// Whether SDL reports the window as having keyboard focus
// (SDL_WINDOW_INPUT_FOCUS) — read once, when a window opens (ruling EV-AB).
bool mui_window_has_input_focus(void *window);
void *mui_window_create(const char *title, int32_t width, int32_t height, bool hidden);
void mui_window_destroy(void *window);
uint32_t mui_window_id(void *window);
void mui_window_size(void *window, int32_t *width, int32_t *height);
bool mui_window_set_title(void *window, const char *title);
const char *mui_window_title(void *window);
bool mui_window_show(void *window);
// SDL_HideWindow — a window MetalUI closed (ruling AS-B item 6) stays alive
// until its SDLWindow is released, hidden.
bool mui_window_hide(void *window);
// SDL_GetHint(SDL_HINT_QUIT_ON_LAST_WINDOW_CLOSE), NULL when unset —
// mui_platform_init sets "0" (ruling AS-L). For tests.
const char *mui_quit_on_last_window_close_hint(void);
// Whether SDL considers the window shown: no SDL_WINDOW_HIDDEN in
// SDL_GetWindowFlags (ruling WS-D) — the window-opening order's reading,
// valid on every video driver, the offscreen one included.
bool mui_window_is_shown(void *window);
// SDL_GetWindowFromID(id) != NULL (ruling WS-G): whether a window with this
// id still exists — how a test sees that a failed opening destroyed it.
bool mui_window_id_is_open(uint32_t id);
// 0 light, 1 dark (SDL_GetSystemTheme; unknown reads as light).
int32_t mui_system_theme(void);
double mui_now(void);
// Wakes the event loop with MUI_EVENT_ACCESSIBILITY for `window_id` — safe
// from any thread; AccessKit's Linux adapter calls back on its own (AX-C).
bool mui_wake_for_accessibility(uint32_t window_id);
// The platform window under an SDL window: NSWindow on macOS, HWND on
// Windows, NULL elsewhere (AccessKit's subclassing adapters take it).
void *mui_window_native_handle(void *window);
// Text input (ruling TI-A): start with the caret rectangle (points) for the
// input method's candidate window, or stop.
bool mui_window_start_text_input(void *window, int32_t x, int32_t y, int32_t w, int32_t h);
bool mui_window_stop_text_input(void *window);
// The clipboard's UTF-8 text (free with mui_free), or NULL.
char *mui_clipboard_text(void);
bool mui_set_clipboard_text(const char *text);
void mui_free(void *memory);
// The typed clipboard (rulings CB-H, CB-I). `mui_clipboard_set` copies every
// representation into one box SDL's pure data callback reads and its cleanup
// frees once; false when count is 0 or SDL refuses (the box is then freed here).
bool mui_clipboard_set(const char *const *mimes, const uint8_t *const *bytes,
                       const size_t *sizes, size_t count);
// The mime types the clipboard holds (free with mui_free), NULL when none.
char **mui_clipboard_mime_types(size_t *count);
// The clipboard's bytes as `mime` (free with mui_free); NULL, size 0 when absent.
void *mui_clipboard_get(const char *mime, size_t *size);
bool mui_clipboard_has(const char *mime);
void mui_clipboard_clear(void);
// Counters for tests: cleanups run, boxes alive.
int32_t mui_clipboard_cleanup_count(void);
int32_t mui_clipboard_live_count(void);
size_t mui_clipboard_callback_probe(const char *mime);
// The window's position on screen in points (SDL_GetWindowPosition).
void mui_window_position(void *window, int32_t *x, int32_t *y);

// ---- The application icon (ruling AI-F) ------------------------------------
// SDL_PIXELFORMAT_RGBA32 (bytes R, G, B, A on every endianness), exported from
// C so Swift never spells a C enum's `rawValue` (Int32 on Windows, UInt32 on
// Apple).
extern const uint32_t MUI_PIXELFORMAT_RGBA32;
// An SDL_Surface * of `w` × `h` RGBA32 texels copied row by row through its
// pitch from `straight_rgba` (w × h × 4 bytes, STRAIGHT alpha), or NULL
// (replay_error()). Destroy with mui_surface_destroy.
void *mui_icon_surface_create(int32_t w, int32_t h, const uint8_t *straight_rgba);
// Adds `image` to `primary` as an alternate (SDL_AddSurfaceAlternateImage,
// which takes its own reference: the caller still destroys `image`).
bool mui_icon_surface_add_alternate(void *primary, void *image);
// SDL_SetWindowIcon. A NULL surface is refused (false) without calling SDL,
// and counted in mui_window_set_icon_null_calls.
bool mui_window_set_icon(void *window, void *surface);
// X11 only (ruling WI-B): SDL writes _NET_WM_ICON from the primary surface alone; these
// write every size. mui_window_set_icon calls the setter itself.
int64_t mui_x11_icon_property(void *surface, int64_t max_longs, long *out);
bool mui_x11_set_net_wm_icon(void *window, void *surface);
uint32_t mui_x11_icon_write_count(void);
// How many times mui_window_set_icon was handed NULL — always 0 (ruling AI-F
// item 5: NULL is never passed). For tests.
uint32_t mui_window_set_icon_null_calls(void);
void mui_surface_destroy(void *surface);
// Test readback.
uint32_t mui_surface_format(void *surface);
void mui_surface_size(void *surface, int32_t *w, int32_t *h);
// Copies the surface's texels, row by row through its pitch, into `out`
// (w × h × 4 bytes); false when `capacity` is short.
bool mui_surface_read_rgba(void *surface, uint8_t *out, int32_t capacity);
// SDL_GetSurfaceImages's count (the primary and its alternates), 0 on failure.
int32_t mui_surface_image_count(void *surface);
// The size of SDL_GetSurfaceImages's `index`th image; 0 × 0 out of range.
void mui_surface_image_size(void *surface, int32_t index, int32_t *w, int32_t *h);

// ---- Single-instance launch (item S7, rulings SN-A..SN-P) --------------------
// The pure threaded transport (SDLInstance.c): an election by flock (Unix) or a
// named semaphore (Windows), a listener thread over a Unix socket or a named
// pipe, a bounded queue, and the forward client. No Swift closure runs off the
// main thread (CB-H): the listener queues and pushes one SDL wake event.
typedef struct MuiInstance MuiInstance;
// mui_instance_claim's answers; Swift maps them to SingleInstance.Failure.
enum {
    MUI_INSTANCE_PRIMARY = 0, MUI_INSTANCE_FORWARDED = 1, MUI_INSTANCE_EMPTY_ID = 2,
    MUI_INSTANCE_NO_LISTENER = 3, MUI_INSTANCE_REFUSED = 4, MUI_INSTANCE_INSECURE_DIRECTORY = 5,
    MUI_INSTANCE_PATH_TOO_LONG = 6, MUI_INSTANCE_INSECURE = 7, MUI_INSTANCE_IO = 8
};
// Takes the role for `id` or forwards `count` UTF-8 strings to its holder.
// `directory` NULL: the default (SN-C item 3). `expected_peer_uid` < 0: the
// effective uid. PRIMARY sets `*out` (release with mui_instance_release);
// IO sets `*error` to errno / GetLastError. Blocks up to connect_timeout_ms
// plus read_timeout_ms when forwarding.
int32_t mui_instance_claim(const char *id, const char *directory,
                           const char *const *strings, uint32_t count,
                           int32_t connect_timeout_ms, int32_t read_timeout_ms,
                           int64_t expected_peer_uid, MuiInstance **out, int32_t *error);
// Stops the listener, unlinks the socket, closes the lock, frees the queue.
void mui_instance_release(MuiInstance *instance);
// The lock file's and the socket's paths (Windows: the semaphore's and the
// pipe's names) for `id` in `directory`; false when they do not fit or `id`
// is empty. For tests and for Swift's path-too-long answer.
bool mui_instance_paths(const char *id, const char *directory, char *lock, size_t lock_capacity,
                        char *socket, size_t socket_capacity);
// Pops the oldest queued message: `*strings` is `*count` malloc'd C strings
// (free with mui_instance_free_message); false when none is queued.
bool mui_instance_next(MuiInstance *instance, char ***strings, uint32_t *count);
void mui_instance_free_message(char **strings, uint32_t count);
// Registers the wake event (once per process) and lets the listener push it.
// Call after mui_platform_init, on the main thread.
void mui_instance_attach(MuiInstance *instance);
// translate's hook: true when `sdl_type` is the wake event; counts it.
bool mui_instance_is_wake_event(uint32_t sdl_type);
// Wake events the event pump consumed, process-wide (a test's read-back).
int32_t mui_instance_wakes_consumed(void);
// The largest payload buffer the listener ever asked for, in bytes (a test's
// read-back that a declared length is checked before it is allocated).
int32_t mui_instance_payload_high_water(void);
// SDL_RestoreWindow when minimised, SDL_RaiseWindow, and SDL_FlashWindow until
// focused when the window did not take focus (ruling SN-H).
bool mui_window_raise(void *window);
// SDL_OpenURL: asks the system to open an absolute URL (ruling LI-D; a link click's default action). Returns
// whether the request was made; the caller has already refused a string with no scheme.
bool mui_open_url(const char *url);

// ---- Run-time shader compiler (items XP-G25, XP-G27; rulings RC-B..RC-S, HX-C, HX-F): the loader is the
// portable C target CShaderCross (MetalUIShaderRuntime is its Swift side). Only the two symbols the RC
// tests read remain here, as forwarders (SDLShaderCross.c).
// How many counted loads happened in this process (a test's read-back of the one-load rule).
int32_t mui_sc_loads(void);
// Test hook: while set, every failure's text is emptied (RC-J, the self test's broken-kernel arm).
void mui_sc_test_empty_diagnostics(bool empty);

// ---- The process-wide SDL_GPU lock (ruling GA-T). Regions of the SDL_GPU calls that create, release or submit,
// and device creation and destruction, are taken through these by MetalUISDLGPU and by the renderer below. Taken
// only for a `direct3d12` device (WARP shares one device and shader JIT cache across SDL devices), and then only
// while two such devices are live. Lock order: this lock, then a device's own lock, then SDL's own. A region is one
// bare SDL call; never wait on a fence inside one.
enum { MUI_GPU_REGION_CREATE = 0, MUI_GPU_REGION_RELEASE = 1, MUI_GPU_REGION_SUBMIT = 2,
       MUI_GPU_REGION_DEVICE_MAKE = 3, MUI_GPU_REGION_DEVICE_DESTROY = 4, MUI_GPU_REGION_COUNT = 5 };
int32_t mui_gpu_enter(void *device, int32_t kind);
void mui_gpu_exit(int32_t token);
// Device creation: begin before SDL_CreateGPUDevice, end after it (`device` NULL when it failed).
int32_t mui_gpu_device_make_begin(void);
void mui_gpu_device_make_end(void *device, int32_t token);
// Destruction: begin before SDL_DestroyGPUDevice (the device is still valid), end after it.
int32_t mui_gpu_device_destroy_begin(void *device);
void mui_gpu_device_destroy_end(int32_t token);
// Test hooks: a device made on a thread that set `force_next_make` belongs to a separate test domain with its own
// live count and mutex, applied to any driver, so a test sees no other suite's devices. Its regions count their entries
// per kind and the highest number of locked regions running at once, and sleep `dwell_ms` inside each locked one.
void mui_gpu_testing_force_next_make(bool force);
void mui_gpu_testing_begin(int32_t dwell_ms);
void mui_gpu_testing_end(void);
int32_t mui_gpu_testing_max_inside(void);
int32_t mui_gpu_testing_count(int32_t kind, bool locked);
int32_t mui_gpu_testing_live(void);
