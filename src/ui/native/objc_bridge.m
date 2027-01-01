// objc_bridge.m — Type-safe ObjC message send wrappers for ARM64
//
// On ARM64 (AAPCS64), objc_msgSend's variadic C signature cannot be called
// directly when floating-point arguments must land in d-registers.  Each
// wrapper casts objc_msgSend to the exact function-pointer type so the
// compiler places arguments in the correct registers.
//
// CGRect is a Homogeneous Floating-point Aggregate (HFA) with 4 doubles,
// passed in d0-d3 on ARM64.
//
// Memory management: This bridge does NOT use ARC.  Crystal's NativeHandle
// with ReleaseStrategy manages all object lifetimes.  Raw void* pointers
// are simply cast to/from id for the message send and back.
//
// Cross-platform: this same source file is compiled for both macOS (AppKit)
// and iOS (UIKit) by conditioning on TARGET_OS_IPHONE vs TARGET_OS_OSX.
// CGRect is used internally so the struct layout is identical on both.
//
// This is the core of the bridge: the views every renderer needs. Features
// that need another framework live in their own source, so an app only
// links the frameworks of the features it uses:
//
//   objc_bridge_web_view.m       WebKit
//   objc_bridge_map_view.m       MapKit, CoreLocation
//   objc_bridge_video_player.m   AVKit, AVFoundation
//   objc_bridge_notifications.m  UserNotifications
//   objc_bridge_app_shell.m      menu bar, status item, status bar, window
//                                configuration, home screen quick actions
//
// Each Crystal `lib` that binds these functions carries the matching
// `@[Link(framework: ...)]` annotations. Build every source for a platform
// into one static archive with scripts/build_native_bridge.rb; the linker
// then pulls only the members the app's code calls.

#include "objc_bridge_internal.h"
#import <QuartzCore/QuartzCore.h>

// ============================================================
// Section 1: Basic message sends (integer / pointer arguments)
// ============================================================

// (id, SEL) -> id
void *objc_send(void *obj, void *sel) {
    return ((id (*)(id, SEL))objc_msgSend)((id)obj, sel);
}

// (id, SEL, id) -> id
void *objc_send_id(void *obj, void *sel, void *arg) {
    return ((id (*)(id, SEL, id))objc_msgSend)((id)obj, sel, (id)arg);
}

// (id, SEL, id, id) -> id
void *objc_send_id_id(void *obj, void *sel, void *arg1, void *arg2) {
    return ((id (*)(id, SEL, id, id))objc_msgSend)(
        (id)obj, sel, (id)arg1, (id)arg2);
}

// (id, SEL, id, id, id) -> id
void *objc_send_id_id_id(void *obj, void *sel, void *arg1, void *arg2, void *arg3) {
    return ((id (*)(id, SEL, id, id, id))objc_msgSend)(
        (id)obj, sel, (id)arg1, (id)arg2, (id)arg3);
}

// (id, SEL, BOOL) -> void
void objc_send_bool(void *obj, void *sel, int val) {
    ((void (*)(id, SEL, BOOL))objc_msgSend)((id)obj, sel, (BOOL)val);
}

// (id, SEL, NSInteger) -> id
void *objc_send_long(void *obj, void *sel, long long val) {
    return ((id (*)(id, SEL, NSInteger))objc_msgSend)((id)obj, sel, (NSInteger)val);
}

// (id, SEL, NSUInteger) -> id
void *objc_send_ulong(void *obj, void *sel, unsigned long long val) {
    return ((id (*)(id, SEL, NSUInteger))objc_msgSend)((id)obj, sel, (NSUInteger)val);
}

// (id, SEL, id) -> void
void objc_send_void_id(void *obj, void *sel, void *arg) {
    ((void (*)(id, SEL, id))objc_msgSend)((id)obj, sel, (id)arg);
}

// (id, SEL, SEL) -> void
void objc_send_sel(void *obj, void *sel, void *arg) {
    ((void (*)(id, SEL, SEL))objc_msgSend)((id)obj, sel, (SEL)arg);
}

// (id, SEL, id, NSInteger) -> id
void *objc_send_id_long(void *obj, void *sel, void *arg1, long long arg2) {
    return ((id (*)(id, SEL, id, NSInteger))objc_msgSend)(
        (id)obj, sel, (id)arg1, (NSInteger)arg2);
}

// (id, SEL, id, id, NSInteger) -> id
// Used on iOS for e.g. alertControllerWithTitle:message:preferredStyle:.
void *objc_send_id_id_long(void *obj, void *sel, void *arg1, void *arg2, long long arg3) {
    return ((id (*)(id, SEL, id, id, NSInteger))objc_msgSend)(
        (id)obj, sel, (id)arg1, (id)arg2, (NSInteger)arg3);
}

// ============================================================
// Section 2: Double / float register sends
// ============================================================

// (id, SEL, CGFloat) -> void
void objc_send_1d(void *obj, void *sel, double d0) {
    ((void (*)(id, SEL, CGFloat))objc_msgSend)((id)obj, sel, (CGFloat)d0);
}

// (id, SEL, CGFloat) -> id
void *objc_send_1d_ret_id(void *obj, void *sel, double d0) {
    return ((id (*)(id, SEL, CGFloat))objc_msgSend)((id)obj, sel, (CGFloat)d0);
}

// (id, SEL, CGFloat, CGFloat) -> id
void *objc_send_2d_ret_id(void *obj, void *sel, double d0, double d1) {
    return ((id (*)(id, SEL, CGFloat, CGFloat))objc_msgSend)(
        (id)obj, sel, (CGFloat)d0, (CGFloat)d1);
}

// (id, SEL, CGFloat, CGFloat, CGFloat, CGFloat) -> id
void *objc_send_4d_ret_id(void *obj, void *sel, double d0, double d1, double d2, double d3) {
    return ((id (*)(id, SEL, CGFloat, CGFloat, CGFloat, CGFloat))objc_msgSend)(
        (id)obj, sel, (CGFloat)d0, (CGFloat)d1, (CGFloat)d2, (CGFloat)d3);
}

// ============================================================
// Section 3: CGRect / HFA sends
// ============================================================

typedef struct { double x, y, width, height; } BridgeCGRect;

// (id, SEL, CGRect) -> id  (NSRect on macOS, CGRect on iOS — layouts match)
void *objc_send_rect(void *obj, void *sel, BridgeCGRect rect) {
    BridgeRect r = BRIDGE_RECT_MAKE(rect);
    return ((id (*)(id, SEL, BridgeRect))objc_msgSend)((id)obj, sel, r);
}

// (id, SEL, CGRect) -> void
void objc_send_rect_void(void *obj, void *sel, BridgeCGRect rect) {
    BridgeRect r = BRIDGE_RECT_MAKE(rect);
    ((void (*)(id, SEL, BridgeRect))objc_msgSend)((id)obj, sel, r);
}

// (id, SEL) -> BOOL
int objc_send_ret_bool(void *obj, void *sel) {
    return (int)((BOOL (*)(id, SEL))objc_msgSend)((id)obj, sel);
}

// ============================================================
// Section 4: Convenience helpers
// ============================================================

// Create an NSString from a C string (caller must manage retain/release)
void *nsstring_from_cstr(const char *str) {
    if (!str) return NULL;
    return [NSString stringWithUTF8String:str];
}

// [NSColor/UIColor colorWithRed:green:blue:alpha:]
void *nscolor_rgba(double r, double g, double b, double a) {
#if TARGET_OS_OSX
    return [NSColor colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a];
#else
    return [UIColor colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a];
#endif
}

// [NSColor/UIColor colorWithWhite:alpha:]
void *nscolor_white_alpha(double white, double alpha) {
#if TARGET_OS_OSX
    return [NSColor colorWithWhite:(CGFloat)white alpha:(CGFloat)alpha];
#else
    return [UIColor colorWithWhite:(CGFloat)white alpha:(CGFloat)alpha];
#endif
}

// Apple semantic label colors — dynamic system colors that track appearance.
// Use these instead of a baked RGBA so Light / Dark / Increase-Contrast are
// handled automatically by AppKit / UIKit.
void *nscolor_label_primary(void) {
#if TARGET_OS_OSX
    return [NSColor labelColor];
#else
    return [UIColor labelColor];
#endif
}

void *nscolor_label_secondary(void) {
#if TARGET_OS_OSX
    return [NSColor secondaryLabelColor];
#else
    return [UIColor secondaryLabelColor];
#endif
}

void *nscolor_label_tertiary(void) {
#if TARGET_OS_OSX
    return [NSColor tertiaryLabelColor];
#else
    return [UIColor tertiaryLabelColor];
#endif
}

void *nscolor_label_quaternary(void) {
#if TARGET_OS_OSX
    return [NSColor quaternaryLabelColor];
#else
    return [UIColor quaternaryLabelColor];
#endif
}

// Semantic fill colors for grouped containers (boxes / cards).
// These track the system appearance automatically.
// nscolor_control_background -> macOS: NSColor.controlBackgroundColor (light gray
//   in light, dark charcoal in dark). On iOS falls back to
//   UIColor.secondarySystemBackgroundColor.
// nscolor_separator -> macOS: NSColor.separatorColor (hairline). iOS: UIColor.separatorColor.
void *nscolor_control_background(void) {
#if TARGET_OS_OSX
    return [NSColor controlBackgroundColor];
#else
    return [UIColor secondarySystemBackgroundColor];
#endif
}

void *nscolor_separator(void) {
#if TARGET_OS_OSX
    return [NSColor separatorColor];
#else
    return [UIColor separatorColor];
#endif
}

// Phase 6.12A — platform-native accent color resolver.
//
// macOS: NSColor.controlAccentColor (the live system accent that follows
//   the user's General > Accent preference and the active appearance).
// iOS:   UIColor.tintColor (the dynamic placeholder that resolves to the
//   view hierarchy's tintColor at draw time — typically systemBlue when
//   no override is installed). On iOS 15+ this is a valid class method.
//
// Returned to Crystal when a `UI::DesignTokens::Color::SYSTEM_ACCENT`
// sentinel reaches `token_nscolor` in the AppKit / UIKit renderers
// (Phase 6.12A library-identity pivot).
void *nscolor_control_accent(void) {
#if TARGET_OS_OSX
    return [NSColor controlAccentColor];
#else
    return [UIColor tintColor];
#endif
}

#if TARGET_OS_OSX
// A color with a light and a dark value that AppKit resolves against the
// appearance it draws in, so text and controls given it follow a window's
// appearance, including a change while the app runs
// (amberframework/asset_pipeline#43).
void *ap_nscolor_for_appearances(double light_r, double light_g, double light_b, double light_a,
                                 double dark_r, double dark_g, double dark_b, double dark_a) {
    NSColor *light = [NSColor colorWithRed:light_r green:light_g blue:light_b alpha:light_a];
    NSColor *dark = [NSColor colorWithRed:dark_r green:dark_g blue:dark_b alpha:dark_a];
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        NSAppearanceName match = [appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]];
        return [match isEqualToString:NSAppearanceNameDarkAqua] ? dark : light;
    }];
}

