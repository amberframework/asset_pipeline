// value_motion_helper.m — presses a control in the capture window for the
// value motion capture tool (capture_value_motion_scene.cr): a mouse down and
// up at a point inside the view with an accessibility identifier, so the
// control runs its own click (an NSStepper arrow, a checkbox).
#import <AppKit/AppKit.h>

static NSView *value_motion_find_view(NSView *view, NSString *identifier) {
  if ([view.accessibilityIdentifier isEqualToString:identifier]) return view;
  for (NSView *subview in view.subviews) {
    NSView *found = value_motion_find_view(subview, identifier);
    if (found) return found;
  }
  return nil;
}

// Clicks the view with `identifier` at (`fx`, `fy`), fractions of its width
// and height from its top-left corner. 0 on success, 1 when no view has the
// identifier.
int32_t value_motion_click(const char *identifier, double fx, double fy) {
  NSWindow *window = NSApp.keyWindow ?: NSApp.windows.firstObject;
  NSView *view = value_motion_find_view(window.contentView, [NSString stringWithUTF8String:identifier]);
  if (!view) return 1;
  NSRect bounds = view.bounds;
  CGFloat y = view.isFlipped ? bounds.size.height * fy : bounds.size.height * (1 - fy);
  NSPoint inWindow = [view convertPoint:NSMakePoint(bounds.size.width * fx, y) toView:nil];
  NSEvent *down = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:inWindow modifierFlags:0
                                    timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
                                      context:nil eventNumber:0 clickCount:1 pressure:1];
  NSEvent *up = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:inWindow modifierFlags:0
                                  timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
                                    context:nil eventNumber:0 clickCount:1 pressure:0];
  // The control's tracking loop takes the mouse up from the queue.
  [NSApp postEvent:up atStart:NO];
  [window sendEvent:down];
  return 0;
}
