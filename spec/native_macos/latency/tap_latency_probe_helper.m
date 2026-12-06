// Tap-latency probe helper for asset_pipeline AppKit controls.
//
// Part of the macOS tap-latency lane (`make test-latency-macos`); see README.md
// beside this file. Compiled with -fobjc-arc into build/latency-macos/.
//
// Records, in one lock-free ring buffer of (kind, t_ns, value) rows:
//   * main run-loop iteration start (AfterWaiting) and end (BeforeWaiting,
//     ordered after Core Animation's commit observer),
//   * display-link ticks (one per vsync), from a display link on its own
//     thread: a display link on the main run loop makes AppKit hold every
//     posted click until the next frame (0 to 17 ms on an idle window;
//     view-layer phase 1, phase1-evidence/click-wait-experiment), a wait a
//     real app without one does not have,
//   * synthetic mouse-down / mouse-up: the time the click thread stamped
//     it and the time AppKit dispatched it on the main thread,
//   * the first time the pressed pixels of the target view differ from rest
//     (rest is read at mouse-down dispatch, so it is the look just before the press);
//     on a switch, also the first pass whose knob differs from its look at
//     mouse-down, watched past mouse-up until the knob changes,
//   * for action rows: the first pass after mouse-up in which the target's
//     label ink (pixels that stand out from the bezel: the label's text) has
//     fallen under 40% of its rest amount, which is the busy look (a spinner
//     in place of the label; the release animation keeps the text), and
//     the first pass after mouse-up whose result label pixels changed,
//   * in the toggle_failure row, after the action's work ended: the first
//     pass whose switch shows the error mark (red pixels in its well), the
//     first pass whose knob moved from where it sat before the outcome, and
//     every later pass that moved it (the last is the motion settling); for
//     a toggle with the checkbox style (APSKDrawnCheckbox), the red border
//     and the check mark's ink falling instead of the knob moving,
//     and a late-read mark when the toggle's reading, taken 450 ms after
//     mouse-up, was taken only after the work had already ended,
//   * marks written by Crystal (action start/end, rerender start/end, GC),
//   * on rows that set PROBE_SETTLE, before each cycle's first event, how
//     long the click thread waited for the main run loop to settle (see
//     settle_before below),
//   * on hover rows (effect rows whose effect changes on hover): the time
//     the pointer was moved onto the control (an enter event posted for the
//     effect's tracking area), its dispatch, and the first pass whose
//     target pixels differ from the look just before it,
//   * on effect rows and the quick row: each control state the tapped
//     control's effects receive, and the length of each animation they
//     start for it (SwiftKit's state and motion listeners).
//
// Synthetic clicks are stamped by a background thread at fixed wall-clock
// times and posted from the main queue, so a busy main thread shows up as
// queued input latency, the way a person's real click would wait. On rows
// that set PROBE_SETTLE, each cycle starts once the main run loop has settled
// (settle_before), and the click is stamped after that wait, so the wait is
// recorded on its own and is not part of the input latency.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>
#include <mach/mach_time.h>
#include <stdatomic.h>
#include <pthread.h>
#include <unistd.h>

enum {
  K_ITER_START = 1, K_ITER_END = 2, K_VSYNC = 3, K_ERROR_MARK = 4,
  K_HOVER_POST = 5, K_HOVER_DISPATCH = 6, K_HOVER_PIXELS = 7,
  K_EFFECT_STATE = 8,   // v = the APSKEffectState raw value
  K_EFFECT_MOTION = 9,  // v = the motion's length in microseconds
  K_MD_POST = 10, K_MD_DISPATCH = 11, K_MU_POST = 12, K_MU_DISPATCH = 13,
  K_PRESS_PIXELS = 14, // v = luma x 1000; negative (-1 - v) when a switch's knob read saw it
  K_BUSY_PIXELS = 15, K_RESULT_PIXELS = 16,
  K_FIRST_MOUNT_LAID_OUT = 17,
  K_REVERT_FIRST = 18, K_REVERT_CHANGE = 19,
  // 20..39 reserved for Crystal marks
  K_SETTLE = 40,       // v = the settle wait in microseconds; negative (-wait - 1) when it hit SETTLE_CAP_MS
  K_REVERT_LATE_READ = 41, // v = how long after this tap's work end the knob's place was read, microseconds
  // The visible-rows scroll drive (probe_scroll_list_step), offsets from the
  // top of the list in thousandths of a point:
  K_SCROLL_START = 42,     // v = where the list was when the tap drove it
  K_SCROLL_TARGET = 43,    // v = where this tap's scroll ends
  K_SCROLL_IN_FLIGHT = 44, // v = frames the previous tap's scroll still had to run (it stops here)
  K_SCROLL_END = 45,       // v = where the list was after the scroll's last frame
  K_SCROLL_RETARGET = 46,  // v = the walk's target, which was where the list already was
  K_MD_QUEUED = 47,    // a mouse-down is in AppKit's event queue (its postEvent returned)
  K_MU_QUEUED = 48,    // the same for a mouse-up
};

#define CAP (1 << 20)
typedef struct { int32_t kind; int32_t pad; uint64_t t; int64_t v; } Row;
static Row g_rows[CAP];
static _Atomic uint64_t g_n = 0;
static _Atomic int g_stopped = 0;  // set by probe_dump; later marks are dropped
static _Atomic uint64_t g_writing = 0; // marks being written right now
static mach_timebase_info_data_t g_tb;

uint64_t probe_now_ns(void) {
  if (g_tb.denom == 0) mach_timebase_info(&g_tb);
  return mach_absolute_time() * g_tb.numer / g_tb.denom;
}

// A row is reserved, then written; probe_dump stops new marks and waits for
// the ones in flight, so it never prints a half-written row.
// The toggle_failure row's revert watch starts at the end of the action's
// work, a Crystal mark (its kind is handed over by probe_watch_revert).
static _Atomic int32_t g_work_end_kind = -1;
static _Atomic uint64_t g_work_ended_at = 0;

void probe_mark(int32_t kind, int64_t v) {
  if (kind == atomic_load(&g_work_end_kind)) atomic_store(&g_work_ended_at, probe_now_ns());
  atomic_fetch_add(&g_writing, 1);
  if (!atomic_load(&g_stopped)) {
    uint64_t i = atomic_fetch_add(&g_n, 1);
    if (i < CAP) { g_rows[i].kind = kind; g_rows[i].t = probe_now_ns(); g_rows[i].v = v; }
  }
  atomic_fetch_sub(&g_writing, 1);
}

static NSWindow *g_win;
static NSView *g_target;          // the view the clicks land on
static NSView *g_result_target;   // the label an action's outcome changes (action rows)
static NSPoint g_click_pt;        // window coordinates
static NSRect g_click_rect;       // the clicked view, window coordinates
static double g_click_fractions[2] = {0.5, 0.5}; // across its width: odd, even taps
static long g_clicks_posted = 0;  // mouse-downs posted (the background thread only)
static NSPoint g_down_pt;         // where the last mouse-down landed
static int g_pixel_watch = 0;     // 1 = watching for the pressed pixels
static double g_rest_luma = -1;

