// capture_helper.m — the window half of the surfaces catalog capture tool
// (capture_surfaces_scene.cr): a key window on a 2x screen, its appearance,
// and PNGs of the window as the window server composites it, cropped to one
// view by its accessibility identifier, so animations are caught mid-motion.
#import <AppKit/AppKit.h>
#import <dlfcn.h>

typedef CGImageRef (*CreateImageFunction)(CGRect, uint32_t, uint32_t, uint32_t);

@interface CaptureApplication : NSApplication
@end
@implementation CaptureApplication
- (BOOL)isActive { return YES; }
@end

@interface CaptureWindow : NSWindow
@end
@implementation CaptureWindow
- (BOOL)isKeyWindow { return YES; }
- (BOOL)isMainWindow { return YES; }
- (BOOL)canBecomeKeyWindow { return YES; }
@end

static CaptureWindow *g_window;

double capture_screen_scale(void) {
  [CaptureApplication sharedApplication];
  return NSScreen.mainScreen.backingScaleFactor;
}

void capture_create_window(double width, double height) {
  NSApplication *app = [CaptureApplication sharedApplication];
  [app setActivationPolicy:NSApplicationActivationPolicyRegular];
  g_window = [[CaptureWindow alloc] initWithContentRect:NSMakeRect(80, 80, width, height)
                                              styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
  g_window.title = @"Surfaces";
  [g_window makeKeyAndOrderFront:nil];
}

void capture_set_appearance(int32_t dark) {
  g_window.appearance = [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
}

void capture_set_content(void *view) {
  g_window.contentView = (__bridge NSView *)view;
}

void capture_pump(double seconds) {
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while ([end timeIntervalSinceNow] > 0) {
    NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]
                                           inMode:NSDefaultRunLoopMode dequeue:YES];
    if (event) [NSApp sendEvent:event];
  }
}

static NSView *find_view(NSView *view, NSString *identifier) {
  if ([view.accessibilityIdentifier isEqualToString:identifier]) return view;
  for (NSView *subview in view.subviews) {
    NSView *found = find_view(subview, identifier);
    if (found) return found;
  }
  return nil;
}

// Writes a PNG of the window cropped to the view with `identifier` (the
// whole window when it is NULL), with 24 pixels of margin. 0 on success.
int32_t capture_png(const char *identifier, const char *path) {
  static CreateImageFunction create_image = NULL;
  if (!create_image) create_image = (CreateImageFunction)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
  if (!create_image) return 1;
  CGImageRef image = create_image(CGRectNull, 1 << 3, (uint32_t)g_window.windowNumber, 1 | 8);
  if (!image) return 2;
  CGFloat scale = (CGFloat)CGImageGetWidth(image) / g_window.frame.size.width;
  CGRect crop = CGRectMake(0, 0, CGImageGetWidth(image), CGImageGetHeight(image));
  if (identifier) {
    NSView *view = find_view(g_window.contentView, [NSString stringWithUTF8String:identifier]);
    if (!view) { CGImageRelease(image); return 3; }
    NSRect inWindow = [view convertRect:view.bounds toView:nil];
    CGFloat padding = 24;
    crop = CGRectMake(floor(inWindow.origin.x * scale - padding),
                      floor((g_window.frame.size.height - NSMaxY(inWindow)) * scale - padding),
                      ceil(inWindow.size.width * scale + 2 * padding),
                      ceil(inWindow.size.height * scale + 2 * padding));
  }
  CGImageRef cropped = CGImageCreateWithImageInRect(image, crop);
  CGImageRelease(image);
  if (!cropped) return 4;
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:cropped];
  CGImageRelease(cropped);
  NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
  return [png writeToFile:[NSString stringWithUTF8String:path] atomically:YES] ? 0 : 5;
}
