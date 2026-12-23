#import <AppKit/AppKit.h>

int objc_capture_view_offscreen(void *pair, const char *path, double width, double height);

// Stop a missed guard before AppKit tries to rasterize an invalid rectangle.
@interface APCaptureProbe : NSObject
@property(nonatomic) BOOL accessed;
@end

@implementation APCaptureProbe
- (NSView *)contentView {
    self.accessed = YES;
    return nil;
}
@end

int ap_probe_capture(const char *path, double width, double height, bool *accessed) {
    APCaptureProbe *probe = [[APCaptureProbe alloc] init];
    void *pair[] = {NULL, probe};
    int result = objc_capture_view_offscreen(pair, path, width, height);
    *accessed = probe.accessed;
    [probe release];
    return result;
}

// Control only the initial pixel dimensions, independent of the runner's display.
// AppKit still draws the view and the production helper encodes and writes the PNG.
@interface APCaptureView : NSView
@property(nonatomic, assign) NSBitmapImageRep *cachedBitmap;
@property(nonatomic) BOOL replaced;
@end

@implementation APCaptureView
- (NSBitmapImageRep *)bitmapImageRepForCachingDisplayInRect:(NSRect)rect {
    return self.cachedBitmap;
}

- (void)cacheDisplayInRect:(NSRect)rect toBitmapImageRep:(NSBitmapImageRep *)bitmap {
    self.replaced = bitmap != self.cachedBitmap;
    [super cacheDisplayInRect:rect toBitmapImageRep:bitmap];
}
@end

int ap_capture_with_cache(const char *path, double width, double height,
                          uint16_t cached_width, uint16_t cached_height, bool *replaced) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect bounds = NSMakeRect(0, 0, width, height);
        NSWindow *window = [[NSWindow alloc] initWithContentRect:bounds
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
        APCaptureView *view = [[APCaptureView alloc] initWithFrame:bounds];
        [window setContentView:view];
        NSBitmapImageRep *cached = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
            pixelsWide:cached_width pixelsHigh:cached_height bitsPerSample:8 samplesPerPixel:4
            hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
            bytesPerRow:0 bitsPerPixel:0];
        [cached setSize:bounds.size];
        view.cachedBitmap = cached;
        void *pair[] = {NULL, window};
        int result = objc_capture_view_offscreen(pair, path, width, height);
        *replaced = view.replaced;
        view.cachedBitmap = nil;
        [cached release];
        [view release];
        [window release];
        return result;
    }
}

void objc_paint_window_background(void *pair);
void *hig_host_screen(void *content, bool fills_window, bool centered);

// Put *view* in a window, capture it with the production helper, and return
// the picture it wrote.
static NSBitmapImageRep *captured(NSView *view, const char *path, NSString *appearance, bool background) {
    NSRect bounds = [view frame];
    NSWindow *window = [[NSWindow alloc] initWithContentRect:bounds
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    [window setAppearance:[NSAppearance appearanceNamed:appearance]];
    [window setContentView:view];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    void *pair[] = {NULL, window};
    if (background) objc_paint_window_background(pair);
    int result = objc_capture_view_offscreen(pair, path, bounds.size.width, bounds.size.height);
    [window setContentView:nil];
    [window release];
    if (!result) return nil;
    return [NSBitmapImageRep imageRepWithContentsOfFile:[NSString stringWithUTF8String:path]];
}

static uint8_t alpha_at(NSBitmapImageRep *picture, NSInteger x, NSInteger y) {
    return (uint8_t)lround([[picture colorAtX:x y:y] alphaComponent] * 255.0);
}

// Capture a label whose color has *opacity*. Returns the strongest alpha in
// the picture, or -1. *visible* reports that no view stayed hidden.
int ap_capture_label(const char *path, double opacity, bool *visible) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSView *root = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 60)] autorelease];
        NSTextField *label = [NSTextField labelWithString:@"MMMM"];
        [label setFont:[NSFont boldSystemFontOfSize:30]];
        [label setTextColor:[NSColor colorWithDeviceWhite:0 alpha:opacity]];
        [label setFrame:NSMakeRect(0, 5, 200, 45)];
        [root addSubview:label];
        NSBitmapImageRep *picture = captured(root, path, NSAppearanceNameAqua, false);
        *visible = ![label isHidden];
        for (NSView *inner in [label subviews]) *visible = *visible && ![inner isHidden];
        if (!picture) return -1;
        uint8_t strongest = 0;
        for (NSInteger x = 0; x < [picture pixelsWide]; x++)
            for (NSInteger y = 0; y < [picture pixelsHigh]; y++)
                strongest = MAX(strongest, alpha_at(picture, x, y));
        return strongest;
    }
}

// Capture an empty screen. Returns its red level where every pixel is opaque,
// -2 where every pixel is clear and -1 otherwise.
int ap_capture_empty_screen(const char *path, bool dark, bool background) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSView *root = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 8, 8)] autorelease];
        NSBitmapImageRep *picture = captured(root, path,
            dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua, background);
        if (!picture) return -1;
        uint8_t first = alpha_at(picture, 0, 0);
        for (NSInteger x = 0; x < [picture pixelsWide]; x++)
            for (NSInteger y = 0; y < [picture pixelsHigh]; y++)
                if (alpha_at(picture, x, y) != first) return -1;
        if (first == 0) return -2;
        if (first != 255) return -1;
        return (int)lround([[picture colorAtX:0 y:0] redComponent] * 255.0);
    }
}

// Host a 100 x 40 screen in a 300 x 200 window and report the frame it gets,
// measured from the top left.
void ap_host_screen(bool fills_window, bool centered, double frame[4]) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSView *screen = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
        NSLayoutConstraint *width = [screen.widthAnchor constraintEqualToConstant:100];
        NSLayoutConstraint *height = [screen.heightAnchor constraintEqualToConstant:40];
        width.priority = height.priority = NSLayoutPriorityDefaultLow; // weaker than the window
        width.active = height.active = YES;
        NSView *host = [(NSView *)hig_host_screen(screen, fills_window, centered) autorelease];
        NSWindow *window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO] autorelease];
        [window setReleasedWhenClosed:NO];
        [window setContentView:host];
        [host layoutSubtreeIfNeeded];
        NSRect got = [screen frame];
        frame[0] = got.origin.x;
        frame[1] = 200 - NSMaxY(got);
        frame[2] = got.size.width;
        frame[3] = got.size.height;
    }
}