// A coarse picture of a view: mean luma of each cell of an 8 x 4 grid. The
// result label's change is its largest cell change.
#define FP_COLS 8
#define FP_ROWS 4
#define FP_CELLS (FP_COLS * FP_ROWS)
#define FP_THRESHOLD 6.0
typedef struct { int valid; double cell[FP_CELLS]; } Fingerprint;
// The revert watch (toggle_failure row): the NSSwitch (its knob) and its
// well (the switch with its error mark), and this tap's progress.
#define REVERT_WATCH_NS 1000000000ull
#define KNOB_MOVED_PX 1.0     // the knob left its place before the outcome
#define KNOB_STEP_PX 0.25     // a later pass moved it again
#define ERROR_RED_PIXELS 20   // pixels whose red leads green and blue by 60
static int g_watch_revert = 0;
static NSView *g_revert_switch = nil, *g_revert_well = nil;
// A toggle with the checkbox style: the drawn checkbox, and its mark (the
// shape layer inside its box). Its revert is the mark's ink falling.
#define MARK_INK_DROP_PX 1    // the mark lost more ink than this: the undraw began
#define MARK_INK_STEP_PX 1    // a later pass undrew it further
#define MARK_FIRST_FRAME_S (1.0 / 120) // an animation that began this recently has not drawn yet
static NSView *g_revert_checkbox = nil;
static CAShapeLayer *g_revert_mark = nil;
static uint64_t g_revert_mouse_up_at = 0; // this tap's mouse-up: a work end after it is this tap's
static dispatch_source_t g_revert_read_timer = nil; // this tap's one-shot read of the knob's place
static double g_knob_before = -1, g_knob_last = -1;
static long g_red_before = 0;   // red pixels before the outcome (a red accent)
static int g_knob_moved = 0, g_error_seen = 0, g_revert_done = 1;
static int g_watch_busy = 0;      // 1 = this row looks for the busy look
static int g_busy_watch = 0;      // watching from mouse-up for the busy look
static int g_result_watch = 0;    // watching from mouse-up for the result label to change
static Fingerprint g_result_rest_fp;
static int g_hover_watch = 0;     // watching from the pointer's arrival for the hover look
static double g_hover_rest_luma = -1;
static long g_rest_ink = 0;
#define BUSY_INK_FRACTION 0.4
// C6c row 79: the drawn surface at rest (pixels that differ from the window
// background), the most seen at any mouse-down. A control whose busy look
// closes its shape (the transformation's round pill) shows busy as this
// falling under BUSY_COVERAGE_FRACTION; a bezel that keeps its shape never
// does, so the other rows read busy from the label ink alone.
static long g_rest_coverage = 0;
// Off unless the row turns it on (probe_watch_busy_coverage): only rows whose
// effect closes the control's shape for busy read it; every other row reads
// busy from the label ink alone.
static int g_busy_coverage = 0;
void probe_watch_busy_coverage(int on) { g_busy_coverage = on; }
#define BUSY_COVERAGE_FRACTION 0.6
#define COVERAGE_CONTRAST 12
static int g_background_luma = -1;
#define INK_CONTRAST 48

// The pixels of a view as its layer tree draws them right now (premultiplied
// RGBA, one byte each, backing-scale size). Rendering the view's layer
// costs about a millisecond; the view's cacheDisplayInRect rebuilt the
// layer tree after every subview change (the spinner going in or out) and
// took 20 to 30 ms on the main thread, a stall the probe itself caused.
typedef struct { unsigned char *data; NSInteger width, height, bytes_per_row; } ViewPixels;

static ViewPixels view_pixels(NSView *v) {
  ViewPixels px = {0};
  CALayer *layer = [v layer];
  if (!layer) return px;
  CGFloat scale = [[v window] backingScaleFactor];
  if (scale <= 0) scale = 1;
  NSRect b = [v bounds];
  px.width = (NSInteger)ceil(b.size.width * scale);
  px.height = (NSInteger)ceil(b.size.height * scale);
  if (px.width <= 0 || px.height <= 0) return px;
  px.bytes_per_row = px.width * 4;
  static unsigned char *buffer = NULL; static size_t capacity = 0;
  size_t needed = (size_t)(px.bytes_per_row * px.height);
  if (needed > capacity) { free(buffer); buffer = malloc(needed); capacity = needed; }
  memset(buffer, 0, needed);
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGContextRef context = CGBitmapContextCreate(buffer, px.width, px.height, 8, px.bytes_per_row, space,
                                               kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
  CGColorSpaceRelease(space);
  if (!context) return px;
  // The window's background under the view: a plain AppKit label draws its
  // text on a clear layer, and dark text on clear reads as zero luma.
  __block CGColorRef background = NULL;
  [v.effectiveAppearance performAsCurrentDrawingAppearance:^{
    background = CGColorRetain([[NSColor windowBackgroundColor] CGColor]);
  }];
  CGContextSetFillColorWithColor(context, background);
  CGContextFillRect(context, CGRectMake(0, 0, px.width, px.height));
  CGColorRelease(background);
  // C6c row 79: the background's luma, read before the view draws over it.
  g_background_luma = (int)(0.299 * buffer[0] + 0.587 * buffer[1] + 0.114 * buffer[2]);
  CGContextScaleCTM(context, scale, scale);
  [layer renderInContext:context];
  CGContextRelease(context);
  px.data = buffer;
  return px;
}

static double view_luma(NSView *v) {
  if (!v) return -1;
  ViewPixels px = view_pixels(v);
  if (!px.data) return -1;
  unsigned char *d = px.data;
  NSInteger bpr = px.bytes_per_row, w = px.width, h = px.height;
  NSInteger spp = 4;
  double sum = 0; long cnt = 0;
  for (NSInteger y = 0; y < h; y += 2)
    for (NSInteger x = 0; x < w; x += 2) {
      unsigned char *p = d + y * bpr + x * spp;
      sum += 0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2]; cnt++;
    }
  return cnt ? sum / cnt : -1;
}

static Fingerprint view_fingerprint(NSView *v) {
  Fingerprint fp = {0};
  if (!v) return fp;
  ViewPixels px = view_pixels(v);
  if (!px.data) return fp;
  unsigned char *d = px.data;
  NSInteger bpr = px.bytes_per_row, w = px.width, h = px.height;
  NSInteger spp = 4;
  if (w < FP_COLS || h < FP_ROWS) return fp;
  double sum[FP_CELLS] = {0}; long cnt[FP_CELLS] = {0};
  for (NSInteger y = 0; y < h; y += 2)
    for (NSInteger x = 0; x < w; x += 2) {
      unsigned char *p = d + y * bpr + x * spp;
      int cell = (int)(y * FP_ROWS / h) * FP_COLS + (int)(x * FP_COLS / w);
      sum[cell] += 0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2]; cnt[cell]++;
    }
  for (int i = 0; i < FP_CELLS; i++) fp.cell[i] = cnt[i] ? sum[i] / cnt[i] : 0;
  fp.valid = 1;
  return fp;
}

// Label ink: the pixels whose luma stands more than INK_CONTRAST from the
// view's median luma (the bezel), so light text on a dark bezel and dark
// text on a light one both count.
static long label_ink(NSView *v) {
  if (!v) return 0;
  ViewPixels px = view_pixels(v);
  if (!px.data) return 0;
  unsigned char *d = px.data;
  NSInteger bpr = px.bytes_per_row, w = px.width, h = px.height;
  NSInteger spp = 4;
  long histogram[256] = {0}; long total = 0;
  for (NSInteger y = 0; y < h; y++)
    for (NSInteger x = 0; x < w; x++) {
      unsigned char *p = d + y * bpr + x * spp;
      histogram[(int)(0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2])]++; total++;
    }
  long seen = 0; int median = 0;
  for (; median < 256; median++) { seen += histogram[median]; if (seen * 2 >= total) break; }
  long ink = 0;
  for (int l = 0; l < 256; l++) if (abs(l - median) > INK_CONTRAST) ink += histogram[l];
  return ink;
}

// C6c row 79: the pixels the view draws (luma more than COVERAGE_CONTRAST
// from the window background under it), every second pixel each way.
static long view_coverage(NSView *v) {
  if (!v) return 0;
  ViewPixels px = view_pixels(v);
  if (!px.data || g_background_luma < 0) return 0;
  unsigned char *d = px.data;
  long covered = 0;
  for (NSInteger y = 0; y < px.height; y += 2)
    for (NSInteger x = 0; x < px.width; x += 2) {
      unsigned char *p = d + y * px.bytes_per_row + x * 4;
      if (abs((int)(0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2]) - g_background_luma) > COVERAGE_CONTRAST) covered++;
    }
  return covered;
}

