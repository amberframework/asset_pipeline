// overlays_capture_helper.m — the window half of the C6a overlays capture
// tool (capture_overlays_scene.cr), copied from the effect catalog’s helper:
// a key window on a 2x screen, its appearance, PNGs of the window as the
// window server composites it (cropped to one view by its accessibility
// identifier), the native view behind an identifier so the tool can pose a
// state, and a PNG of the window together with its popover windows.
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
  g_window = [[CaptureWindow alloc] initWithContentRect:NSMakeRect(80, 360, width, height)
                                              styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
  g_window.title = @"Overlays";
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

// The native view with `identifier` (+0), or NULL.
void *capture_find_view(const char *identifier) {
  return (__bridge void *)find_view(g_window.contentView, [NSString stringWithUTF8String:identifier]);
}

typedef CGImageRef (*CreateImageFromArrayFunction)(CGRect, CFArrayRef, uint32_t);

// Writes a PNG of the main window and every other visible window of this
// app (the popover), cropped to their union with 24 points of margin.
// 0 on success.
int32_t capture_png_with_popovers(const char *path) {
  static CreateImageFromArrayFunction create_image = NULL;
  if (!create_image) create_image = (CreateImageFromArrayFunction)dlsym(RTLD_DEFAULT, "CGWindowListCreateImageFromArray");
  if (!create_image) return 1;
  NSMutableArray *numbers = [NSMutableArray array];
  NSRect unionFrame = NSZeroRect;
  for (NSWindow *window in NSApp.windows) {
    if (getenv("OVERLAYS_CAPTURE_DEBUG")) NSLog(@"window %@ number %ld visible %d level %ld frame %@", NSStringFromClass([window class]), (long)window.windowNumber, window.isVisible, (long)window.level, NSStringFromRect(window.frame));
    if (!window.isVisible) continue;
    // Front to back: the popover windows before the main window.
    if (window == g_window) [numbers addObject:@(window.windowNumber)];
    else [numbers insertObject:@(window.windowNumber) atIndex:0];
    unionFrame = NSIsEmptyRect(unionFrame) ? window.frame : NSUnionRect(unionFrame, window.frame);
  }
  if (numbers.count == 0) return 2;
  CGFloat primaryHeight = NSScreen.screens.firstObject.frame.size.height;
  CGRect bounds = CGRectMake(unionFrame.origin.x - 24, primaryHeight - NSMaxY(unionFrame) - 24,
                             unionFrame.size.width + 48, unionFrame.size.height + 48);
  CFMutableArrayRef ids = CFArrayCreateMutable(NULL, (CFIndex)numbers.count, NULL);
  for (NSNumber *number in numbers) CFArrayAppendValue(ids, (const void *)(uintptr_t)number.unsignedIntValue);
  CGImageRef image = create_image(bounds, ids, 0);
  CFRelease(ids);
  if (!image) return 3;
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:image];
  CGImageRelease(image);
  NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
  return [png writeToFile:[NSString stringWithUTF8String:path] atomically:YES] ? 0 : 4;
}

static NSView *find_view_of_class(NSView *view, NSString *className) {
  if ([NSStringFromClass([view class]) containsString:className]) return view;
  for (NSView *subview in view.subviews) {
    NSView *found = find_view_of_class(subview, className);
    if (found) return found;
  }
  return nil;
}

// The first view inside the view with `identifier` whose class name contains
// `className` (+0), or NULL. The Swift overlay views are found this way.
void *capture_find_view_of_class(const char *identifier, const char *className) {
  NSView *section = find_view(g_window.contentView, [NSString stringWithUTF8String:identifier]);
  if (!section) return NULL;
  return (__bridge void *)find_view_of_class(section, [NSString stringWithUTF8String:className]);
}
