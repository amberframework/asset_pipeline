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
//     (rest is read at mouse-down dispatch, so it is the look just before the press),
//   * for action rows: the first pass after mouse-up in which the target's
//     label ink (pixels that stand out from the bezel: the label's text) has
//     fallen under 40% of its rest amount, which is the busy look (a spinner
//     in place of the label; the release animation keeps the text), and
//     the first pass after mouse-up whose result label pixels changed,
//   * marks written by Crystal (action start/end, rerender start/end, GC).
//
// Synthetic clicks are stamped by a background thread at fixed wall-clock
// times and posted from the main queue, so a busy main thread shows up as
// queued input latency, the way a person's real click would wait.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <mach/mach_time.h>
#include <stdatomic.h>
#include <pthread.h>
#include <unistd.h>

enum {
  K_ITER_START = 1, K_ITER_END = 2, K_VSYNC = 3,
  K_MD_POST = 10, K_MD_DISPATCH = 11, K_MU_POST = 12, K_MU_DISPATCH = 13,
  K_PRESS_PIXELS = 14, K_BUSY_PIXELS = 15, K_RESULT_PIXELS = 16,
  K_FIRST_MOUNT_LAID_OUT = 17,
  // 20..39 reserved for Crystal marks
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
void probe_mark(int32_t kind, int64_t v) {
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
static int g_pixel_watch = 0;     // 1 = watching for the pressed pixels
static double g_rest_luma = -1;

// A coarse picture of a view: mean luma of each cell of an 8 x 4 grid. The
// result label's change is its largest cell change.
#define FP_COLS 8
#define FP_ROWS 4
#define FP_CELLS (FP_COLS * FP_ROWS)
#define FP_THRESHOLD 6.0
typedef struct { int valid; double cell[FP_CELLS]; } Fingerprint;
static int g_watch_busy = 0;      // 1 = this row looks for the busy look
static int g_busy_watch = 0;      // watching from mouse-up for the busy look
static int g_result_watch = 0;    // watching from mouse-up for the result label to change
static Fingerprint g_result_rest_fp;
static long g_rest_ink = 0;
#define BUSY_INK_FRACTION 0.4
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

static double fingerprint_distance(Fingerprint a, Fingerprint b) {
  if (!a.valid || !b.valid) return 0;
  double largest = 0;
  for (int i = 0; i < FP_CELLS; i++) { double d = fabs(a.cell[i] - b.cell[i]); if (d > largest) largest = d; }
  return largest;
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

static void observer_cb(CFRunLoopObserverRef o, CFRunLoopActivity a, void *info) {
  if (a == kCFRunLoopAfterWaiting) {
    probe_mark(K_ITER_START, 0);
  } else if (a == kCFRunLoopBeforeWaiting) {
    probe_mark(K_ITER_END, 0);
    if (g_pixel_watch && g_target) {
      double l = view_luma(g_target);
      if (g_pixel_watch == 1 && fabs(l - g_rest_luma) > 1.0) {
        probe_mark(K_PRESS_PIXELS, (int64_t)(l * 1000)); g_pixel_watch = 0;
      }
    }
    if (g_busy_watch && g_target) {
      long ink = label_ink(g_target);
      if (g_rest_ink > 0 && ink < (long)(g_rest_ink * BUSY_INK_FRACTION)) {
        probe_mark(K_BUSY_PIXELS, ink); g_busy_watch = 0;
      }
    }
    if (g_capturing) {
      uint64_t now = probe_now_ns();
      if (now - g_capture_start > 1800000000ull) g_capturing = 0;
      else if (now - g_capture_last >= 16000000ull) { g_capture_last = now; capture_frame(now); }
    }
    if (g_result_watch && g_result_target) {
      double changed = fingerprint_distance(view_fingerprint(g_result_target), g_result_rest_fp);
      if (changed > FP_THRESHOLD) { probe_mark(K_RESULT_PIXELS, (int64_t)(changed * 1000)); g_result_watch = 0; }
    }
  }
}

void *probe_create_window(double w, double h) {
  NSApplication *app = [NSApplication sharedApplication];
  [app setActivationPolicy:NSApplicationActivationPolicyRegular];
  g_win = [[NSWindow alloc] initWithContentRect:NSMakeRect(80, 80, w, h)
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

void probe_set_targets(void *target, void *result_target) {
  [[g_win contentView] layoutSubtreeIfNeeded];
  NSView *v = (__bridge NSView *)target;
  g_target = v;
  NSRect r = [v convertRect:[v bounds] toView:nil];
  g_click_pt = NSMakePoint(NSMidX(r), NSMidY(r));
  fprintf(stderr, "[probe] target %s frame=(%.0f,%.0f %.0fx%.0f)\n",
          [NSStringFromClass([v class]) UTF8String], r.origin.x, r.origin.y, r.size.width, r.size.height);
  g_result_target = result_target ? (__bridge NSView *)result_target : nil;
}

// Action rows: watch the target for the busy look after each mouse-up, and
// the result label for the outcome.
void probe_watch_action(void) {
  g_watch_busy = 1;
  g_watches_result = 1;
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
  NSPoint point = g_click_pt;
  NSInteger window_number = [g_win windowNumber];
  dispatch_async(dispatch_get_main_queue(), ^{
    NSEvent *e = [NSEvent mouseEventWithType:type location:point modifierFlags:0
                                   timestamp:[[NSProcessInfo processInfo] systemUptime]
                                windowNumber:window_number context:nil
                                 eventNumber:0 clickCount:1 pressure:(type == NSEventTypeLeftMouseDown ? 1.0 : 0.0)];
    [NSApp postEvent:e atStart:NO];
  });
}

// second_tap_ms > 0: each cycle clicks again that long after its first click
// (the second tap lands while the first tap's action is still running).
typedef struct { int count; double interval_ms; double hold_ms; double start_delay_ms; double second_tap_ms; } ClickPlan;
static ClickPlan g_plan;
static void (*g_done_cb)(void) = NULL;

static void *click_thread(void *arg) {
  usleep((useconds_t)(g_plan.start_delay_ms * 1000));
  uint64_t base = probe_now_ns();
  for (int i = 0; i < g_plan.count; i++) {
    uint64_t at = base + (uint64_t)(i * g_plan.interval_ms * 1e6) + (uint64_t)arc4random_uniform(17000000); // jitter so taps do not phase-lock to vsync
    while (probe_now_ns() < at) usleep(200);
    post_mouse(NSEventTypeLeftMouseDown);
    uint64_t up = at + (uint64_t)(g_plan.hold_ms * 1e6);
    while (probe_now_ns() < up) usleep(200);
    post_mouse(NSEventTypeLeftMouseUp);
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

void probe_start(int count, double interval_ms, double hold_ms, double second_tap_ms, int watch_pixels, void (*done)(void)) {
  g_plan.count = count; g_plan.interval_ms = interval_ms; g_plan.hold_ms = hold_ms; g_plan.second_tap_ms = second_tap_ms;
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

  [NSEvent addLocalMonitorForEventsMatchingMask:(NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp)
                                        handler:^NSEvent *(NSEvent *e) {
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
        g_rest_luma = view_luma(g_target); g_pixel_watch = 1;
        // The label's ink at rest: the most seen at any mouse-down, since a
        // tap can land while the control still shows the last check mark.
        if (g_watch_busy) { long ink = label_ink(g_target); if (ink > g_rest_ink) g_rest_ink = ink; g_busy_watch = 0; }
      } else {
        g_pixel_watch = 0;
        if (g_watch_busy) g_busy_watch = 1;
        if (g_watches_result && g_result_target) { g_result_rest_fp = view_fingerprint(g_result_target); g_result_watch = 1; }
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