static double fingerprint_distance(Fingerprint a, Fingerprint b) {
  if (!a.valid || !b.valid) return 0;
  double largest = 0;
  for (int i = 0; i < FP_CELLS; i++) { double d = fabs(a.cell[i] - b.cell[i]); if (d > largest) largest = d; }
  return largest;
}

// A layer named *name* in the tree under *layer*, or nil.
static CALayer *named_sublayer(CALayer *layer, NSString *name) {
  if ([[layer name] isEqualToString:name]) return layer;
  for (CALayer *sublayer in [layer sublayers]) {
    CALayer *found = named_sublayer(sublayer, name);
    if (found) return found;
  }
  return nil;
}

// The knob, read along the switch's middle row: the brightest luma there, and
// the middle and width of the run within 6 of it, in pixels from the leading
// edge; center -1 when the switch has no pixels.
typedef struct { double center; int brightest; long width; } KnobLook;
static KnobLook knob_look(void) {
  KnobLook look = { -1, 0, 0 };
  ViewPixels px = view_pixels(g_revert_switch);
  if (!px.data) return look;
  unsigned char *row = px.data + (px.height / 2) * px.bytes_per_row;
  for (NSInteger x = 0; x < px.width; x++) {
    unsigned char *p = row + x * 4;
    int luma = (int)(0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2]);
    if (luma > look.brightest) look.brightest = luma;
  }
  double sum = 0;
  for (NSInteger x = 0; x < px.width; x++) {
    unsigned char *p = row + x * 4;
    if ((int)(0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2]) >= look.brightest - 6) { sum += x; look.width++; }
  }
  if (look.width) look.center = sum / look.width;
  return look;
}

// The switch's pressed look, read from its knob: on macOS 27 the held knob
// fades (its brightest luma falls), and on every version the flip moves it,
// while the mean luma of the whole toggle barely changes. A change from the
// look at mouse-down in brightness, place or width counts.
#define KNOB_PRESS_LUMA 24
#define KNOB_PRESS_WIDTH_PX 2
static KnobLook g_knob_rest = { -1, 0, 0 };
static int knob_look_changed(KnobLook now, KnobLook rest) {
  if (now.center < 0 || rest.center < 0) return 0;
  return abs(now.brightest - rest.brightest) > KNOB_PRESS_LUMA || fabs(now.center - rest.center) > KNOB_MOVED_PX ||
         labs(now.width - rest.width) > KNOB_PRESS_WIDTH_PX;
}

// The knob's middle, as the revert watch reads it.
static double knob_center(void) {
  // The drawn switches (the default drawn switch and the expressive one)
  // move their knob with Core Animation, which a render of the view's layers
  // shows at its end point at once: read where the knob's presentation layer
  // is instead, in pixels from the leading edge.
  CALayer *thumb = named_sublayer([g_revert_switch layer], @"apsk.drawn-switch.knob")
                       ?: named_sublayer([g_revert_switch layer], @"apsk.expressive-switch.thumb");
  // C6c row 62: the expressive slider's handle, read the same way.
  if (!thumb) thumb = named_sublayer([g_revert_switch layer], @"apsk.expressive-slider.handle");
  if (thumb) {
    CALayer *shown = [thumb presentationLayer] ?: thumb;
    CALayer *host = [[g_revert_switch layer] presentationLayer] ?: [g_revert_switch layer];
    CGPoint center = [host convertPoint:[shown position] fromLayer:[shown superlayer]];
    CGFloat scale = [[g_revert_switch window] backingScaleFactor];
    return center.x * (scale > 0 ? scale : 1);
  }
  return knob_look().center;
}

// Pixels of the well whose red leads green and blue by 60. The error mark
// is that count rising past the one read before the outcome, so a red or
// orange accent on the "on" track does not count.
static long error_red_pixels(void) {
  ViewPixels px = view_pixels(g_revert_well);
  if (!px.data) return 0;
  long red = 0;
  for (NSInteger y = 0; y < px.height; y++)
    for (NSInteger x = 0; x < px.width; x++) {
      unsigned char *p = px.data + y * px.bytes_per_row + x * 4;
      if (p[0] > p[1] + 60 && p[0] > p[2] + 60) red++;
    }
  return red;
}