// Keeps a view's layer background in step with the view's effective
// appearance. A layer takes a CGColor, which is fixed once made, so the
// filler watches -[NSView effectiveAppearance] (key-value observable; it
// changes when the view moves into a window and when the window's or the
// system's appearance changes) and resolves the color again each time.
@interface APAppearanceLayerFill : NSObject
- (instancetype)initWithView:(NSView *)view color:(NSColor *)color;
- (void)stopWatching;
@end

// Marks this filler's own observation, so other notifications go to super.
static void *ap_appearance_layer_fill_context = &ap_appearance_layer_fill_context;

@implementation APAppearanceLayerFill {
    NSView *_view;   // not retained: the view owns this filler
    NSColor *_color;
    BOOL _watching;
}

- (instancetype)initWithView:(NSView *)view color:(NSColor *)color {
    if ((self = [super init])) {
        _view = view;
        _color = [color retain];
        _watching = YES;
        [view addObserver:self forKeyPath:@"effectiveAppearance" options:NSKeyValueObservingOptionInitial context:ap_appearance_layer_fill_context];
    }
    return self;
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != ap_appearance_layer_fill_context) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    CALayer *layer = _view.layer;
    if (!layer) return;
    __block CGColorRef resolved = NULL;
    NSColor *color = _color;
    [_view.effectiveAppearance performAsCurrentDrawingAppearance:^{
        resolved = CGColorRetain(color.CGColor);
    }];
    layer.backgroundColor = resolved;
    CGColorRelease(resolved);
}

// Called before the view replaces this filler. When the view itself is
// deallocated, Foundation drops its observers, so dealloc does not call this.
- (void)stopWatching {
    if (_watching) [_view removeObserver:self forKeyPath:@"effectiveAppearance" context:ap_appearance_layer_fill_context];
    _watching = NO;
}

- (void)dealloc {
    [_color release];
    [super dealloc];
}
@end

static char ap_appearance_layer_fill_key;

// Fills *view_ptr*'s layer with *color_ptr* (an NSColor, typically one from
// ap_nscolor_for_appearances) now and again whenever the view's effective
// appearance changes. A later call on the same view replaces the fill.
void ap_view_layer_background_follows_appearance(void *view_ptr, void *color_ptr) {
    NSView *view = (NSView *)view_ptr;
    NSColor *color = (NSColor *)color_ptr;
    if (!view || !color) return;
    view.wantsLayer = YES;
    APAppearanceLayerFill *previous = objc_getAssociatedObject(view, &ap_appearance_layer_fill_key);
    [previous stopWatching];
    APAppearanceLayerFill *fill = [[APAppearanceLayerFill alloc] initWithView:view color:color];
    objc_setAssociatedObject(view, &ap_appearance_layer_fill_key, fill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [fill release];
}
#endif

// iOS-only alias for the same accent path, exposed under the more
// UIKit-idiomatic name. Keeps the UIKit-renderer call site reading
// like the surrounding UIColor.* family. On macOS it falls back to
// controlAccentColor for parity.
void *uicolor_tint(void) {
#if TARGET_OS_OSX
    return [NSColor controlAccentColor];
#else
    return [UIColor tintColor];
#endif
}

// [NSFont/UIFont systemFontOfSize:]
void *nsfont_system(double size) {
#if TARGET_OS_OSX
    return [NSFont systemFontOfSize:(CGFloat)size];
#else
    return [UIFont systemFontOfSize:(CGFloat)size];
#endif
}

// [NSFont/UIFont boldSystemFontOfSize:]
void *nsfont_bold_system(double size) {
#if TARGET_OS_OSX
    return [NSFont boldSystemFontOfSize:(CGFloat)size];
#else
    return [UIFont boldSystemFontOfSize:(CGFloat)size];
#endif
}

// [NSFont/UIFont systemFontOfSize:weight:]
void *nsfont_system_weight(double size, double weight) {
#if TARGET_OS_OSX
    return [NSFont systemFontOfSize:(CGFloat)size weight:(NSFontWeight)weight];
#else
    return [UIFont systemFontOfSize:(CGFloat)size weight:(UIFontWeight)weight];
#endif
}

// [NSFont/UIFont monospacedSystemFontOfSize:weight:]
void *nsfont_monospaced_system(double size, double weight) {
#if TARGET_OS_OSX
    return [NSFont monospacedSystemFontOfSize:(CGFloat)size weight:(NSFontWeight)weight];
#else
    return [UIFont monospacedSystemFontOfSize:(CGFloat)size weight:(UIFontWeight)weight];
#endif
}

// [NSFont/UIFont fontWithName:size:]
void *nsfont_named(void *name, double size) {
#if TARGET_OS_OSX
    return [NSFont fontWithName:(NSString *)name size:(CGFloat)size];
#else
    return [UIFont fontWithName:(NSString *)name size:(CGFloat)size];
#endif
}

// [parent addSubview:child]
void objc_add_subview(void *parent, void *child) {
    [(BridgeView *)parent addSubview:(BridgeView *)child];
}

// view.autoresizingMask = mask
void objc_set_autoresize(void *view, unsigned long long mask) {
#if TARGET_OS_OSX
    ((BridgeView *)view).autoresizingMask = (NSAutoresizingMaskOptions)mask;
#else
    ((BridgeView *)view).autoresizingMask = (UIViewAutoresizing)mask;
#endif
}

// [obj setFrame:rect]
void objc_set_frame(void *obj, BridgeCGRect frame) {
    BridgeRect r = BRIDGE_RECT_MAKE(frame);
    [(BridgeView *)obj setFrame:r];
}

// Pin a view's width and height to explicit values via NSLayoutConstraints so
// that the dimensions survive inside auto-layout containers (NSStackView /
// UIStackView).  Sets translatesAutoresizingMaskIntoConstraints:NO first,
// then activates two constraints at high (not required) priority so they do
// not conflict with UIStackView's own internal required constraints while
// still strongly expressing the desired size.
//
// Priority 999 = UILayoutPriorityRequired - 1. UIStackView's internal
// distribution/alignment constraints are at priority 1000 (required).
// Using 999 here lets UIStackView resolve conflicts gracefully rather
// than triggering unsatisfiable constraint warnings.
// Returns the current UIScreen main width in points (logical pixels).
// Used by the renderer to compute row widths when fill-alignment cannot
// propagate a definite width down through nested UIStackViews.
double objc_screen_width(void) {
#if TARGET_OS_OSX
    return 0.0; // Not used on macOS
#else
    return (double)[UIScreen mainScreen].bounds.size.width;
#endif
}

// Phase 6.10 Rem 4 (Item 2B/2C) — runtime device-metrics queries.
//
// These wrap the OS APIs the architect's brief mandates we use INSTEAD of
// baking per-device dimensions into design tokens:
//   iOS:   UIScreen.main.bounds + key window's safeAreaInsets + UITraitCollection
//   macOS: NSScreen.mainScreen.frame
//
// Crystal callers query these on each render so a runtime resize / rotation
// / size-class change always reads the live value.

// Phase 6.10 Rem 4 Continuation (Codex P2 fix): on macOS, `root_fill`
// must size to the active WINDOW's content area, not the physical
// screen. Returning NSScreen.frame from these helpers produced root
// views wider/taller than the host window, clipping the content and
// breaking fluid-resize. We now query the key window's contentView
// frame; we fall back to any visible window's content view, and only
// then to the screen (so the helper still returns *something* during
// app startup before any window is on screen — Crystal callers can
// treat 0 as "unknown").
//
// On iOS the screen IS the window (modulo Slide Over / Split View
// which we don't yet support), so we keep the existing UIScreen path.
#if TARGET_OS_OSX
static NSRect ap_macos_active_window_content_rect(void) {
    NSWindow *win = [NSApp keyWindow];
    if (!win) win = [NSApp mainWindow];
    if (!win) {
        for (NSWindow *w in [NSApp windows]) {
            if (w.isVisible) { win = w; break; }
        }
    }
    if (!win || !win.contentView) {
        NSScreen *screen = [NSScreen mainScreen];
        if (!screen) return NSMakeRect(0, 0, 0, 0);
        return screen.frame;
    }
    return win.contentView.frame;
}
#endif

double objc_screen_height(void) {
#if TARGET_OS_OSX
    return (double)ap_macos_active_window_content_rect().size.height;
#else
    return (double)[UIScreen mainScreen].bounds.size.height;
#endif
}

double objc_macos_screen_width(void) {
#if TARGET_OS_OSX
    return (double)ap_macos_active_window_content_rect().size.width;
#else
    return 0.0;
#endif
}

// Safe-area insets from the foreground key window. Returns 0 on macOS
// (NSWindow has no safe-area concept — return 0 so callers can treat
// the four insets uniformly).
double objc_safe_area_top(void) {
#if TARGET_OS_OSX
    return 0.0;
#else
    UIWindow *win = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive &&
            [scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            for (UIWindow *w in ws.windows) {
                if (w.isKeyWindow) { win = w; break; }
            }
            if (win) break;
        }
    }
    if (!win) {
        // Fallback: any visible window.
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                if (ws.windows.count > 0) { win = ws.windows.firstObject; break; }
            }
        }
    }
    if (!win) return 0.0;
    return (double)win.safeAreaInsets.top;
#endif
}

double objc_safe_area_bottom(void) {
#if TARGET_OS_OSX
    return 0.0;
#else
    UIWindow *win = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive &&
            [scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            for (UIWindow *w in ws.windows) {
                if (w.isKeyWindow) { win = w; break; }
            }
            if (win) break;
        }
    }
    if (!win) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                if (ws.windows.count > 0) { win = ws.windows.firstObject; break; }
            }
        }
    }
    if (!win) return 0.0;
    return (double)win.safeAreaInsets.bottom;
#endif
}

double objc_safe_area_leading(void) {
#if TARGET_OS_OSX
    return 0.0;
#else
    UIWindow *win = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive &&
            [scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            for (UIWindow *w in ws.windows) {
                if (w.isKeyWindow) { win = w; break; }
            }
            if (win) break;
        }
    }
    if (!win) return 0.0;
    return (double)win.safeAreaInsets.left;
#endif
}

double objc_safe_area_trailing(void) {
#if TARGET_OS_OSX
    return 0.0;
#else
    UIWindow *win = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive &&
            [scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            for (UIWindow *w in ws.windows) {
                if (w.isKeyWindow) { win = w; break; }
            }
            if (win) break;
        }
    }
    if (!win) return 0.0;
    return (double)win.safeAreaInsets.right;
#endif
}

// Size class. Returns: 0 = Unspecified, 1 = Compact, 2 = Regular.
// On macOS we synthesize Compact / Regular from the main window's width
// using the 768pt breakpoint (same threshold web uses for `md`).
int32_t objc_horizontal_size_class(void) {
#if TARGET_OS_OSX
    NSWindow *win = [NSApp mainWindow];
    if (!win) return 0;
    return (win.frame.size.width >= 768.0) ? 2 : 1;
#else
    UIWindow *win = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            if (ws.windows.count > 0) { win = ws.windows.firstObject; break; }
        }
    }
    if (!win) return 0;
    switch (win.traitCollection.horizontalSizeClass) {
        case UIUserInterfaceSizeClassCompact: return 1;
        case UIUserInterfaceSizeClassRegular: return 2;
        default: return 0;
    }
