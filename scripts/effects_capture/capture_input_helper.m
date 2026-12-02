// capture_input_helper.m — mouse input for the control-shape capture tool
// (capture_control_shapes.cr): a left mouse-down or mouse-up at a point
// inside the view with an accessibility identifier, sent through the
// capture window, so a control drawn with layers shows its pressed look and
// its selection exactly as a click makes them. Used with capture_helper.m.
#import <AppKit/AppKit.h>

static NSView *input_find_view(NSView *view, NSString *identifier) {
  if ([view.accessibilityIdentifier isEqualToString:identifier]) return view;
  for (NSView *subview in view.subviews) {
    NSView *found = input_find_view(subview, identifier);
    if (found) return found;
  }
  return nil;
}

// Sends a mouse-down (down = 1) or mouse-up (down = 0) at the point
// (fraction_x, fraction_y) of the view's bounds, measured from its leading
// and top edges. 0 on success, 1 when there is no window, 2 when no view
// carries the identifier.
int32_t capture_mouse(const char *identifier, double fraction_x, double fraction_y, int32_t down) {
  NSWindow *window = NSApp.windows.firstObject;
  if (!window) return 1;
  NSView *view = input_find_view(window.contentView, [NSString stringWithUTF8String:identifier]);
  if (!view) return 2;
  NSRect bounds = view.bounds;
  CGFloat y = view.isFlipped ? bounds.size.height * fraction_y : bounds.size.height * (1 - fraction_y);
  NSPoint inWindow = [view convertPoint:NSMakePoint(bounds.size.width * fraction_x, y) toView:nil];
  NSEvent *event = [NSEvent mouseEventWithType:down ? NSEventTypeLeftMouseDown : NSEventTypeLeftMouseUp
                                      location:inWindow
                                 modifierFlags:0
                                     timestamp:[NSProcessInfo processInfo].systemUptime
                                  windowNumber:window.windowNumber
                                       context:nil
                                   eventNumber:0
                                    clickCount:1
                                      pressure:down ? 1.0 : 0.0];
  [window sendEvent:event];
  return 0;
}