// The ink of a check mark layer *shown*, drawn alone and counted in pixels
// with any ink; -1 when there is none to read.
static double mark_ink_of(CAShapeLayer *shown) {
  if (!shown) return -1;
  CGFloat scale = g_revert_checkbox ? [[g_revert_checkbox window] backingScaleFactor] : 1;
  if (scale <= 0) scale = 1;
  CGRect b = [shown bounds];
  size_t width = (size_t)ceil(b.size.width * scale), height = (size_t)ceil(b.size.height * scale);
  if (width == 0 || height == 0) return -1;
  unsigned char *buffer = calloc(width * height, 4);
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGContextRef context = CGBitmapContextCreate(buffer, width, height, 8, width * 4, space,
                                               kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
  CGColorSpaceRelease(space);
  if (!context) { free(buffer); return -1; }
  CGContextScaleCTM(context, scale, scale);
  CGContextSetLineCap(context, kCGLineCapRound);
  CGContextSetLineJoin(context, kCGLineJoinRound);
  CGContextSetLineWidth(context, [shown lineWidth]);
  CGContextSetRGBStrokeColor(context, 1, 1, 1, 1);
  // The visible part of the path: strokeEnd of its length, as Core
  // Animation draws it.
  CGPathRef path = [shown path];
  double end = [shown strokeEnd];
  long ink = 0;
  if (path && end > 0) {
    CGPathRef dashed = NULL;
    if (end < 1) {
      // A dash as long as the shown fraction of the path, then a gap.
      double length = 0; __block CGPoint last = CGPointZero; __block double total = 0;
      CGPathApplyWithBlock(path, ^(const CGPathElement *e) {
        if (e->type == kCGPathElementMoveToPoint) last = e->points[0];
        else if (e->type == kCGPathElementAddLineToPoint) {
          total += hypot(e->points[0].x - last.x, e->points[0].y - last.y); last = e->points[0];
        }
      });
      length = total * end;
      CGFloat pattern[2] = {(CGFloat)length, (CGFloat)(total + 1)};
      dashed = CGPathCreateCopyByDashingPath(path, NULL, 0, pattern, 2);
    }
    CGContextAddPath(context, dashed ? dashed : path);
    CGContextStrokePath(context);
    if (dashed) CGPathRelease(dashed);
    for (size_t i = 0; i < width * height; i++) if (buffer[i * 4 + 3] > 127) ink++;
  }
  CGContextRelease(context);
  free(buffer);
  return (double)ink;
}

// The drawn checkbox's mark as the screen shows it right now: its
// presentation copy (the undraw is a Core Animation animation, which a
// render of the model layer does not show). -1 with no presentation copy
// yet: the model value is not what the screen shows.
static double mark_ink(void) {
  if (!g_revert_mark) return -1;
  // Read first, on every pass: while the undraw runs, the main run loop
  // then turns every frame (seen on macOS 26; without the read it sleeps
  // through the whole undraw, which runs on the render server), so every
  // frame is read, as the switch's slide is.
  CAShapeLayer *shown = [g_revert_mark presentationLayer];
  // Until an animation's first frame, the presentation copy carries the
  // model value (the undraw's end), which no frame shows: the render server
  // draws from the animation's begin time, set at the commit.
  CFTimeInterval now = CACurrentMediaTime();
  for (NSString *key in [g_revert_mark animationKeys]) {
    CAAnimation *animation = [g_revert_mark animationForKey:key];
    if (animation.beginTime == 0 || animation.beginTime + MARK_FIRST_FRAME_S > now) return -1;
  }
  return mark_ink_of(shown);
}

// The probe's revert reading for this toggle: the knob's place for a
// switch, the mark's ink for the drawn checkbox.
static double revert_reading(void) {
  // Read before the outcome, with the mark at rest: its model is what
  // shows when it has no presentation copy.
  if (g_revert_mark) return mark_ink_of([g_revert_mark presentationLayer] ?: g_revert_mark);
  return knob_center();
}

// Each pass for one second after this tap's work ended: the first pass
// showing the error mark, the first pass whose knob left its place (or
// whose check mark began to undraw), and every later pass that moved it.
static void watch_revert(void) {
  if (g_revert_done) return;
  uint64_t ended = atomic_load(&g_work_ended_at);
  if (ended <= g_revert_mouse_up_at) return; // this tap's work is still running
  if (probe_now_ns() - ended > REVERT_WATCH_NS) { g_revert_done = 1; return; }
  if (!g_error_seen) {
    long red = error_red_pixels();
    if (red > g_red_before + ERROR_RED_PIXELS) { probe_mark(K_ERROR_MARK, red); g_error_seen = 1; }
  }
  if (g_revert_mark) {
    double ink = mark_ink();
    if (ink < 0 || g_knob_before < 0) return;
    if (!g_knob_moved) {
      if (g_knob_before - ink > MARK_INK_DROP_PX) { probe_mark(K_REVERT_FIRST, (int64_t)ink); g_knob_moved = 1; g_knob_last = ink; }
    } else if (g_knob_last - ink >= MARK_INK_STEP_PX) {
      probe_mark(K_REVERT_CHANGE, (int64_t)ink);
      g_knob_last = ink;
    }
    return;
  }
  double knob = knob_center();
  if (knob < 0 || g_knob_before < 0) return;
  if (!g_knob_moved) {
    if (fabs(knob - g_knob_before) > KNOB_MOVED_PX) { probe_mark(K_REVERT_FIRST, (int64_t)(knob * 100)); g_knob_moved = 1; g_knob_last = knob; }
  } else if (fabs(knob - g_knob_last) > KNOB_STEP_PX) {
    probe_mark(K_REVERT_CHANGE, (int64_t)(knob * 100));
    g_knob_last = knob;
  }
}

@interface ProbeTicker : NSObject
@end
@implementation ProbeTicker
- (void)tick:(id)link { probe_mark(K_VSYNC, 0); }
@end
static ProbeTicker *g_ticker;
static id g_link;

// Evidence capture (never during a gated run): from the mouse-down of tap
// number g_capture_tap, every pass end at most every 16 ms for 1.8 s writes
// the window region around the button and the result label as a PNG, with
// its time since the mouse-down in frames.txt. PROBE_CAPTURE_DIR and
// PROBE_CAPTURE_TAP set it (tap_latency_probe.cr).
static char g_capture_dir[1024];
static int g_capture_tap = -1, g_downs_seen = 0, g_capturing = 0, g_capture_frame = 0;
static uint64_t g_capture_start = 0, g_capture_last = 0;

void probe_capture_tap(const char *dir, int tap_number) {
  strlcpy(g_capture_dir, dir, sizeof g_capture_dir);
  g_capture_tap = tap_number;
}

// The button and the result label are written as two PNGs per frame (what
// the watches read), put side by side afterward.
static void write_view_png(NSView *view, NSString *name) {
  if (!view) return;
  ViewPixels px = view_pixels(view);
  if (!px.data) return;
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:px.width pixelsHigh:px.height
    bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
    bytesPerRow:px.bytes_per_row bitsPerPixel:32];
  memcpy([rep bitmapData], px.data, (size_t)(px.bytes_per_row * px.height));
  NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
  NSString *dir = [NSString stringWithUTF8String:g_capture_dir];
  [png writeToFile:[dir stringByAppendingPathComponent:name] atomically:NO];
}

static void capture_frame(uint64_t now) {
  write_view_png(g_target, [NSString stringWithFormat:@"button_%04d.png", g_capture_frame]);
  write_view_png(g_result_target, [NSString stringWithFormat:@"result_%04d.png", g_capture_frame]);
  NSString *dir = [NSString stringWithUTF8String:g_capture_dir];
  FILE *list = fopen([[dir stringByAppendingPathComponent:@"frames.txt"] fileSystemRepresentation], "a");
  if (list) { fprintf(list, "%04d %.1f\n", g_capture_frame, (now - g_capture_start) / 1e6); fclose(list); }
  g_capture_frame++;
}

// The main run loop's state for the click thread: whether it is in a pass,
// and when its last pass ended.
static _Atomic int g_loop_in_pass = 0;
static _Atomic uint64_t g_loop_pass_ended_at = 0;

static void observer_cb(CFRunLoopObserverRef o, CFRunLoopActivity a, void *info) {
  if (a == kCFRunLoopAfterWaiting) {
    atomic_store(&g_loop_in_pass, 1);
    probe_mark(K_ITER_START, 0);
  } else if (a == kCFRunLoopBeforeWaiting) {
    probe_mark(K_ITER_END, 0);
    if (g_pixel_watch && g_target) {
      double l = view_luma(g_target);
      if (g_pixel_watch == 1 && fabs(l - g_rest_luma) > 1.0) {
        probe_mark(K_PRESS_PIXELS, (int64_t)(l * 1000)); g_pixel_watch = 0;
      } else if (g_pixel_watch == 1 && g_revert_switch && knob_look_changed(knob_look(), g_knob_rest)) {
        probe_mark(K_PRESS_PIXELS, -1 - (int64_t)(l * 1000)); g_pixel_watch = 0; // negative: the knob read saw it
      }
    }
    if (g_hover_watch && g_target) {
      double l = view_luma(g_target);
      if (fabs(l - g_hover_rest_luma) > 1.0) { probe_mark(K_HOVER_PIXELS, (int64_t)(l * 1000)); g_hover_watch = 0; }
    }
    if (g_busy_watch && g_target) {
      long ink = label_ink(g_target);
      if (g_rest_ink > 0 && ink < (long)(g_rest_ink * BUSY_INK_FRACTION)) {
        probe_mark(K_BUSY_PIXELS, ink); g_busy_watch = 0;
      } else if (g_busy_coverage && g_rest_coverage > 0) {
        // C6c row 79: a busy look that closes the control's shape.
        long covered = view_coverage(g_target);
        if (covered < (long)(g_rest_coverage * BUSY_COVERAGE_FRACTION)) { probe_mark(K_BUSY_PIXELS, covered); g_busy_watch = 0; }
      }
    }
    if (g_capturing) {
      uint64_t now = probe_now_ns();
      if (now - g_capture_start > 1800000000ull) g_capturing = 0;
      else if (now - g_capture_last >= 16000000ull) { g_capture_last = now; capture_frame(now); }
    }
    if (g_watch_revert && (g_revert_switch || g_revert_mark)) watch_revert();
    if (g_result_watch && g_result_target) {
      double changed = fingerprint_distance(view_fingerprint(g_result_target), g_result_rest_fp);
      if (changed > FP_THRESHOLD) { probe_mark(K_RESULT_PIXELS, (int64_t)(changed * 1000)); g_result_watch = 0; }
    }
    atomic_store(&g_loop_pass_ended_at, probe_now_ns());
    atomic_store(&g_loop_in_pass, 0);
  }
}