#endif
}

int32_t objc_vertical_size_class(void) {
#if TARGET_OS_OSX
    NSWindow *win = [NSApp mainWindow];
    if (!win) return 0;
    return (win.frame.size.height >= 768.0) ? 2 : 1;
#else
    UIWindow *win = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            if (ws.windows.count > 0) { win = ws.windows.firstObject; break; }
        }
    }
    if (!win) return 0;
    switch (win.traitCollection.verticalSizeClass) {
        case UIUserInterfaceSizeClassCompact: return 1;
        case UIUserInterfaceSizeClassRegular: return 2;
        default: return 0;
    }
#endif
}

// Constrain child.widthAnchor = parent.widthAnchor at required priority.
// Used to explicitly pin a UIStackView arranged subview's width to the
// parent UIStackView's width, working around the case where UIStackView's
// alignment=fill does not propagate width into nested UIStackViews.
void objc_constrain_equal_width(void *child, void *parent) {
    BridgeView *c = (BridgeView *)child;
    BridgeView *p = (BridgeView *)parent;
    NSLayoutConstraint *wc = [c.widthAnchor constraintEqualToAnchor:p.widthAnchor];
#if TARGET_OS_OSX
    wc.priority = NSLayoutPriorityRequired;
#else
    wc.priority = UILayoutPriorityRequired;
#endif
    wc.active = YES;
}

// Pin a child view to its parent's layout margins on iOS. The macOS branch
// falls back to edge pinning; UIKit is the current caller.
void objc_pin_child_to_layout_margins(void *parent, void *child) {
    BridgeView *p = (BridgeView *)parent;
    BridgeView *c = (BridgeView *)child;
    c.translatesAutoresizingMaskIntoConstraints = NO;
#if TARGET_OS_OSX
    NSLayoutConstraint *leading = [c.leadingAnchor constraintEqualToAnchor:p.leadingAnchor];
    NSLayoutConstraint *trailing = [c.trailingAnchor constraintEqualToAnchor:p.trailingAnchor];
    NSLayoutConstraint *top = [c.topAnchor constraintEqualToAnchor:p.topAnchor];
    NSLayoutConstraint *bottom = [c.bottomAnchor constraintEqualToAnchor:p.bottomAnchor];
#else
    UILayoutGuide *g = p.layoutMarginsGuide;
    NSLayoutConstraint *leading = [c.leadingAnchor constraintEqualToAnchor:g.leadingAnchor];
    NSLayoutConstraint *trailing = [c.trailingAnchor constraintEqualToAnchor:g.trailingAnchor];
    NSLayoutConstraint *top = [c.topAnchor constraintEqualToAnchor:g.topAnchor];
    NSLayoutConstraint *bottom = [c.bottomAnchor constraintEqualToAnchor:g.bottomAnchor];
#endif
    leading.active = YES;
    trailing.active = YES;
    top.active = YES;
    bottom.active = YES;
}

