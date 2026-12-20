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