// The probe draws as the frontmost app's key window, which is where a
// person's click lands. The capture Mac's screen is locked, so no app there is
// ever active, and an AppKit control in an inactive window takes the first
// click as activation only.
@interface ProbeKeyWindow : NSWindow
@end
@implementation ProbeKeyWindow
- (BOOL)isKeyWindow { return YES; }
- (BOOL)isMainWindow { return YES; }
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface ProbeFrontmostApplication : NSApplication
@end
@implementation ProbeFrontmostApplication
- (BOOL)isActive { return YES; }
@end

void *probe_create_window(double w, double h) {
  // The app answers as frontmost; one made earlier (by a framework or a
  // test runner) takes the probe's class, so it never stays a plain app.
  if (NSApp && ![NSApp isKindOfClass:[ProbeFrontmostApplication class]]) {
    object_setClass(NSApp, [ProbeFrontmostApplication class]);
  }
  NSApplication *app = NSApp ? NSApp : [ProbeFrontmostApplication sharedApplication];
  [app setActivationPolicy:NSApplicationActivationPolicyRegular];
  g_win = [[ProbeKeyWindow alloc] initWithContentRect:NSMakeRect(80, 80, w, h)
                                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                        backing:NSBackingStoreBuffered defer:NO];
  [g_win setTitle:@"latency-probe"];
  [g_win setReleasedWhenClosed:NO];
  // The same full-screen content limits the app host sets (see
  // ap_app_host_set_full_screen_limits in src/ui/native/app_host.m), so the
  // probe window lays out the way an app window does.
  [g_win setMinFullScreenContentSize:NSMakeSize(200, 150)];
  [g_win setMaxFullScreenContentSize:NSMakeSize(100000, 100000)];
  [g_win makeKeyAndOrderFront:nil];
  [app activateIgnoringOtherApps:YES];
  return (__bridge void *)g_win;
}

void probe_set_content(void *view) {
  NSView *v = (__bridge NSView *)view;
  [g_win setContentView:v];
}

// Lays out and draws the window's content at once, so a mount's whole cost
// lands in one place (the method of phase2-evidence/BACKING.md). With
// marks_first_mount set, marks the end of the first mount.
void probe_lay_out_window(int marks_first_mount) {
  [[g_win contentView] layoutSubtreeIfNeeded];
  [g_win displayIfNeeded];
  if (marks_first_mount) probe_mark(K_FIRST_MOUNT_LAID_OUT, 0);
}

// The views the probe clicks and watches, handed over by the Crystal side
// after every mount (tap_latency_probe.cr: the probe button and the result
// label). Resolving them by pointer keeps the probe independent of how
// each control is backed (SwiftUI hosting view or AppKit control).
static int g_watches_result = 0; // 1 = a row watches the result label

// C6c row 62: off unless the row turns it on (probe_watch_revert_slider):
// only a row whose reverting control is the expressive slider treats the
// slider as its switch; every other row, the slider rows included, finds
// only switches, as before.
static int g_revert_slider = 0;
void probe_watch_revert_slider(int on) { g_revert_slider = on; }

static NSView *first_switch(NSView *view) {
  if ([view isKindOfClass:[NSSwitch class]]) return view;
  // The default (drawn) and expressive switch styles draw their own switch
  // (an NSControl each).
  NSString *name = NSStringFromClass([view class]);
  if ([name hasSuffix:@"APSKDrawnSwitch"] || [name hasSuffix:@"APSKExpressiveSwitch"]) return view;
  // C6c row 62: the expressive slider (its handle is the knob the revert
  // watch reads; its well, the slider view, shows the error color).
  if (g_revert_slider && [name hasSuffix:@"APSKExpressiveSlider"]) return view;
  for (NSView *subview in [view subviews]) {
    NSView *found = first_switch(subview);
    if (found) return found;
  }
  return nil;
}

// The drawn checkbox (SwiftKit's APSKDrawnCheckbox, a Swift class whose
// runtime name carries its module) of a toggle with the checkbox style.
static NSView *first_drawn_checkbox(NSView *view) {
  if ([view isKindOfClass:[NSButton class]] && [NSStringFromClass([view class]) hasSuffix:@"APSKDrawnCheckbox"]) return view;
  for (NSView *subview in [view subviews]) {
    NSView *found = first_drawn_checkbox(subview);
    if (found) return found;
  }
  return nil;
}

// The check mark: the shape layer inside the checkbox's box layer.
static CAShapeLayer *first_mark_layer(CALayer *layer) {
  for (CALayer *sublayer in [layer sublayers]) {
    if ([sublayer isKindOfClass:[CAShapeLayer class]]) return (CAShapeLayer *)sublayer;
    CAShapeLayer *found = first_mark_layer(sublayer);
    if (found) return found;
  }
  return nil;
}

// Where taps land across the tapped control: odd taps at *first*, even at
// *second*, as fractions of its width (0.5 and 0.5 by default, its center).
void probe_set_click_fractions(double first, double second) {
  g_click_fractions[0] = first;
  g_click_fractions[1] = second;
}

void probe_set_targets(void *target, void *result_target) {
  [[g_win contentView] layoutSubtreeIfNeeded];
  NSView *v = (__bridge NSView *)target;
  g_target = v;
  // A toggle is clicked on its switch, not its label; the revert watch reads
  // the switch (its knob) and its well (the error mark). A toggle with the
  // checkbox style is clicked on its box; the watch reads the checkbox (its
  // red border) and its mark (the mark's ink).
  NSView *toggle_switch = first_switch(v);
  NSView *checkbox = toggle_switch ? nil : first_drawn_checkbox(v);
  CAShapeLayer *mark = checkbox ? first_mark_layer([checkbox layer]) : nil;
  g_revert_switch = toggle_switch;
  g_revert_checkbox = mark ? checkbox : nil;
  g_revert_mark = mark;
  g_revert_well = toggle_switch ? [toggle_switch superview] : g_revert_checkbox;
  NSRect r;
  if (g_revert_mark) {
    CALayer *box = [g_revert_mark superlayer];
    NSRect in_checkbox = NSRectFromCGRect([[checkbox layer] convertRect:[box bounds] fromLayer:box]);
    r = [checkbox convertRect:in_checkbox toView:nil];
  } else {
    NSView *click_view = toggle_switch ? toggle_switch : v;
    r = [click_view convertRect:[click_view bounds] toView:nil];
  }
  g_click_pt = NSMakePoint(NSMidX(r), NSMidY(r));
  g_click_rect = r;
  fprintf(stderr, "[probe] target %s frame=(%.0f,%.0f %.0fx%.0f)\n",
          [NSStringFromClass([v class]) UTF8String], r.origin.x, r.origin.y, r.size.width, r.size.height);
  g_result_target = result_target ? (__bridge NSView *)result_target : nil;
}

// Effect rows: SwiftKit calls these after it sends a control state to the
// effects on a layer, and for each animation they started for it; only the
// tapped control's layer is marked.
typedef void (*ProbeStateListener)(void *layer, int32_t state);
typedef void (*ProbeMotionListener)(void *layer, int32_t state, double seconds);
extern void apsk_effect_set_state_listener(ProbeStateListener listener);
extern void apsk_effect_set_motion_listener(ProbeMotionListener listener);

static int is_target_layer(void *layer) {
  return g_target && layer == (__bridge void *)[g_target layer];
}
static void effect_state_received(void *layer, int32_t state) {
  if (is_target_layer(layer)) probe_mark(K_EFFECT_STATE, state);
}
static void effect_motion_started(void *layer, int32_t state, double seconds) {
  if (is_target_layer(layer)) probe_mark(K_EFFECT_MOTION, (int64_t)llround(seconds * 1e6));
}
void probe_watch_effect_states(void) {
  apsk_effect_set_state_listener(effect_state_received);
  apsk_effect_set_motion_listener(effect_motion_started);
}