// Exact-width arranged subviews should resist horizontal stretching in
// UIStackView's Fill distribution. Width constraints remain the source of
// truth; these priorities make the intent visible to stack fitting passes.
void objc_set_horizontal_fixed_priority(void *view) {
    BridgeView *v = (BridgeView *)view;
#if TARGET_OS_OSX
    [v setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [v setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
#else
    [v setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [v setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
#endif
}

void objc_constrain_size(void *view, double w, double h) {
    BridgeView *v = (BridgeView *)view;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *wc = [v.widthAnchor constraintEqualToConstant:(CGFloat)w];
    NSLayoutConstraint *hc = [v.heightAnchor constraintEqualToConstant:(CGFloat)h];
    wc.priority = 999;
    hc.priority = 999;
    wc.active = YES;
    hc.active = YES;
}

// Constrain only the width of a view, leaving height unconstrained.
// Use this for sidebar columns inside a split layout where the parent
// provides the height and only the width needs an explicit value.
void objc_constrain_width(void *view, double w) {
    BridgeView *v = (BridgeView *)view;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *wc = [v.widthAnchor constraintEqualToConstant:(CGFloat)w];
    wc.priority = 999;
    wc.active = YES;
}

// Constrain width at required priority. Use sparingly for exact design tokens
// (minimum_width == maximum_width) in validation previews where UIKit's fitting
// pass otherwise breaks the 999-priority width and lets rounded containers clip.
void objc_constrain_required_width(void *view, double w) {
    BridgeView *v = (BridgeView *)view;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *wc = [v.widthAnchor constraintEqualToConstant:(CGFloat)w];
#if TARGET_OS_OSX
    wc.priority = NSLayoutPriorityRequired;
#else
    wc.priority = UILayoutPriorityRequired;
#endif
    wc.active = YES;
}

// Apply a MINIMUM width constraint (>=) to a view.
// Use this for content panels that should expand to fill available space
// without being pinned to an exact width. NSStackView GravityAreas distribution
// gives each child at least its intrinsic content size; this constraint raises
// the floor so the panel gets at least `min_w` points.
// Priority 250 (defaultLow) so it defers to any explicit equality constraints
// from siblings, and lets the layout engine solve for a feasible layout.
void objc_constrain_minimum_width(void *view, double min_w) {
    BridgeView *v = (BridgeView *)view;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *wc = [v.widthAnchor constraintGreaterThanOrEqualToConstant:(CGFloat)min_w];
    wc.priority = 500;
    wc.active = YES;
}

// Constrain only the height of a view, leaving width unconstrained.
// Use this for scroll views embedded in stack views where the stack
// provides the width and only the height needs an explicit value.
void objc_constrain_height(void *view, double h) {
    BridgeView *v = (BridgeView *)view;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *hc = [v.heightAnchor constraintEqualToConstant:(CGFloat)h];
    hc.priority = 999;
    hc.active = YES;
}

// Constrain the MINIMUM height of a view. The view can grow taller than min_h
// but never shorter. Used for iOS sheet detent sizing so the sheet fills at
// least its .medium detent height (~520pt) and Cancel/CTA buttons are visible.
void objc_constrain_minimum_height(void *view, double min_h) {
    BridgeView *v = (BridgeView *)view;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *hc = [v.heightAnchor constraintGreaterThanOrEqualToConstant:(CGFloat)min_h];
    hc.priority = 999;
    hc.active = YES;
}

// Pin a content view's edges to a UIScrollView's contentLayoutGuide and
// pin its width to the frameLayoutGuide.  This is the canonical way to
// achieve a vertically-scrolling UIScrollView with Auto Layout:
//   - content top/leading/bottom/trailing -> contentLayoutGuide
//   - content width = frameLayoutGuide.width  (no horizontal scroll)
// The content view must already be a subview of the scroll view.
// macOS: no-op (NSScrollView uses documentView, not constraints).
void uiscrollview_pin_content(void *scroll_view, void *content_view) {
#if !TARGET_OS_OSX
    UIScrollView *sv = (UIScrollView *)scroll_view;
    UIView *cv = (UIView *)content_view;
    cv.translatesAutoresizingMaskIntoConstraints = NO;
    UILayoutGuide *content = sv.contentLayoutGuide;
    UILayoutGuide *frame = sv.frameLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [cv.topAnchor constraintEqualToAnchor:content.topAnchor],
        [cv.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [cv.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [cv.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [cv.widthAnchor constraintEqualToAnchor:frame.widthAnchor],
    ]];
#endif
}

// A scroll view that scrolls only sideways: the content keeps its own width
// (so a strip wider than the viewport scrolls, or slides under a marquee
// effect) and is at least the viewport's height, so taller content keeps its
// height too.
void uiscrollview_pin_horizontal_content(void *scroll_view, void *content_view) {
#if !TARGET_OS_OSX
    UIScrollView *sv = (UIScrollView *)scroll_view;
    UIView *cv = (UIView *)content_view;
    cv.translatesAutoresizingMaskIntoConstraints = NO;
    UILayoutGuide *content = sv.contentLayoutGuide;
    UILayoutGuide *frame = sv.frameLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [cv.topAnchor constraintEqualToAnchor:content.topAnchor],
        [cv.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [cv.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [cv.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [cv.heightAnchor constraintGreaterThanOrEqualToAnchor:frame.heightAnchor],
    ]];
#endif
}

// Phase 6.11 — swipe-reveal row factory for iOS.
//
// Builds a UIScrollView-based swipe row whose visible area equals the
// supplied row_width. Layout:
//
//   contentSize.width  = row_width + actions_width  (horizontal scroll)
//   contentSize.height = max(content_height, action_height)
//   contentOffset.x    = 0    (initial — only content visible)
//
// User can pan-left to reveal the trailing actions area. The scroll view
// uses isPagingEnabled = NO + bounces on so the user can flick back to
// hide the actions. directionalLockEnabled = YES prevents diagonal panning.
//
// content_view + each action_view are added as subviews of an inner
// horizontal UIStackView so Auto Layout sizes them naturally; the stack
// view is then pinned to the scroll view's contentLayoutGuide.
//
// Returns the +1 retained UIScrollView pointer. macOS: returns NULL.
void *make_swipe_reveal_row(void *content_view,
                            void **action_views,
                            int action_count,
                            double row_width) {
#if !TARGET_OS_OSX
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.showsHorizontalScrollIndicator = NO;
    scroll.showsVerticalScrollIndicator = NO;
    scroll.directionalLockEnabled = YES;
    scroll.alwaysBounceHorizontal = YES;
    scroll.bounces = YES;
    scroll.decelerationRate = UIScrollViewDecelerationRateNormal;

    UIStackView *stack = [[UIStackView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 0.0;
    [scroll addSubview:stack];

    // Pin stack to contentLayoutGuide. Phase 6.11 iter-3 (Option A) fix:
    // the previous revision pinned `stack.heightAnchor` equal to
    // `fg.heightAnchor` (the scroll view's frame height). That created a
    // circular constraint — UIScrollView has no intrinsic content height,
    // so its frame height depended on an outer layout pass that never
    // received a definite size, leaving the row vertically ambiguous and
    // causing collapse to zero height in the iPhone 17 Pro sim.
    //
    // The fix: derive height from the inner stack's intrinsic content
    // (its arranged subviews each have intrinsic content size). Pin the
    // scroll view's height greaterThanOrEqualTo the stack's height so the
    // scroll view grows to match. Outer layout passes then see a definite
    // intrinsic content size for the scroll view and place it correctly
    // inside the parent UIStackView.
    UILayoutGuide *cg = scroll.contentLayoutGuide;
    NSLayoutConstraint *heightFloor =
        [scroll.heightAnchor constraintGreaterThanOrEqualToAnchor:stack.heightAnchor];
    heightFloor.priority = UILayoutPriorityRequired;
    NSLayoutConstraint *heightEqual =
        [scroll.heightAnchor constraintEqualToAnchor:stack.heightAnchor];
    // Priority 999 (Required - 1): the equality drives the scroll view's
    // intrinsic vertical placement under an outer UIStackView while
    // leaving the floor constraint authoritative if the outer layout
    // tries to compress below the inner stack's natural height.
    heightEqual.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:cg.topAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:cg.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:cg.trailingAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:cg.bottomAnchor],
        heightFloor,
        heightEqual,
    ]];

    // Add the content view first; force its width to row_width so it
    // occupies exactly the visible area.
    UIView *cv = (UIView *)content_view;
    cv.translatesAutoresizingMaskIntoConstraints = NO;
    [stack addArrangedSubview:cv];
    [cv.widthAnchor constraintEqualToConstant:row_width].active = YES;

    // Add each action view next; each gets a sensible minimum width so
    // the user can tap them comfortably (74pt is iOS Mail's approximate
    // swipe-action width).
    for (int i = 0; i < action_count; i++) {
        UIView *av = (UIView *)action_views[i];
        if (av == NULL) continue;
        av.translatesAutoresizingMaskIntoConstraints = NO;
        [stack addArrangedSubview:av];
        [av.widthAnchor constraintGreaterThanOrEqualToConstant:74.0].active = YES;
    }

    // Pin the scroll view's intrinsic visible width to row_width so the
    // outer layout sizes it correctly. Without this the scroll view would
    // try to expand horizontally to its contentSize.
    [scroll.widthAnchor constraintEqualToConstant:row_width].active = YES;

    return (__bridge_retained void *)scroll;
#else
    return NULL;
#endif
}

// Set a view as the documentView of an NSScrollView and wire Auto Layout
// constraints so the document view fills the NSScrollView's width while
// being free to grow vertically (enabling vertical scrolling).
//
// Steps:
//   1. setDocumentView: wires the view into the NSScrollView's NSClipView.
//   2. Pinning the documentView's leading/trailing to the NSScrollView's
//      content layout guide's leading/trailing sets the scroll width.
//   3. NOT pinning the bottom anchor lets the view grow as tall as needed.
//
// iOS: no-op (use uiscrollview_pin_content instead).
void nsscrollview_set_document_view(void *scroll_view, void *doc_view) {
#if TARGET_OS_OSX
    NSScrollView *sv = (NSScrollView *)scroll_view;
    NSView *dv = (NSView *)doc_view;
    dv.translatesAutoresizingMaskIntoConstraints = NO;
    sv.documentView = dv;
    // Pin width of documentView to NSScrollView's content (clip) width.
    // The documentView is now inside NSClipView; constrain to its superview.
    NSView *clip = sv.contentView;  // NSClipView
    if (clip) {
        [NSLayoutConstraint activateConstraints:@[
            [dv.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
            [dv.trailingAnchor constraintEqualToAnchor:clip.trailingAnchor],
            [dv.topAnchor constraintEqualToAnchor:clip.topAnchor],
        ]];
    }
#endif
}

// The macOS side of a sideways-only scroll view: the document view keeps its
// own width and is at least the clip view's height.
void nsscrollview_set_horizontal_document_view(void *scroll_view, void *doc_view) {
#if TARGET_OS_OSX
    NSScrollView *sv = (NSScrollView *)scroll_view;
    NSView *dv = (NSView *)doc_view;
    dv.translatesAutoresizingMaskIntoConstraints = NO;
    sv.documentView = dv;
    NSView *clip = sv.contentView;
    if (clip) {
        [NSLayoutConstraint activateConstraints:@[
            [dv.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
            [dv.topAnchor constraintEqualToAnchor:clip.topAnchor],
            [dv.heightAnchor constraintGreaterThanOrEqualToAnchor:clip.heightAnchor],
        ]];
    }
#endif
}

// A marquee's window (macOS and iOS): puts *strip* inside *window* at the
// strip's own width, which is wider than the window, pinned to the window's
// leading edge and centered vertically. Nothing ties the strip's trailing
// edge, so the window never squeezes it; the window clips it, and the
// marquee scroll slides it by one copy.
void objc_embed_marquee_strip(void *window, void *strip) {
    BridgeView *w = (BridgeView *)window;
    BridgeView *s = (BridgeView *)strip;
    s.translatesAutoresizingMaskIntoConstraints = NO;
    // The window keeps its own size: a stack that has room to spare grows
    // a view that hugs its content less, never the marquee.
#if TARGET_OS_OSX
    [w setContentHuggingPriority:999 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [w setContentHuggingPriority:999 forOrientation:NSLayoutConstraintOrientationVertical];
#else
    [w setContentHuggingPriority:999 forAxis:UILayoutConstraintAxisHorizontal];
    [w setContentHuggingPriority:999 forAxis:UILayoutConstraintAxisVertical];
#endif
    [w addSubview:s];
    [NSLayoutConstraint activateConstraints:@[
        [s.leadingAnchor constraintEqualToAnchor:w.leadingAnchor],
        [s.centerYAnchor constraintEqualToAnchor:w.centerYAnchor],
    ]];
}

// The width a view takes at its intrinsic or compressed fitting size,
// measured before it is in a window: a marquee renderer reads one copy's
// width with it to count the copies that cover the marquee's window.
double objc_fitting_width(void *view) {
#if TARGET_OS_OSX
    // A view with its own width (a marquee copy) answers without a layout
    // pass. A fitting pass on an APSKMarqueeCopyView left its layer with no
    // contents once it was in the strip.
    NSView *v = (NSView *)view;
    CGFloat intrinsic = v.intrinsicContentSize.width;
    return intrinsic != NSViewNoIntrinsicMetric ? intrinsic : v.fittingSize.width;
#else
    return [(UIView *)view systemLayoutSizeFittingSize:UILayoutFittingCompressedSize].width;
#endif
}

// Create an NSImageView (macOS) / UIImageView (iOS) that renders a system
// SF Symbol image in template mode with an explicit content tint color.
//
// On macOS, NSImageView.contentTintColor reliably propagates through the
// template rendering mode to the displayed symbol pixels.  This is more
// reliable than NSButton.contentTintColor which does not consistently
// apply to the image portion when bezelStyle != 0 (borderless).
//
// On iOS, UIImageView.tintColor achieves the same effect for UIButtonTypeSystem
// when the image is set via UIImage.systemImageNamed: (which always returns a
// template-mode image).  This helper is provided as a symmetric API but the
// UIKit renderer prefers the UIButton path for hit-testing reasons.
//
// Parameters:
//   symbol_name  -- C string with the SF Symbol name (e.g. "envelope")
//   tint_color   -- NSColor* (macOS) or UIColor* (iOS) to apply as tint
//   size_pts     -- Point size for the symbol image configuration; pass 0.0
//                   to use the SF Symbol's default point size.
//
// Returns: NSImageView* (macOS) or UIImageView* (iOS), or NULL if the symbol
//          is not found or the platform API is unavailable.
//
// Caller owns a +1 retain count (from alloc/init) and must release via
// ObjC.owned / NativeHandle.
void *nsimageview_make_symbol(const char *symbol_name, void *tint_color, double size_pts) {
#if TARGET_OS_OSX
    NSString *name = [NSString stringWithUTF8String:symbol_name];
    if (!name) return NULL;

    NSImage *img = nil;
    if (size_pts > 0.0) {
        NSImageSymbolConfiguration *cfg =
            [NSImageSymbolConfiguration configurationWithPointSize:(CGFloat)size_pts
                                                            weight:NSFontWeightRegular];
        img = [NSImage imageWithSystemSymbolName:name
                     accessibilityDescription:@""];
        if (img) {
            img = [img imageWithSymbolConfiguration:cfg];
        }
    } else {
        img = [NSImage imageWithSystemSymbolName:name
                     accessibilityDescription:@""];
    }
    if (!img) return NULL;

    NSImageView *iv = [[NSImageView alloc] initWithFrame:NSZeroRect];
    iv.image = img;
    // imageScaling = NSImageScaleProportionallyUpOrDown (3) so the symbol
    // fills the constrained size while preserving aspect ratio.
    iv.imageScaling = (NSImageScaling)3;
    // contentTintColor on NSImageView reliably routes template-mode SF Symbol
    // rendering through the brand color.  This does NOT require a specific
    // bezel style and works in both light and dark appearances.
    if (tint_color) {
        SEL tintSel = sel_registerName("setContentTintColor:");
        if ([iv respondsToSelector:tintSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(iv, tintSel, (id)tint_color);
        }
    }
    return (void *)iv;
#else
    NSString *name = [NSString stringWithUTF8String:symbol_name];
    if (!name) return NULL;
    UIImage *img = [UIImage systemImageNamed:name];
    if (!img) return NULL;
    UIImageView *iv = [[UIImageView alloc] initWithImage:img];
    iv.contentMode = UIViewContentModeScaleAspectFit;
    if (tint_color) {
        iv.tintColor = (UIColor *)tint_color;
    }
    return (void *)iv;
#endif
}

// Install a warm-amber-to-ember CAGradientLayer as the bottommost sublayer
// of a UIView (iOS only).  The gradient provides a pre-composited warm tonal
// variation that bleeds through the UIGlassEffect / UIBlurEffect layer placed
// above it.  Under XCUITest rasterization, live UIVisualEffectView blending
// is not composited against real window content; a pre-composited gradient
// behind the glass surface allows the "bleed-through" tonal variation to
// appear in the captured screenshot.
//
// The gradient runs from top-left (warm amber, r=0.90 g=0.55 b=0.15 a=1.0)
// to bottom-right (deep ember, r=0.60 g=0.25 b=0.05 a=1.0).  The diagonal
// direction maximizes the visible tonal range in the glass card's crop.
//
// macOS: no-op (gradient layer approach not needed; live CGWindowListCreateImage
// composites the backdrop through NSVisualEffectView naturally).
void uiview_install_amber_gradient_layer(void *view) {
#if !TARGET_OS_OSX
    UIView *v = (UIView *)view;

    CAGradientLayer *grad = [CAGradientLayer layer];
    // Warm amber -> deep ember diagonal gradient.
    UIColor *amber  = [UIColor colorWithRed:0.90 green:0.55 blue:0.15 alpha:1.0];
    UIColor *ember  = [UIColor colorWithRed:0.55 green:0.22 blue:0.04 alpha:1.0];
    grad.colors   = @[ (id)amber.CGColor, (id)ember.CGColor ];
    grad.startPoint = CGPointMake(0.0, 0.0);  // top-left
    grad.endPoint   = CGPointMake(1.0, 1.0);  // bottom-right
    // Frame will be updated to match the view bounds in the next layout pass
    // via a bounds-tracking dispatch (same pattern as slider track).
    grad.frame = v.bounds;

    // Insert below all existing sublayers so the gradient is behind everything.
    if (v.layer.sublayers.count > 0) {
        [v.layer insertSublayer:grad atIndex:0];
    } else {
        [v.layer addSublayer:grad];
    }

    // Schedule a frame update after the next layout pass resolves the bounds.
    __unsafe_unretained CAGradientLayer *weakGrad = grad;
    dispatch_async(dispatch_get_main_queue(), ^{
        CAGradientLayer *g = weakGrad;
        if (g && g.superlayer) {
            g.frame = g.superlayer.bounds;
        }
    });
#else
    (void)view;
#endif
}

// Set button title with foreground color via NSAttributedString.
// On macOS this sets NSButton.attributedTitle; on iOS we approximate the
// same effect by setting the button's titleLabel font + titleColor for the
// normal control state. iOS's preferred configuration-based API
// (UIButton.configuration) is not used here — the renderer applies its own
// configuration above these primitives when it wants a richer look.
void nsbutton_set_colored_title(void *button, void *title_nsstring, void *color, void *font) {
#if TARGET_OS_OSX
    NSDictionary *attrs = @{
        NSForegroundColorAttributeName: (NSColor *)color,
        NSFontAttributeName: (NSFont *)font
    };
    NSAttributedString *attrStr = [[NSAttributedString alloc]
        initWithString:(NSString *)title_nsstring attributes:attrs];
    [(NSButton *)button setAttributedTitle:attrStr];
    [attrStr release];
#else
    UIButton *b = (UIButton *)button;
    [b setTitle:(NSString *)title_nsstring forState:UIControlStateNormal];
    [b setTitleColor:(UIColor *)color forState:UIControlStateNormal];
    b.titleLabel.font = (UIFont *)font;
#endif
}

// ============================================================
// Section 5b: Slider synthetic track (iOS only)
//
// UISlider's track is drawn via private CALayer sublayers that are not
// composited into XCUITest rasterized screenshots.  This helper builds a
// screenshot-stable synthetic track composed of plain UIView subviews and
// lays them out with explicit frames + UIViewAutoresizingFlexibleWidth so
// they resize when the container is placed inside a UIStackView.
//
// Returns the container UIView (height 44pt, TAMIC=NO).  The invisible
// UISlider is added on top at alpha 0 so it still receives touch events.
//
// Parameters:
//   value_fraction  -- fraction in [0,1] representing the thumb position
//   filled_color    -- UIColor for the leading (filled) track segment
//   unfilled_color  -- UIColor for the trailing (unfilled) track segment
//   slider_ptr      -- the pre-built UISlider (alpha set to 0.0 here)
//
// iOS only.  On macOS this is a no-op (returns NULL).
// ============================================================

#if !TARGET_OS_OSX
void *uislider_build_synthetic_track(double value_fraction,
                                     void *filled_color,
                                     void *unfilled_color,
                                     void *slider_ptr) {
    // Clamp fraction to [0, 1].
    if (value_fraction < 0.0) value_fraction = 0.0;
    if (value_fraction > 1.0) value_fraction = 1.0;

    // Container: 44pt tall (HIG minimum hit target).  Width is unspecified
    // here -- the container will be sized by its UIStackView parent.
    // We use autoresizing masks on child views so they track the container width.
    UIView *container = [[UIView alloc] initWithFrame:CGRectZero];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *hc = [container.heightAnchor constraintEqualToConstant:44.0];
    hc.priority = 999;
    hc.active = YES;

    // Background (unfilled) track: full width, 4pt tall, vertically centered.
    // Uses UIViewAutoresizingFlexibleWidth so it stretches with the container.
    UIView *bgTrack = [[UIView alloc] initWithFrame:CGRectZero];
    bgTrack.autoresizingMask = UIViewAutoresizingFlexibleWidth |
                               UIViewAutoresizingFlexibleTopMargin |
                               UIViewAutoresizingFlexibleBottomMargin;
    bgTrack.backgroundColor = (UIColor *)unfilled_color;
    bgTrack.layer.cornerRadius = 2.0;
    [container addSubview:bgTrack];

    // Filled (leading) track: width = container.width * value_fraction, 4pt tall.
    // Uses UIViewAutoresizingFlexibleRightMargin so it anchors to the leading edge.
    UIView *fillTrack = [[UIView alloc] initWithFrame:CGRectZero];
    fillTrack.autoresizingMask = UIViewAutoresizingFlexibleWidth |
                                 UIViewAutoresizingFlexibleTopMargin |
                                 UIViewAutoresizingFlexibleBottomMargin;
    fillTrack.backgroundColor = (UIColor *)filled_color;
    fillTrack.layer.cornerRadius = 2.0;
    [container addSubview:fillTrack];

    // Thumb: 28pt circle, white, with a subtle drop shadow.
    UIView *thumb = [[UIView alloc] initWithFrame:CGRectZero];
    thumb.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin |
                             UIViewAutoresizingFlexibleRightMargin |
                             UIViewAutoresizingFlexibleTopMargin |
                             UIViewAutoresizingFlexibleBottomMargin;
    thumb.backgroundColor = [UIColor whiteColor];
    thumb.layer.cornerRadius = 14.0;
    thumb.layer.shadowColor = [UIColor colorWithWhite:0.0 alpha:0.25].CGColor;
    thumb.layer.shadowOpacity = 1.0;
    thumb.layer.shadowRadius = 3.0;
    thumb.layer.shadowOffset = CGSizeMake(0.0, 1.0);
    [container addSubview:thumb];

    // The real UISlider sits on top at alpha 0.0 so touch events still work.
    UISlider *slider = (UISlider *)slider_ptr;
    slider.alpha = 0.0;
    slider.autoresizingMask = UIViewAutoresizingFlexibleWidth |
                              UIViewAutoresizingFlexibleHeight;
    [container addSubview:slider];

    // layoutSubviews is overridden via a block-based approach would require
    // a subclass.  Instead, we schedule frame computation in layoutIfNeeded
    // by registering a one-shot layout observation via KVO on the container
    // bounds — which is heavyweight.  Simpler: use a deferred layout via
    // dispatch_async(main_queue) so the stack view has resolved the container
    // width before we compute child frames.
    //
    // We capture the fraction and child view references weakly via __weak
    // references stored in an NSArray to avoid retain cycles.
    // __weak is ARC-only.  Under MRC (-fno-objc-arc) we use __unsafe_unretained.
    // The container holds strong refs to all children (addSubview: retains them),
    // so these pointers remain valid for the lifetime of the container and the
    // dispatch_async block below is safe.
    __unsafe_unretained UIView *weakContainer = container;
    __unsafe_unretained UIView *weakBgTrack   = bgTrack;
    __unsafe_unretained UIView *weakFill      = fillTrack;
    __unsafe_unretained UIView *weakThumb     = thumb;
    CGFloat frac = (CGFloat)value_fraction;

    // Dispatch to the next run-loop turn so UIStackView has had a chance to
    // size the container before we compute frames.
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *c = weakContainer;
        if (!c) return;
        CGFloat w = c.bounds.size.width;
        if (w <= 0.0) w = [UIScreen mainScreen].bounds.size.width - 32.0;

        CGFloat trackH = 4.0;
        CGFloat trackY = (44.0 - trackH) / 2.0;
        CGFloat thumbD = 28.0;
        CGFloat thumbY = (44.0 - thumbD) / 2.0;
        CGFloat fillW  = w * frac;
        CGFloat thumbX = fillW - thumbD / 2.0;

        weakBgTrack.frame = CGRectMake(0.0, trackY, w, trackH);
        weakFill.frame    = CGRectMake(0.0, trackY, fillW, trackH);
        weakThumb.frame   = CGRectMake(thumbX, thumbY, thumbD, thumbD);
        // Also size the slider to fill the container for touch routing.
        slider.frame = c.bounds;
    });

    // Return the container; the caller wraps it in NativeView.
    return (void *)container;
}
#else
void *uislider_build_synthetic_track(double value_fraction,
                                     void *filled_color,
                                     void *unfilled_color,
                                     void *slider_ptr) {
    (void)value_fraction; (void)filled_color; (void)unfilled_color; (void)slider_ptr;
    return NULL; // Not used on macOS.
}
#endif

// ============================================================
// Section 5c: NSSlider track fill color (macOS only)
//
// NSSlider does not expose setMinimumTrackTintColor: (that is UISlider-only).
// On macOS 10.14+, NSSliderCell has a trackFillColor property that sets the
// filled portion of the track independently of the system accent color.
//
// On macOS < 10.14, this is a no-op (the property is not available via
// respondToSelector:, so we guard before sending the message).
// ============================================================

void nsslider_set_track_fill_color(void *slider, void *color) {
#if TARGET_OS_OSX
    NSSlider *s = (NSSlider *)slider;
    NSSliderCell *cell = (NSSliderCell *)[s cell];
    if (!cell) return;
    if ([cell respondsToSelector:@selector(setTrackFillColor:)]) {
        // Use performSelector: to suppress the compile-time unrecognized selector
        // warning.  The respondsToSelector: guard ensures this is safe at runtime.
        [cell performSelector:@selector(setTrackFillColor:) withObject:(NSColor *)color];
    }
#else
    (void)slider; (void)color;
#endif
}

// ============================================================
// Section 5a: NSSwitch factory (macOS 10.15+)
//
// NSSwitch requires initWithFrame:NSZeroRect — plain -init is not supported
// and will crash on ARM64.  This helper allocates, initializes, and
// optionally configures the switch in one call so Crystal does not need to
// call objc_send_rect directly for initialization.
//
// Returns the initialized NSSwitch pointer.  The caller owns +1 retain count
// (from alloc) and must release via ObjC.owned / NativeHandle.
// ============================================================

#if TARGET_OS_OSX
void *nsswitch_new(int state_on, int enabled) {
    Class cls = objc_getClass("NSSwitch");
    if (!cls) return NULL;
    NSSwitch *sw = [[cls alloc] initWithFrame:NSZeroRect];
    if (!sw) return NULL;
    sw.state = state_on ? NSControlStateValueOn : NSControlStateValueOff;
    sw.enabled = (BOOL)enabled;
    return (void *)sw;
}

// Apply a content tint color to an NSSwitch.
// setContentTintColor: is available macOS 12+; on 10.15/11 this is a no-op.
// Guards on respondsToSelector: so the call is safe on all macOS 10.15+ targets.
//
// Dark appearance fix: NSSwitch reads its ON-state track color from the
// current effective appearance at draw time. In the offscreen capture path
// the switch may be added to a window AFTER setContentTintColor: is called,
// causing the appearance to be unset at tint-application time. To fix this,
// we explicitly set the switch's own -appearance to match HIG_APPEARANCE
// before applying the tint. This forces NSSwitch to resolve the gold color
// against the correct appearance trait collection, ensuring the ON-state
// track renders amber gold in both light and dark.
void nsswitch_set_tint(void *sw_ptr, void *color) {
    id sw = (id)sw_ptr;

#if TARGET_OS_OSX
    // Explicitly set the switch's appearance from HIG_APPEARANCE so
    // setContentTintColor: resolves against the correct appearance trait.
    // Without this, the switch uses the inherited (possibly nil) appearance
    // from a window that hasn't been ordered front yet, and the dark ON-state
    // track may render with no tint.
    const char *hig_app = getenv("HIG_APPEARANCE");
    BOOL want_dark = (hig_app && strcmp(hig_app, "dark") == 0);
    NSAppearanceName appearance_name = want_dark
        ? NSAppearanceNameDarkAqua
        : NSAppearanceNameAqua;
    NSAppearance *appearance = [NSAppearance appearanceNamed:appearance_name];
    SEL setAppSel = sel_registerName("setAppearance:");
    if ([sw respondsToSelector:setAppSel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(sw, setAppSel, appearance);
    }
#endif

    SEL tintSel = sel_registerName("setContentTintColor:");
    if ([sw respondsToSelector:tintSel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(sw, tintSel, (id)color);
    }
}
#else
void *nsswitch_new(int state_on, int enabled) {
    (void)state_on; (void)enabled;
    return NULL; // Not used on iOS/Android.
}
void nsswitch_set_tint(void *sw_ptr, void *color) {
    (void)sw_ptr; (void)color;
}
#endif

// ============================================================
// Section 6: Activity rings and the share sheet
// ============================================================

#if TARGET_OS_OSX
static const char ap_share_picker_association_key;
#else
static const char ap_share_controller_association_key;
#endif

void *ap_ring_view_new(double width,
                       double height,
                       double center_x,
                       double center_y,
                       double radius,
                       double track_start_angle,
                       double track_end_angle,
                       double progress_start_angle,
                       double progress_end_angle,
                       double line_width,
                       double track_r,
                       double track_g,
                       double track_b,
                       double track_a,
                       double progress_r,
                       double progress_g,
                       double progress_b,
                       double progress_a) {
#if TARGET_OS_OSX
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0.0, 0.0, width, height)];
    if (!view) return NULL;
    [view setWantsLayer:YES];
    if (!view.layer) {
        view.layer = [CALayer layer];
    }
    view.layer.backgroundColor = NSColor.clearColor.CGColor;
#else
    UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, height)];
    if (!view) return NULL;
    view.backgroundColor = UIColor.clearColor;
#endif

    CGMutablePathRef track_path = CGPathCreateMutable();
    CGPathAddArc(track_path,
                 NULL,
                 (CGFloat)center_x,
                 (CGFloat)center_y,
                 (CGFloat)radius,
                 (CGFloat)track_start_angle,
                 (CGFloat)track_end_angle,
                 false);

    CGMutablePathRef progress_path = CGPathCreateMutable();
    CGPathAddArc(progress_path,
                 NULL,
                 (CGFloat)center_x,
                 (CGFloat)center_y,
                 (CGFloat)radius,
                 (CGFloat)progress_start_angle,
                 (CGFloat)progress_end_angle,
                 false);

    id track_color = nscolor_rgba(track_r, track_g, track_b, track_a);
    id progress_color = nscolor_rgba(progress_r, progress_g, progress_b, progress_a);

    CAShapeLayer *track_layer = [CAShapeLayer layer];
    track_layer.frame = CGRectMake(0.0, 0.0, width, height);
    track_layer.path = track_path;
    track_layer.fillColor = NULL;
    track_layer.strokeColor = track_color ? [track_color CGColor] : NULL;
    track_layer.lineWidth = (CGFloat)line_width;
    track_layer.lineCap = kCALineCapRound;

    CAShapeLayer *progress_layer = [CAShapeLayer layer];
    progress_layer.frame = CGRectMake(0.0, 0.0, width, height);
    progress_layer.path = progress_path;
    progress_layer.fillColor = NULL;
    progress_layer.strokeColor = progress_color ? [progress_color CGColor] : NULL;
    progress_layer.lineWidth = (CGFloat)line_width;
    progress_layer.lineCap = kCALineCapRound;

    [view.layer addSublayer:track_layer];
    [view.layer addSublayer:progress_layer];

    CGPathRelease(track_path);
    CGPathRelease(progress_path);

    return (void *)view;
}

static double ap_clamp_unit(double value) {
    if (value < 0.0) return 0.0;
    if (value > 1.0) return 1.0;
    return value;
}

static void ap_add_activity_ring_layers(CALayer *container_layer,
                                        double size,
                                        double center,
                                        double radius,
                                        double start_angle,
                                        double end_angle,
                                        double thickness,
                                        double progress_fraction,
                                        double r,
                                        double g,
                                        double b) {
    if (!container_layer || radius <= 0.0 || thickness <= 0.0) return;

    double clamped_progress = ap_clamp_unit(progress_fraction);
    double progress_end = start_angle + ((end_angle - start_angle) * clamped_progress);

    CGMutablePathRef track_path = CGPathCreateMutable();
    CGPathAddArc(track_path,
                 NULL,
                 (CGFloat)center,
                 (CGFloat)center,
                 (CGFloat)radius,
                 (CGFloat)start_angle,
                 (CGFloat)end_angle,
                 false);

    CGMutablePathRef progress_path = CGPathCreateMutable();
    CGPathAddArc(progress_path,
                 NULL,
                 (CGFloat)center,
                 (CGFloat)center,
                 (CGFloat)radius,
                 (CGFloat)start_angle,
                 (CGFloat)progress_end,
                 false);

    id track_color = nscolor_rgba(r * 0.26, g * 0.26, b * 0.26, 1.0);
    id progress_color = nscolor_rgba(r, g, b, 1.0);

    CAShapeLayer *track_layer = [CAShapeLayer layer];
    track_layer.frame = CGRectMake(0.0, 0.0, size, size);
    track_layer.path = track_path;
    track_layer.fillColor = NULL;
    track_layer.strokeColor = track_color ? [track_color CGColor] : NULL;
    track_layer.lineWidth = (CGFloat)thickness;
    track_layer.lineCap = kCALineCapRound;

    CAShapeLayer *progress_layer = [CAShapeLayer layer];
    progress_layer.frame = CGRectMake(0.0, 0.0, size, size);
    progress_layer.path = progress_path;
    progress_layer.fillColor = NULL;
    progress_layer.strokeColor = progress_color ? [progress_color CGColor] : NULL;
    progress_layer.lineWidth = (CGFloat)thickness;
    progress_layer.lineCap = kCALineCapRound;

    [container_layer addSublayer:track_layer];
    [container_layer addSublayer:progress_layer];

    CGPathRelease(track_path);
    CGPathRelease(progress_path);
}

void *ap_activity_rings_view_new(double size,
                                 double thickness,
                                 double gap,
                                 double move_progress,
                                 double exercise_progress,
                                 double stand_progress) {
#if TARGET_OS_OSX
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0.0, 0.0, size, size)];
    if (!view) return NULL;
    [view setWantsLayer:YES];
    if (!view.layer) {
        view.layer = [CALayer layer];
    }
    view.layer.backgroundColor = NSColor.clearColor.CGColor;
#else
    UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, size, size)];
    if (!view) return NULL;
    view.backgroundColor = UIColor.clearColor;
#endif

    CALayer *container_layer = view.layer;
    if (!container_layer) return (void *)view;

#if TARGET_OS_OSX
    CGColorRef black_cg = NSColor.blackColor.CGColor;
#else
    CGColorRef black_cg = UIColor.blackColor.CGColor;
#endif

    CAShapeLayer *background_layer = [CAShapeLayer layer];
    background_layer.frame = CGRectMake(0.0, 0.0, size, size);
    CGMutablePathRef background_path = CGPathCreateMutable();
    CGPathAddEllipseInRect(background_path, NULL, CGRectMake(0.0, 0.0, size, size));
    background_layer.path = background_path;
    background_layer.fillColor = black_cg;
    background_layer.strokeColor = black_cg;
    background_layer.lineWidth = 1.0;
    [container_layer addSublayer:background_layer];
    CGPathRelease(background_path);

    double center = size / 2.0;
    double outer_radius = center - (thickness / 2.0) - gap;
    double middle_radius = outer_radius - thickness - gap;
    double inner_radius = middle_radius - thickness - gap;
    double start_angle = -1.5707963267948966;
    double end_angle = 4.71238898038469;

    ap_add_activity_ring_layers(container_layer, size, center, outer_radius, start_angle, end_angle, thickness, move_progress, 250.0 / 255.0, 17.0 / 255.0, 79.0 / 255.0);
    ap_add_activity_ring_layers(container_layer, size, center, middle_radius, start_angle, end_angle, thickness, exercise_progress, 166.0 / 255.0, 1.0, 0.0);
    ap_add_activity_ring_layers(container_layer, size, center, inner_radius, start_angle, end_angle, thickness, stand_progress, 0.0, 1.0, 246.0 / 255.0);

    return (void *)view;
}

static NSMutableArray *ap_share_items_from_payload(NSString *text, NSString *url_string) {
    NSMutableArray *items = [NSMutableArray array];
    if (text && text.length) {
        [items addObject:text];
    }
    if (url_string && url_string.length) {
        NSURL *url = nil;
        if ([url_string containsString:@"://"]) {
            url = [NSURL URLWithString:url_string];
        } else {
            url = [NSURL fileURLWithPath:url_string];
        }
        if (url) {
            [items addObject:url];
        } else {
            [items addObject:url_string];
        }
    }
    return items;
}

#if TARGET_OS_OSX
void nssharingservicepicker_present(void *anchor_view_ptr,
                                    const char *text_cstr,
                                    const char *url_cstr) {
    NSView *anchor_view = (NSView *)anchor_view_ptr;
    if (!anchor_view) return;

    NSString *text = ap_string_from_cstr(text_cstr);
    NSString *url_string = ap_string_from_cstr(url_cstr);

    dispatch_async(dispatch_get_main_queue(), ^{
        if (!anchor_view.window) return;

        NSMutableArray *items = ap_share_items_from_payload(text, url_string);
        if (!items.count) return;

        NSSharingServicePicker *picker = [[NSSharingServicePicker alloc] initWithItems:items];
        if (!picker) return;

        NSRect rect = anchor_view.bounds;
        if (rect.size.width <= 0.0 || rect.size.height <= 0.0) {
            rect = NSMakeRect(0.0, 0.0, 1.0, 1.0);
        }

        objc_setAssociatedObject(anchor_view, &ap_share_picker_association_key, picker, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [picker showRelativeToRect:rect ofView:anchor_view preferredEdge:NSRectEdgeMinY];
        [picker release];
    });
}
#else
static UIViewController *ap_top_presenting_view_controller(UIView *anchor_view) {
    UIResponder *responder = anchor_view;
    while (responder) {
        if ([responder isKindOfClass:[UIViewController class]]) {
            UIViewController *controller = (UIViewController *)responder;
            while (controller.presentedViewController) {
                controller = controller.presentedViewController;
            }
            return controller;
        }
        responder = [responder nextResponder];
    }

    UIWindow *window = anchor_view.window;
    UIApplication *application = [UIApplication sharedApplication];
    if (!window && [application respondsToSelector:@selector(connectedScenes)]) {
        for (UIScene *scene in application.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *candidate in ((UIWindowScene *)scene).windows) {
                if (candidate.isKeyWindow) {
                    window = candidate;
                    break;
                }
            }
            if (window) break;
        }
    }
    if (!window && [application respondsToSelector:@selector(keyWindow)]) {
        window = application.keyWindow;
    }
    if (!window) return nil;

    UIViewController *controller = window.rootViewController;
    while (controller.presentedViewController) {
        controller = controller.presentedViewController;
    }
    return controller;
}

void uiactivityview_present(void *anchor_view_ptr,
                            const char *text_cstr,
                            const char *url_cstr,
                            const char *subject_cstr) {
    UIView *anchor_view = (UIView *)anchor_view_ptr;
    if (!anchor_view) return;

    NSString *text = ap_string_from_cstr(text_cstr);
    NSString *url_string = ap_string_from_cstr(url_cstr);
    NSString *subject = ap_string_from_cstr(subject_cstr);

    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *presenter = ap_top_presenting_view_controller(anchor_view);
        if (!presenter || [presenter isKindOfClass:[UIActivityViewController class]]) return;

        NSMutableArray *items = ap_share_items_from_payload(text, url_string);
        if (!items.count) return;

        UIActivityViewController *controller =
            [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
        if (!controller) return;

        if (subject && subject.length) {
            @try {
                [controller setValue:subject forKey:@"subject"];
            } @catch (__unused NSException *exception) {
            }
        }

        UIPopoverPresentationController *popover = controller.popoverPresentationController;
        if (popover) {
            popover.sourceView = anchor_view;
            CGRect rect = anchor_view.bounds;
            if (rect.size.width <= 0.0 || rect.size.height <= 0.0) {
                rect = CGRectMake(0.0, 0.0, 1.0, 1.0);
            }
            popover.sourceRect = rect;
        }

        objc_setAssociatedObject(anchor_view, &ap_share_controller_association_key, controller, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [presenter presentViewController:controller animated:NO completion:nil];
        [controller release];
    });
}
#endif

// ============================================================
// Section 5: CrystalActionDispatcher — dynamic ObjC class for
// button target-action routing to Crystal's CallbackRegistry
// ============================================================

// crystal_ui_callback_dispatch (declared in objc_bridge_internal.h) routes
// into UI::CallbackRegistry.call(tag).

// IMP for setTag: — stores the callback ID in the _tag ivar.
static void crystal_action_dispatcher_set_tag(id self, SEL _cmd, long long tag) {
    Ivar ivar = class_getInstanceVariable(object_getClass(self), "_tag");
    if (ivar) {
        *(NSInteger *)((uint8_t *)(__bridge void *)self + ivar_getOffset(ivar)) = (NSInteger)tag;
    }
}

// IMP for tag — returns the _tag ivar value.
static long long crystal_action_dispatcher_get_tag(id self, SEL _cmd) {
    Ivar ivar = class_getInstanceVariable(object_getClass(self), "_tag");
    if (ivar) {
        return (long long)(*(NSInteger *)((uint8_t *)(__bridge void *)self + ivar_getOffset(ivar)));
    }
    return 0;
}

// IMP for dispatch: — reads tag via the ivar and calls into Crystal.
static void crystal_action_dispatcher_dispatch(id self, SEL _cmd, id sender) {
    Ivar ivar = class_getInstanceVariable(object_getClass(self), "_tag");
    if (ivar) {
        NSInteger tag = *(NSInteger *)((uint8_t *)(__bridge void *)self + ivar_getOffset(ivar));
        crystal_ui_callback_dispatch((unsigned long long)tag);
    }
}

// Generic asset-pipeline interaction logger.
//
// STDERR.puts from Crystal does not reach the simulator's unified log
// stream (`xcrun simctl spawn booted log stream`). This helper emits a
// NUL-terminated C string via NSLog so user-action breadcrumbs (button
// taps, etc.) reach the unified logging system from sample apps.
//
// Kept in objc_bridge.m (not a sample-only file) so the same compiled
// .o supports both macOS and iOS hosts without a per-target wrapper.
void ap_voyager_interaction_log(const char *msg) {
    if (msg == NULL) {
        NSLog(@"[asset-pipeline] <null>");
        return;
    }
    NSLog(@"[asset-pipeline] %s", msg);
}

// Registers the CrystalActionDispatcher ObjC class at runtime.
// Must be called once before the AppKit / UIKit renderer creates any buttons.
void register_crystal_action_dispatcher(void) {
    // Guard: only register once
    if (objc_getClass("CrystalActionDispatcher") != Nil) {
        return;
    }

    Class cls = objc_allocateClassPair([NSObject class], "CrystalActionDispatcher", 0);
    if (!cls) return;

    // Add _tag ivar (NSInteger sized, pointer-aligned)
    class_addIvar(cls, "_tag", sizeof(NSInteger), __alignof__(NSInteger), @encode(NSInteger));

    // setTag: — "v@:q" (void, id, SEL, long long)
    class_addMethod(cls, sel_registerName("setTag:"),
                    (IMP)crystal_action_dispatcher_set_tag, "v@:q");

    // tag — "q@:" (long long, id, SEL)
    class_addMethod(cls, sel_registerName("tag"),
                    (IMP)crystal_action_dispatcher_get_tag, "q@:");

    // dispatch: — "v@:@" (void, id, SEL, id)
    class_addMethod(cls, sel_registerName("dispatch:"),
                    (IMP)crystal_action_dispatcher_dispatch, "v@:@");

    objc_registerClassPair(cls);
}

// ============================================================
// Accessibility helpers
// ============================================================

// [obj setEnabled:] when obj has an enabled state (an NSControl or UIControl).
// Returns 1 when it was set, 0 for a plain view, which is left alone.
int ap_set_enabled_if_responds(void *obj, int enabled) {
    if (!obj) return 0;
    id receiver = (__bridge id)obj;
    SEL set_enabled = @selector(setEnabled:);
    if (![receiver respondsToSelector:set_enabled]) return 0;
    ((void (*)(id, SEL, BOOL))objc_msgSend)(receiver, set_enabled, (BOOL)(enabled != 0));
    return 1;
}

// Adds a named accessibility action to a view. Running it calls Crystal
// (`crystal_ui_callback_dispatch(token)`). Returns 1 when the action was added.
int ap_view_add_accessibility_custom_action(void *view_pointer, const char *name, unsigned long long token) {
    if (!view_pointer || !name) return 0;
    NSString *action_name = [NSString stringWithUTF8String:name];
    if (!action_name) return 0;
#if TARGET_OS_OSX
    NSView *view = (__bridge NSView *)view_pointer;
    NSAccessibilityCustomAction *action =
        [[NSAccessibilityCustomAction alloc] initWithName:action_name
                                                  handler:^BOOL(void) {
                                                      crystal_ui_callback_dispatch(token);
                                                      return YES;
                                                  }];
    NSArray<NSAccessibilityCustomAction *> *list_of_existing_actions = view.accessibilityCustomActions;
    NSMutableArray<NSAccessibilityCustomAction *> *list_of_actions =
        list_of_existing_actions ? [NSMutableArray arrayWithArray:list_of_existing_actions] : [NSMutableArray array];
    [list_of_actions addObject:action];
    view.accessibilityCustomActions = list_of_actions;
#else
    UIView *view = (__bridge UIView *)view_pointer;
    UIAccessibilityCustomAction *action =
        [[UIAccessibilityCustomAction alloc] initWithName:action_name
                                            actionHandler:^BOOL(UIAccessibilityCustomAction *_Nonnull custom_action) {
                                                (void)custom_action;
                                                crystal_ui_callback_dispatch(token);
                                                return YES;
                                            }];
    NSArray<UIAccessibilityCustomAction *> *list_of_existing_actions = view.accessibilityCustomActions;
    NSMutableArray<UIAccessibilityCustomAction *> *list_of_actions =
        list_of_existing_actions ? [NSMutableArray arrayWithArray:list_of_existing_actions] : [NSMutableArray array];
    [list_of_actions addObject:action];
    view.accessibilityCustomActions = list_of_actions;
#endif
#if !__has_feature(objc_arc)
    [action release];
#endif
    return 1;
}

// ============================================================
// Resolved geometry and focus helpers
// ============================================================

// The view's frame in its superview.
BridgeCGRect objc_get_frame(void *view) {
    BridgeCGRect result = {0.0, 0.0, 0.0, 0.0};
    if (!view) return result;
    BridgeRect frame = [(BridgeView *)view frame];
    result.x = frame.origin.x;
    result.y = frame.origin.y;
    result.width = frame.size.width;
    result.height = frame.size.height;
    return result;
}

// Runs the layout of a view and everything inside it now, so a spec can
// read frames on the same turn.
void objc_layout_now(void *view) {
    if (!view) return;
#if TARGET_OS_OSX
    [(BridgeView *)view layoutSubtreeIfNeeded];
#else
    [(BridgeView *)view setNeedsLayout];
    [(BridgeView *)view layoutIfNeeded];
#endif
}

// Makes the view its window's first responder. Returns false when the view
// is in no window yet, or the window refuses.
bool ap_view_become_first_responder(void *view_pointer) {
    if (!view_pointer) return false;
#if TARGET_OS_OSX
    NSView *view = (NSView *)view_pointer;
    NSWindow *window = view.window;
    if (!window) return false;
    return [window makeFirstResponder:view] ? true : false;
#else
    return [(BridgeView *)view_pointer becomeFirstResponder] ? true : false;
#endif
}

// ============================================================
// Text field style (UI::TextFieldStyle::Plain, UI::TextField#placeholder_color)
// ============================================================

// Takes the border, bezel and background off a text field, so the app's own
// surface shows around the platform's text. The system focus ring stays: AppKit
// draws it around the field's bounds when the field has keyboard focus.
void ap_text_field_use_plain_style(void *field_pointer) {
#if TARGET_OS_OSX
    if (!field_pointer) return;
    NSTextField *field = (__bridge NSTextField *)field_pointer;
    if (![field isKindOfClass:[NSTextField class]]) return;
    field.bordered = NO;
    field.bezeled = NO;
    field.drawsBackground = NO;
#else
    (void)field_pointer;
#endif
}

// Draws the field's placeholder in `color` (an NSColor), in the field's font.
void ap_text_field_set_placeholder_color(void *field_pointer, void *color_pointer) {
#if TARGET_OS_OSX
    if (!field_pointer || !color_pointer) return;
    NSTextField *field = (__bridge NSTextField *)field_pointer;
    if (![field isKindOfClass:[NSTextField class]]) return;
    NSString *placeholder = field.placeholderString ?: field.placeholderAttributedString.string;
    if (placeholder.length == 0) return;
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    attributes[NSForegroundColorAttributeName] = (__bridge NSColor *)color_pointer;
    if (field.font) attributes[NSFontAttributeName] = field.font;
    NSAttributedString *styled = [[NSAttributedString alloc] initWithString:placeholder attributes:attributes];
    field.placeholderAttributedString = styled;
#if !__has_feature(objc_arc)
    [styled release];
#endif
#else
    (void)field_pointer;
    (void)color_pointer;
#endif
}

// 1 when a text field draws no border, bezel or background. For specs.
int ap_text_field_is_plain(void *field_pointer) {
#if TARGET_OS_OSX
    if (!field_pointer) return 0;
    NSTextField *field = (__bridge NSTextField *)field_pointer;
    if (![field isKindOfClass:[NSTextField class]]) return 0;
    return (!field.isBordered && !field.isBezeled && !field.drawsBackground) ? 1 : 0;
#else
    (void)field_pointer;
    return 0;
#endif
}

// 1 when a text field draws the system focus ring when it has focus. For specs.
int ap_text_field_shows_focus_ring(void *field_pointer) {
#if TARGET_OS_OSX
    if (!field_pointer) return 0;
    NSTextField *field = (__bridge NSTextField *)field_pointer;
    if (![field isKindOfClass:[NSTextField class]]) return 0;
    return field.focusRingType == NSFocusRingTypeNone ? 0 : 1;
#else
    (void)field_pointer;
    return 0;
#endif
}

// 1 when a text field's placeholder carries its own color. For specs.
int ap_text_field_has_placeholder_color(void *field_pointer) {
#if TARGET_OS_OSX
    if (!field_pointer) return 0;
    NSTextField *field = (__bridge NSTextField *)field_pointer;
    if (![field isKindOfClass:[NSTextField class]]) return 0;
    NSAttributedString *styled = field.placeholderAttributedString;
    if (styled.length == 0) return 0;
    return [styled attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] ? 1 : 0;
#else
    (void)field_pointer;
    return 0;
#endif
}

// ============================================================
// Layout fill (UI::View#fill_horizontal, UI::ScrollView#fill_vertical)
// ============================================================

#if TARGET_OS_OSX
static char kAPFillsHorizontallyKey;
static char kAPFillWidthConstraintKey;
static char kAPRowDistributionSetForFillKey;

// How a view marked with ap_view_fill_horizontally fills: 1 gives way along a
// row only, 2 also takes a column's width. 0 for a view that was never marked.
static NSInteger ap_fill_mode(NSView *view) {
    NSNumber *mode = objc_getAssociatedObject(view, &kAPFillsHorizontallyKey);
    return mode ? mode.integerValue : 0;
}
#endif

// Marks a view as one that fills its stack's width. It hugs its content
// weakly, so a row stretches it and not its siblings, and it resists
// compression one step less than a control does by default, so text wider
// than the space given wraps or truncates inside that space: its siblings keep their
// widths, the row keeps its width, and a column's width constraint holds. `takes_stack_width` is 0 for a view with a width limit of its own:
// that view still gives way along a row, and keeps its limit in a column.
// ap_stack_place_filling_children does the part that needs the stack.
void ap_view_fill_horizontally(void *view_pointer, int takes_stack_width) {
#if TARGET_OS_OSX
    if (!view_pointer) return;
    NSView *view = (__bridge NSView *)view_pointer;
    // One below the default low hugging of a label, a text field or a plain
    // view, so in a row the filling child is always the one stretched,
    // wherever it sits.
    [view setContentHuggingPriority:(NSLayoutPriorityDefaultLow - 1) forOrientation:NSLayoutConstraintOrientationHorizontal];
    [view setContentCompressionResistancePriority:(NSLayoutPriorityDefaultHigh - 1) forOrientation:NSLayoutConstraintOrientationHorizontal];
    objc_setAssociatedObject(view, &kAPFillsHorizontallyKey, @(takes_stack_width ? 2 : 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
#else
    (void)view_pointer;
    (void)takes_stack_width;
#endif
}

// Whether a view was marked to take its stack's width (a filling child of a
// column, or a filling row of a list that places its rows by frame).
int ap_view_takes_stack_width(void *view_pointer) {
#if TARGET_OS_OSX
    if (!view_pointer) return 0;
    return ap_fill_mode((__bridge NSView *)view_pointer) == 2 ? 1 : 0;
#else
    (void)view_pointer;
    return 0;
#endif
}

// The width of a view as its stack lays it out: its alignment rectangle, which
// for a text field is the frame less the field's alignment insets.
double ap_view_alignment_width(void *view_pointer) {
#if TARGET_OS_OSX
    if (!view_pointer) return 0.0;
    NSView *view = (__bridge NSView *)view_pointer;
    return [view alignmentRectForFrame:view.frame].size.width;
#else
    (void)view_pointer;
    return 0.0;
#endif
}

// Releases the width constraint a filling child of a column holds, once the
// child has left that column (removing it already deactivated the constraint).
void ap_view_forget_fill_width(void *view_pointer) {
#if TARGET_OS_OSX
    if (!view_pointer) return;
    NSView *view = (__bridge NSView *)view_pointer;
    objc_setAssociatedObject(view, &kAPFillWidthConstraintKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
#else
    (void)view_pointer;
#endif
}

// The empty view a `HStack#natural_widths` row keeps after its last child.
#if !TARGET_OS_OSX
static char kAPTrailingSpaceKey;
#endif

// Shows one empty view as the last arranged view of a horizontal stack, where
// it takes the spare width, or takes it out. A second call changes nothing.
void ap_stack_set_trailing_space(void *stack_pointer, int present) {
#if TARGET_OS_OSX
    (void)stack_pointer;
    (void)present;
#else
    if (!stack_pointer) return;
    UIStackView *stack = (__bridge UIStackView *)stack_pointer;
    UIView *space = objc_getAssociatedObject(stack, &kAPTrailingSpaceKey);
    if (!present) {
        if (!space) return;
        [stack removeArrangedSubview:space];
        [space removeFromSuperview];
        objc_setAssociatedObject(stack, &kAPTrailingSpaceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!space) {
        space = [[UIView alloc] init];
        space.translatesAutoresizingMaskIntoConstraints = NO;
        // In a row without a width of its own the space is empty.
        NSLayoutConstraint *empty = [space.widthAnchor constraintEqualToConstant:0];
        empty.priority = 1;
        empty.active = YES;
        objc_setAssociatedObject(stack, &kAPTrailingSpaceKey, space, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
#if !__has_feature(objc_arc)
        [space release];
#endif
    }
    if (stack.arrangedSubviews.lastObject == space) return;
    [stack removeArrangedSubview:space];
    [stack addArrangedSubview:space];
#endif
}

// Gives one arranged view of a horizontal stack its horizontal compression
// resistance and the space after it (`UI::Layout::NaturalWidthRow`).
void ap_stack_place_child(void *stack_pointer, void *child_pointer, float resistance, double space_after) {
#if TARGET_OS_OSX
    (void)stack_pointer;
    (void)child_pointer;
    (void)resistance;
    (void)space_after;
#else
    if (!stack_pointer || !child_pointer) return;
    UIView *child = (__bridge UIView *)child_pointer;
    [child setContentCompressionResistancePriority:resistance forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *stack = (__bridge UIStackView *)stack_pointer;
    [stack setCustomSpacing:space_after afterView:child];
#endif
}

#if !TARGET_OS_OSX
// Lays out each view inside *view* that was laid out before. A button without
// an id takes a new label when a neighbor comes, leaves or moves, and the new
// label counts only after a layout.
static void ap_show_changes(UIView *view) {
    if ([view isKindOfClass:[UIStackView class]]) {
        for (UIView *child in view.subviews) ap_show_changes(child);
        return;
    }
    if (view.bounds.size.width <= 0) return;
    [view setNeedsLayout];
    [view layoutIfNeeded];
}

// Offers each view inside *view* that was laid out before all the width it
// wants. A button that keeps its id goes on reporting the width it was
// squeezed to; after this it reports the width of its own content again.
static void ap_measure_at_full_width(UIView *view) {
    if ([view isKindOfClass:[UIStackView class]]) {
        for (UIView *child in view.subviews) ap_measure_at_full_width(child);
        return;
    }
    CGRect bounds = view.bounds;
    if (bounds.size.width <= 0) return;
    bounds.size.width = UILayoutFittingExpandedSize.width;
    view.bounds = bounds;
    [view invalidateIntrinsicContentSize];
}
#endif

// Measures every view of a changed horizontal stack again, as at a first
// mount. All of them show their changes before the first one is measured:
// laying out one view lays out the whole stack, which would squeeze the views
// measured before it.
void ap_stack_measure_children(void *stack_pointer) {
#if TARGET_OS_OSX
    (void)stack_pointer;
#else
    if (!stack_pointer) return;
    UIStackView *stack = (__bridge UIStackView *)stack_pointer;
    ap_show_changes(stack);
    ap_measure_at_full_width(stack);
    [stack setNeedsLayout];
#endif
}

// Lets a view take the height its stack has left: the weakest vertical
// hugging and compression resistance, so the stack stretches it to absorb
// leftover height and may shrink it when the window is small.
void ap_view_fill_vertically(void *view_pointer) {
#if TARGET_OS_OSX
    if (!view_pointer) return;
    NSView *view = (__bridge NSView *)view_pointer;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [view setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
    [view setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
#else
    (void)view_pointer;
#endif
}

// Gives the filling children of an NSStackView what they need from the stack.
// Called once when the stack is mounted and again when a patch puts a child
// in or takes one out; a stack with no filling child is left as it is.
//
// A column: each filling child that takes the stack's width gets one width
// constraint equal to the stack's width less its left and right insets. The
// constraint is made once per child and stack and is kept on the child.
//
// A row: with a filling child the row uses the Fill distribution, which
// stretches the child with the weakest hugging; when the last filling child
// leaves, the row goes back to the distribution it had. A row with a
// distribution of its own (Fill for Alignment::Fill, FillEqually) keeps it.
void ap_stack_place_filling_children(void *stack_pointer) {
#if TARGET_OS_OSX
    if (!stack_pointer) return;
    NSStackView *stack = (__bridge NSStackView *)stack_pointer;
    if (![stack isKindOfClass:[NSStackView class]]) return;

    if (stack.orientation == NSUserInterfaceLayoutOrientationVertical) {
        NSEdgeInsets insets = stack.edgeInsets;
        CGFloat inset_width = insets.left + insets.right;
        for (NSView *child in stack.arrangedSubviews) {
            if (ap_fill_mode(child) != 2) continue;
            NSLayoutConstraint *held = objc_getAssociatedObject(child, &kAPFillWidthConstraintKey);
            if (held && held.active && held.secondItem == stack) continue;
            if (held) held.active = NO;
            NSLayoutConstraint *fill_width =
                [child.widthAnchor constraintEqualToAnchor:stack.widthAnchor constant:-inset_width];
            fill_width.priority = NSLayoutPriorityRequired;
            fill_width.active = YES;
            objc_setAssociatedObject(child, &kAPFillWidthConstraintKey, fill_width, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    BOOL has_filling_child = NO;
    for (NSView *child in stack.arrangedSubviews) {
        if (ap_fill_mode(child) != 0) {
            has_filling_child = YES;
            break;
        }
    }
    NSNumber *previous_distribution = objc_getAssociatedObject(stack, &kAPRowDistributionSetForFillKey);
    if (has_filling_child && !previous_distribution && stack.distribution == NSStackViewDistributionGravityAreas) {
        objc_setAssociatedObject(stack, &kAPRowDistributionSetForFillKey, @(stack.distribution), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        stack.distribution = NSStackViewDistributionFill;
    } else if (!has_filling_child && previous_distribution) {
        stack.distribution = (NSStackViewDistribution)previous_distribution.integerValue;
        objc_setAssociatedObject(stack, &kAPRowDistributionSetForFillKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
#else
    (void)stack_pointer;
#endif
}