// Hover rows: the tracking area SwiftKit put on the tapped control for its
// effects (EffectsPlatform.swift, userInfo apsk = effect-hover). A posted
// mouse-moved event does not reach tracking areas, so the probe posts the
// enter and exit events AppKit would make, addressed to that area.
static NSTrackingArea *effect_hover_area(void) {
  for (NSTrackingArea *area in [g_target trackingAreas])
    if ([[area userInfo][@"apsk"] isEqual:@"effect-hover"]) return area;
  return nil;
}
static void post_hover(NSEventType type) {
  if (type == NSEventTypeMouseEntered) probe_mark(K_HOVER_POST, 0);
  NSPoint point = g_click_pt;
  NSInteger window_number = [g_win windowNumber];
  dispatch_async(dispatch_get_main_queue(), ^{
    NSTrackingArea *area = effect_hover_area();
    if (!area) return;
    NSEvent *e = [NSEvent enterExitEventWithType:type location:point modifierFlags:0
                                       timestamp:[[NSProcessInfo processInfo] systemUptime]
                                    windowNumber:window_number context:nil eventNumber:0
                                  trackingNumber:(NSInteger)(__bridge void *)area userData:NULL];
    [NSApp postEvent:e atStart:NO];
  });
}

// Action rows: watch the target for the busy look after each mouse-up, and
// the result label for the outcome.
void probe_watch_action(void) {
  g_watch_busy = 1;
  g_watches_result = 1;
}

// The toggle_failure row: watch the switch from the end of each action's
// work (Crystal's mark of kind *work_end_kind*) for the error mark and the
// knob's slide back (README, "The revert after a failed action").
void probe_watch_revert(int32_t work_end_kind) {
  atomic_store(&g_work_end_kind, work_end_kind);
  g_watch_revert = 1;
}

// Screen-changing rows: watch the result label from each mouse-up for the
// change the tap makes (no busy look to find).
void probe_watch_result(void) {
  g_watches_result = 1;
}

// Records the click time on the background thread (the moment a person
// clicks), then posts the event from the main queue. A post from a
// background thread is not dequeued until the main run loop next wakes for
// another reason (up to one display-link tick on an idle app), a harness
// delay a real click does not have; posting on the main queue wakes the loop
// at once when it is idle, and waits behind whatever holds the main thread
// when it is busy, which is the wait a real click sees.
static void post_mouse(NSEventType type) {
  probe_mark(type == NSEventTypeLeftMouseDown ? K_MD_POST : K_MU_POST, 0);
  if (type == NSEventTypeLeftMouseDown) {
    double fraction = g_click_fractions[g_clicks_posted % 2];
    g_down_pt = NSMakePoint(NSMinX(g_click_rect) + NSWidth(g_click_rect) * fraction, NSMidY(g_click_rect));
    g_clicks_posted++;
  }
  NSPoint point = g_down_pt;
  NSInteger window_number = [g_win windowNumber];
  dispatch_async(dispatch_get_main_queue(), ^{
    NSEvent *e = [NSEvent mouseEventWithType:type location:point modifierFlags:0
                                   timestamp:[[NSProcessInfo processInfo] systemUptime]
                                windowNumber:window_number context:nil
                                 eventNumber:0 clickCount:1 pressure:(type == NSEventTypeLeftMouseDown ? 1.0 : 0.0)];
    [NSApp postEvent:e atStart:NO];
    // The click is in AppKit's event queue: what follows until its dispatch
    // is AppKit's (frame-held clicks, tap_latency_analysis.rb).
    probe_mark(type == NSEventTypeLeftMouseDown ? K_MD_QUEUED : K_MU_QUEUED, 0);
  });
}

// The warm-up click: an AppKit window takes the first click after it is
// shown as activation only (an NSButton does not accept the first mouse), and
// that first click pays the activation work. One click near the window's
// bottom-left corner (4, 4 in window coordinates), on a row's leading label
// and away from the measured control, before the first measured tap, takes both; it is not marked, and
// the event monitor skips it.
static _Atomic int g_warming_up = 0;
static void post_warm_up_click(void) {
  atomic_store(&g_warming_up, 1);
  NSInteger window_number = [g_win windowNumber];
  NSEventType types[2] = {NSEventTypeLeftMouseDown, NSEventTypeLeftMouseUp};
  for (int i = 0; i < 2; i++) {
    NSEventType type = types[i];
    dispatch_async(dispatch_get_main_queue(), ^{
      NSEvent *e = [NSEvent mouseEventWithType:type location:NSMakePoint(4, 4) modifierFlags:0
                                     timestamp:[[NSProcessInfo processInfo] systemUptime]
                                  windowNumber:window_number context:nil
                                   eventNumber:0 clickCount:1 pressure:(type == NSEventTypeLeftMouseDown ? 1.0 : 0.0)];
      [NSApp postEvent:e atStart:NO];
    });
    usleep(80 * 1000);
  }
  // The event monitor clears the flag when it sees the warm-up's own
  // mouse-up, so no measured tap posts before both events are dispatched.
  for (int i = 0; i < 300 && atomic_load(&g_warming_up); i++) usleep(10 * 1000);
  if (atomic_load(&g_warming_up)) {
    fprintf(stderr, "probe: the warm-up click's mouse-up was not dispatched within 3 s\n");
    atomic_store(&g_warming_up, 0);
  }
}

// second_tap_ms > 0: each cycle clicks again that long after its first click
// (the second tap lands while the first tap's action is still running).
// hovers: the pointer arrives on the control HOVER_LEAD_MS before each
// mouse-down and leaves HOVER_TAIL_MS after the mouse-up.
#define HOVER_LEAD_MS 120
#define HOVER_TAIL_MS 60
typedef struct { int count; double interval_ms; double hold_ms; double start_delay_ms; double second_tap_ms; int hovers; } ClickPlan;
static ClickPlan g_plan;
static void (*g_done_cb)(void) = NULL;

// The settle wait. On macOS 26, while the app has a display update pending
// (a control's motion driven from the main thread, such as an NSSwitch's
// slide, which keeps the main run loop turning every frame for about 1.2 s
// after each state change), AppKit's update cycle holds a queued click until
// the display's next submission deadline: 0 to 17 ms with the main thread
// idle. A click posted at a fixed time could land in that motion or just
// after it, and a row's input-queue gates split between runs on identical
// code (the toggle_failure row, view-layer phase 3 lane investigation). So,
// on a row that sets PROBE_SETTLE (rows that tap seconds apart, meant to
// start each cycle on an idle app), each cycle waits from its scheduled time
// until the main run loop has slept
// for SETTLE_QUIET_MS (one and a half frames at 60 Hz, so a loop driven by
// every vsync never reads as settled), then, if it had to wait, for a fresh
// random part of a frame so posts do not lock to vsync, and checks again.
// The wait is marked (K_SETTLE) before the cycle's first event and is not
// part of the input latency, which starts at the click's own stamp. A loop
// still turning after SETTLE_CAP_MS posts anyway, marked as unsettled.
// Clicks meant to land during motion (a row's second click, second_tap_ms)
// do not wait. Rows that tap every few hundred milliseconds keep the fixed
// clock: a change that keeps the main run loop turning longer after a tap
// puts their next click into that motion, which their gates should see.
#define SETTLE_QUIET_MS 25
#define SETTLE_CAP_MS 1500
static int g_settles = 0;
void probe_set_settle(int settles) { g_settles = settles; }

static int main_loop_settled(uint64_t now) {
  if (atomic_load(&g_loop_in_pass)) return 0;
  uint64_t ended = atomic_load(&g_loop_pass_ended_at);
  return now > ended && now - ended >= (uint64_t)SETTLE_QUIET_MS * 1000000ull; // a pass that ended after `now` was read is not settled
}

static uint64_t settle_before(uint64_t at) {
  while (probe_now_ns() < at) usleep(200);
  if (!g_settles) return at;
  uint64_t started = probe_now_ns(), now = started;
  int settled = 1;
  while (!main_loop_settled(now)) {
    if (now - started >= (uint64_t)SETTLE_CAP_MS * 1000000ull) { settled = 0; break; }
    usleep(500);
    now = probe_now_ns();
    if (main_loop_settled(now)) {
      uint64_t phase = now + (uint64_t)arc4random_uniform(17000000);
      while (probe_now_ns() < phase) usleep(200);
      now = probe_now_ns();
    }
  }
  int64_t waited_us = (int64_t)((now - started) / 1000);
  probe_mark(K_SETTLE, settled ? waited_us : -waited_us - 1);
  return now;
}

static void *click_thread(void *arg) {
  usleep((useconds_t)(g_plan.start_delay_ms * 1000));
  post_warm_up_click();
  uint64_t base = probe_now_ns() + (g_plan.hovers ? (uint64_t)(HOVER_LEAD_MS * 1e6) : 0);
  uint64_t previous_at = 0;
  for (int i = 0; i < g_plan.count; i++) {
    // A settle row counts each interval from the previous cycle's actual
    // start, so a wait never carries into the next cycle (when a control's
    // motion outlasts the interval, as the switch's revert does on macOS 27,
    // fixed times would push every later wait to the cap). Other rows keep
    // fixed times.
    uint64_t scheduled = (g_settles && i > 0) ? previous_at + (uint64_t)(g_plan.interval_ms * 1e6)
                                              : base + (uint64_t)(i * g_plan.interval_ms * 1e6);
    uint64_t at = scheduled + (uint64_t)arc4random_uniform(17000000); // jitter so taps do not phase-lock to vsync
    // The cycle starts once the main run loop has settled: at the pointer's
    // arrival on hover rows (the click then follows HOVER_LEAD_MS later, in
    // whatever motion the hover starts, as a person's click would), else at
    // the click.
    if (g_plan.hovers) {
      uint64_t arrive = settle_before(at - (uint64_t)(HOVER_LEAD_MS * 1e6));
      at = arrive + (uint64_t)(HOVER_LEAD_MS * 1e6);
      post_hover(NSEventTypeMouseEntered);
    } else {
      at = settle_before(at);
    }
    while (probe_now_ns() < at) usleep(200);
    previous_at = at;
    post_mouse(NSEventTypeLeftMouseDown);
    uint64_t up = at + (uint64_t)(g_plan.hold_ms * 1e6);
    while (probe_now_ns() < up) usleep(200);
    post_mouse(NSEventTypeLeftMouseUp);
    if (g_plan.hovers) {
      uint64_t leave = up + (uint64_t)(HOVER_TAIL_MS * 1e6);
      while (probe_now_ns() < leave) usleep(200);
      post_hover(NSEventTypeMouseExited);
    }
    if (g_plan.second_tap_ms > 0) {
      uint64_t again = at + (uint64_t)(g_plan.second_tap_ms * 1e6);
      while (probe_now_ns() < again) usleep(200);
      post_mouse(NSEventTypeLeftMouseDown);
      uint64_t again_up = again + (uint64_t)(g_plan.hold_ms * 1e6);
      while (probe_now_ns() < again_up) usleep(200);
      post_mouse(NSEventTypeLeftMouseUp);
    }
  }
  usleep(1500 * 1000);
  dispatch_async(dispatch_get_main_queue(), ^{ if (g_done_cb) g_done_cb(); });
  return NULL;
}

// The display link's own thread: its run loop only services the link.
static NSRunLoop *g_link_loop;
static _Atomic int g_link_loop_ready = 0;
static void *display_link_thread(void *arg) {
  @autoreleasepool {
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    [loop addPort:[NSMachPort port] forMode:NSDefaultRunLoopMode];
    g_link_loop = loop;
    atomic_store(&g_link_loop_ready, 1);
    [loop run];
  }
  return NULL;
}

void probe_start(int count, double interval_ms, double hold_ms, double second_tap_ms, int watch_pixels, int hovers, void (*done)(void)) {
  g_plan.count = count; g_plan.interval_ms = interval_ms; g_plan.hold_ms = hold_ms; g_plan.second_tap_ms = second_tap_ms;
  g_plan.hovers = hovers;
  g_plan.start_delay_ms = 1200; g_done_cb = done;

  CFRunLoopObserverRef o = CFRunLoopObserverCreate(NULL, kCFRunLoopAfterWaiting | kCFRunLoopBeforeWaiting,
                                                   true, LONG_MAX, observer_cb, NULL);
  CFRunLoopAddObserver(CFRunLoopGetMain(), o, kCFRunLoopCommonModes);

  g_ticker = [ProbeTicker new];
  g_link = [g_win displayLinkWithTarget:g_ticker selector:@selector(tick:)]; // the window outlives every rerender
  pthread_t link_thread; pthread_create(&link_thread, NULL, display_link_thread, NULL); pthread_detach(link_thread);
  while (!atomic_load(&g_link_loop_ready)) usleep(1000);
  [g_link addToRunLoop:g_link_loop forMode:NSDefaultRunLoopMode];
  CFRunLoopWakeUp([g_link_loop getCFRunLoop]);

  [NSEvent addLocalMonitorForEventsMatchingMask:(NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp | NSEventMaskMouseEntered | NSEventMaskMouseExited)
                                        handler:^NSEvent *(NSEvent *e) {
    if (e.type == NSEventTypeMouseEntered || e.type == NSEventTypeMouseExited) {
      // Only the probe's own enter events for the effect's tracking area.
      if (e.type == NSEventTypeMouseEntered && [[[e trackingArea] userInfo][@"apsk"] isEqual:@"effect-hover"]) {
        probe_mark(K_HOVER_DISPATCH, 0);
        g_hover_rest_luma = view_luma(g_target); g_hover_watch = 1;
      }
      return e;
    }
    if (atomic_load(&g_warming_up)) {
      if (e.type == NSEventTypeLeftMouseUp) atomic_store(&g_warming_up, 0);
      return e;
    }
    probe_mark(e.type == NSEventTypeLeftMouseDown ? K_MD_DISPATCH : K_MU_DISPATCH, 0);
    if (watch_pixels) {
      // Watch from mouse-down until the pressed pixels appear; mouse-up ends
      // the watch, so a press that never shows is recorded as no pixel change.
      if (e.type == NSEventTypeLeftMouseDown) {
        g_downs_seen++;
        if (g_downs_seen == g_capture_tap) {
          g_capturing = 1; g_capture_start = probe_now_ns(); g_capture_last = 0;
          capture_frame(g_capture_start);
        }
        g_hover_watch = 0; // a hover look that has not shown by the press never did
        g_rest_luma = view_luma(g_target); g_pixel_watch = 1;
        if (g_revert_switch) g_knob_rest = knob_look();
        // The label's ink at rest: the most seen at any mouse-down, since a
        // tap can land while the control still shows the last check mark.
        if (g_watch_busy) {
          long ink = label_ink(g_target); if (ink > g_rest_ink) g_rest_ink = ink; g_busy_watch = 0;
          if (g_busy_coverage) { long covered = view_coverage(g_target); if (covered > g_rest_coverage) g_rest_coverage = covered; }
        }
      } else {
        // A switch keeps the watch past mouse-up until its knob changes: its
        // held look can start after an 80 ms click (macOS 27), and the flip
        // follows the mouse-up. The next mouse-down starts a new watch.
        if (!g_revert_switch) g_pixel_watch = 0;
        if (g_watch_busy) g_busy_watch = 1;
        if (g_watches_result && g_result_target) { g_result_rest_fp = view_fingerprint(g_result_target); g_result_watch = 1; }
        if (g_watch_revert && (g_revert_switch || g_revert_mark)) {
          // The knob's place (or the mark's ink) before the outcome, 450 ms
          // after mouse-up: the flip's own slide (about 290 ms) or the
          // mark's draw-in (240 ms) has ended, and the row's work (600 ms)
          // is still running. The read runs on the main queue,
          // inside a pass, once a tap. It runs on a strict timer with 1 ms
          // leeway (the pattern APSKActionPhaseState.arm uses): a plain
          // dispatch_after was coalesced about 150 ms late on m4-mini-02,
          // onto the work end. The watch is gated on this tap's mouse-up,
          // not on the read's own clock, so a late read still watches this
          // tap; a read that runs after the work ended writes
          // K_REVERT_LATE_READ, since its place may already be the outcome's.
          g_revert_done = 1; g_knob_moved = 0; g_error_seen = 0; g_knob_before = -1;
          g_revert_mouse_up_at = probe_now_ns();
          if (g_revert_read_timer) dispatch_source_cancel(g_revert_read_timer);
          dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, DISPATCH_TIMER_STRICT, dispatch_get_main_queue());
          dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC), DISPATCH_TIME_FOREVER, 1 * NSEC_PER_MSEC);
          dispatch_source_set_event_handler(timer, ^{
            dispatch_source_cancel(timer);
            if (g_revert_read_timer == timer) g_revert_read_timer = nil;
            // The work end is loaded before the read time, so a work end
            // stamped in between cannot make the delay negative.
            uint64_t ended = atomic_load(&g_work_ended_at), read_at = probe_now_ns();
            g_knob_before = revert_reading();
            g_red_before = error_red_pixels();
            if (ended > g_revert_mouse_up_at) probe_mark(K_REVERT_LATE_READ, (int64_t)((read_at - ended) / 1000));
            g_revert_done = 0;
          });
          g_revert_read_timer = timer;
          dispatch_resume(timer);
        }
      }
    }
    return e;
  }];

  pthread_t t; pthread_create(&t, NULL, click_thread, NULL); pthread_detach(t);
}

// Re-read the target's rest luma (after a rerender replaced the view).
void probe_reset_rest(void) { g_rest_luma = -1; }

void probe_dump(const char *path) {
  atomic_store(&g_stopped, 1);
  while (atomic_load(&g_writing) > 0) usleep(100);
  FILE *f = fopen(path, "w");
  uint64_t n = atomic_load(&g_n); if (n > CAP) n = CAP;
  for (uint64_t i = 0; i < n; i++) fprintf(f, "%d %llu %lld\n", g_rows[i].kind, g_rows[i].t, g_rows[i].v);
  fclose(f);
}

void probe_run_app(void) { [NSApp run]; }

// --- Visible-rows scroll drive ----------------------------------------------
// The visible-rows row's tap: moves the scroll view enclosing *view* (the
// probe screen's own list) one *step* of a walk to the end of its content
// and back (0, 1, ..., n, n-1, ..., 0), in 8 steps on successive display
// frames (about 133 ms, ease out), so visible-row mounting runs on each
// frame of the scroll and the scroll ends well before the next click (taps
// are 300 ms apart). Lane code only: the library holds no display link.
// A tap whose walk target is where the list already is (the 40-row poster
// runs met this on the tap after a turnaround) scrolls one step on from
// there instead (down the list, or up from its end), so every tap scrolls.
// A scroll still running from the previous tap stops where it is first, so
// two never move the list at once. Each drive marks its start and target,
// and either case above.
// Returns 1 (drove) when the tap scrolls, -1 when the list has nowhere to
// move, and 0 when *view* is not inside a scroll view (`EffectRow::DriveStatus`).

static const int kProbeScrollSteps = 8;          // 8 frames, about 133 ms at 60 Hz

// The offset of the visible rect from the top of the document view.
static double probe_scroll_offset_from_top(NSScrollView *scroll) {
    NSClipView *clip = scroll.contentView;
    NSView *document = scroll.documentView;
    if (document.isFlipped) return clip.bounds.origin.y;
    return NSHeight(document.frame) - NSHeight(clip.bounds) - clip.bounds.origin.y;
}

static void probe_scroll_to_offset_from_top(NSScrollView *scroll, double offset) {
    NSClipView *clip = scroll.contentView;
    NSView *document = scroll.documentView;
    double y = document.isFlipped ? offset : NSHeight(document.frame) - NSHeight(clip.bounds) - offset;
    [clip scrollToPoint:NSMakePoint(clip.bounds.origin.x, y)];
    [scroll reflectScrolledClipView:clip];
}

// Steps the running scroll on the window's display frames, on the main run
// loop in its common modes: an NSTimer in the default mode fired only 1-3 of
// its 8 steps in 300 ms on m4-mini-01's poster runs (marks 44), so the list
// barely moved there.
@interface ProbeScrollStepper : NSObject
@property (nonatomic, weak) NSScrollView *scroll;
@property (nonatomic) double start;
@property (nonatomic) double target;
@property (nonatomic) int frame;
@property (nonatomic, strong) id link;
- (void)step:(id)link;
- (void)stop;
@end

static ProbeScrollStepper *g_scroll_stepper = nil;   // the running scroll, main thread only

@implementation ProbeScrollStepper
- (void)step:(id)link {
    NSScrollView *scroll = self.scroll;
    if (scroll == nil) { [self stop]; return; }
    self.frame += 1;
    double t = (double)self.frame / kProbeScrollSteps;
    double eased = 1.0 - (1.0 - t) * (1.0 - t);   // ease out
    probe_scroll_to_offset_from_top(scroll, self.start + (self.target - self.start) * eased);
    if (self.frame >= kProbeScrollSteps) {
        probe_mark(K_SCROLL_END, (int64_t)llround(probe_scroll_offset_from_top(scroll) * 1000.0));
        [self stop];
    }
}
- (void)stop {
    [self.link invalidate];
    self.link = nil;
    if (g_scroll_stepper == self) g_scroll_stepper = nil;
}
@end

static int64_t thousandths(double offset) { return (int64_t)llround(offset * 1000.0); }

int32_t probe_scroll_list_step(void *view, int32_t tap_number, double step) {
    NSScrollView *scroll = ((__bridge NSView *)view).enclosingScrollView;
    if (scroll == nil || scroll.documentView == nil || step <= 0) return 0;
    if (g_scroll_stepper != nil) {
        probe_mark(K_SCROLL_IN_FLIGHT, kProbeScrollSteps - g_scroll_stepper.frame);
        [g_scroll_stepper stop];
    }
    double range = MAX(NSHeight(scroll.documentView.frame) - NSHeight(scroll.contentView.bounds), 0);
    int steps_each_way = MAX((int)(range / step), 1);
    int period = steps_each_way * 2;
    int phase = ((tap_number % period) + period) % period;
    int walk = phase <= period / 2 ? phase : period - phase;
    double target = MIN(walk * step, range);
    double start = probe_scroll_offset_from_top(scroll);
    probe_mark(K_SCROLL_START, thousandths(start));
    if (fabs(target - start) < 0.5) {
        probe_mark(K_SCROLL_RETARGET, thousandths(target));
        target = start + step <= range + 0.5 ? MIN(start + step, range) : MAX(start - step, 0);
        if (fabs(target - start) < 0.5) return -1;
    }
    probe_mark(K_SCROLL_TARGET, thousandths(target));
    ProbeScrollStepper *stepper = [ProbeScrollStepper new];
    stepper.scroll = scroll;
    stepper.start = start;
    stepper.target = target;
    stepper.link = [scroll.window displayLinkWithTarget:stepper selector:@selector(step:)];
    [stepper.link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    g_scroll_stepper = stepper;
    return 1;
}
