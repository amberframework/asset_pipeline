// objc_bridge_visible_rows.m — the AppKit side of visible-row mounting
// (phase 3 of the view-layer plan).
//
// A `UI::ScrollView` whose content is a `UI::VStack` mounts only the rows
// that are on screen; every other row is a placeholder view of the row's
// height. These helpers make the placeholders, report which rows of the
// stack meet the scroll view's visible rect, and tell Crystal when that
// rect moves (scrolling, or a window resize).
//
// Memory: the bridge does not use ARC. `ap_row_placeholder_new` and
// `ap_scroll_view_observe_visible_rect` return +1 objects the Crystal
// handle (or `ap_scroll_view_stop_observing`) releases.
//
// macOS only; the UIKit renderer mounts every row for now.

#include "objc_bridge_internal.h"

#if TARGET_OS_OSX

// A row slot: the stack's arranged view for one row, for as long as the row
// is in the list. It holds the row's view while the row is mounted and is
// empty (a placeholder) while it is not. Its height is a required constraint
// that changes only when a mounted row measures another height, so putting
// a row in or taking it out lays out that slot alone, never the whole stack
// (the other rows keep their frames, and their controls see no geometry
// change).
static NSString *const kAPRowSlotHeight = @"ap.row-slot.height";

void *ap_row_slot_new(double height) {
    NSView *slot = [[NSView alloc] initWithFrame:NSZeroRect];
    slot.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *pin = [slot.heightAnchor constraintEqualToConstant:height];
    pin.identifier = kAPRowSlotHeight;
    pin.active = YES;
    return slot;
}

static NSLayoutConstraint *ap_row_slot_height(NSView *slot) {
    for (NSLayoutConstraint *constraint in slot.constraints) {
        if ([constraint.identifier isEqualToString:kAPRowSlotHeight]) return constraint;
    }
    return nil;
}

// Puts *row* in *slot* (taking out whatever it held), pinned to its edges,
// and sets the slot's height to the row's fitting height at *width*
// (the slot's width; 0 measures the row unconstrained). Returns that
// height.
double ap_row_slot_put_row(void *slot_view, void *row_view, double width) {
    NSView *slot = (NSView *)slot_view;
    NSView *row = (NSView *)row_view;
    for (NSView *held in [NSArray arrayWithArray:slot.subviews]) [held removeFromSuperview];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *measuring_width = nil;
    if (width > 0) {
        measuring_width = [row.widthAnchor constraintEqualToConstant:width];
        measuring_width.active = YES;
    }
    double height = ceil(row.fittingSize.height);
    if (measuring_width) measuring_width.active = NO;
    [slot addSubview:row];
    NSLayoutConstraint *bottom = [row.bottomAnchor constraintEqualToAnchor:slot.bottomAnchor];
    // The slot's height decides; a row whose content asks for a little
    // more or less gives way instead of making the layout ambiguous.
    bottom.priority = NSLayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:slot.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:slot.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:slot.topAnchor],
        bottom,
    ]];
    NSLayoutConstraint *slot_height = ap_row_slot_height(slot);
    if (height > 0 && slot_height && fabs(slot_height.constant - height) > 0.5) slot_height.constant = height;
    return height;
}

// Takes the row out of *slot*; the slot keeps its height.
void ap_row_slot_take_row(void *slot_view) {
    NSView *slot = (NSView *)slot_view;
    for (NSView *held in [NSArray arrayWithArray:slot.subviews]) [held removeFromSuperview];
}

// The width of *view* after its last layout (0 before the first one).
double ap_view_frame_width(void *view) {
    return ((NSView *)view).frame.size.width;
}

// The height of *view* after its last layout (0 before the first one).
double ap_view_frame_height(void *view) {
    return ((NSView *)view).frame.size.height;
}

// The fitting height of *view* (a layout of the view alone).
double ap_view_fitting_height(void *view) {
    return ((NSView *)view).fittingSize.height;
}

// The height of the scroll view's visible area: its clip view's bounds once
// laid out, else the height constraint the renderer set, else the height
// of the screen's visible area.
double ap_scroll_view_visible_height(void *scroll_view) {
    NSScrollView *scroll = (NSScrollView *)scroll_view;
    double height = scroll.contentView.bounds.size.height;
    if (height > 0) return height;
    for (NSLayoutConstraint *constraint in scroll.constraints) {
        if (constraint.firstItem == scroll && constraint.firstAttribute == NSLayoutAttributeHeight &&
            constraint.secondItem == nil && constraint.relation == NSLayoutRelationEqual) {
            return constraint.constant;
        }
    }
    // No height of its own yet: the scroll view fills its window at most.
    NSScreen *screen = scroll.window.screen ?: NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    return screen ? screen.visibleFrame.size.height : 800.0;
}

// Writes the first and last index of the arranged subviews of *stack* that
// meet the scroll view's visible rect grown by *margin* points above and
// below (*first*, *last*), and by *margin* plus *ahead* points
// (*ahead_first*, *ahead_last*), in stack order, from one layout of the
// stack. Each is -1 when the stack has not been laid out or no row meets
// that rect.
void ap_stack_rows_in_view(void *stack_view, void *scroll_view, double margin, double ahead,
                           int *first, int *last, int *ahead_first, int *ahead_last) {
    *first = -1;
    *last = -1;
    *ahead_first = -1;
    *ahead_last = -1;
    NSStackView *stack = (NSStackView *)stack_view;
    NSScrollView *scroll = (NSScrollView *)scroll_view;
    NSClipView *clip = scroll.contentView;
    // Rows added or removed by a patch are placed by this pass.
    [stack layoutSubtreeIfNeeded];
    NSRect visible = [clip convertRect:clip.bounds toView:stack];
    if (visible.size.height <= 0 || stack.frame.size.height <= 0) return;
    NSRect near = NSInsetRect(visible, 0, -margin);
    NSRect wanted = NSInsetRect(visible, 0, -(margin + ahead));
    NSArray<NSView *> *rows = stack.arrangedSubviews;
    for (NSUInteger index = 0; index < rows.count; index++) {
        NSRect frame = rows[index].frame;
        if (NSMaxY(frame) < NSMinY(wanted) || NSMinY(frame) > NSMaxY(wanted)) continue;
        if (*ahead_first < 0) *ahead_first = (int)index;
        *ahead_last = (int)index;
        if (NSMaxY(frame) >= NSMinY(near) && NSMinY(frame) <= NSMaxY(near)) {
            if (*first < 0) *first = (int)index;
            *last = (int)index;
        }
    }
}

// Calls Crystal (`crystal_ui_callback_dispatch(tag)`) after the visible rect
// of *scroll_view* moved or changed size: once per main-queue turn, after
// the pass that moved it, so the rows' frames are laid out when Crystal
// reads them (a bounds change during layout would otherwise see rows not
// yet placed). Returns a +1 observer token for
// `ap_scroll_view_stop_observing`; the token keeps *scroll_view* alive, so
// the observed clip view is never freed (and its address never reused)
// while the observation lasts.
void *ap_scroll_view_observe_visible_rect(void *scroll_view, unsigned long long tag) {
    NSScrollView *scroll = (NSScrollView *)scroll_view;
    NSClipView *clip = scroll.contentView;
    clip.postsBoundsChangedNotifications = YES;
    clip.postsFrameChangedNotifications = YES;
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    __block BOOL is_pending = NO;
    void (^moved)(NSNotification *) = ^(NSNotification *note) {
        if (is_pending) return;
        is_pending = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            is_pending = NO;
            crystal_ui_callback_dispatch(tag);
        });
    };
    id bounds_observer = [center addObserverForName:NSViewBoundsDidChangeNotification object:clip
                                              queue:nil usingBlock:moved];
    id frame_observer = [center addObserverForName:NSViewFrameDidChangeNotification object:clip
                                             queue:nil usingBlock:moved];
    return [[NSArray alloc] initWithObjects:bounds_observer, frame_observer, scroll, nil];
}

// Stops the observation *observers* started and releases it (and the scroll
// view it kept alive). From another thread (a finalizer), the work moves to
// the main queue, where AppKit views are released.
void ap_scroll_view_stop_observing(void *observers) {
    NSArray *list = (NSArray *)observers;
    void (^stop)(void) = ^{
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center removeObserver:list[0]];
        [center removeObserver:list[1]];
        [list release];
    };
    if ([NSThread isMainThread]) {
        stop();
    } else {
        dispatch_async(dispatch_get_main_queue(), stop);
    }
}

// 1 when the window's first responder is *view* or inside it (a row the
// person is typing in stays mounted).
int ap_view_holds_first_responder(void *view) {
    NSView *row = (NSView *)view;
    NSResponder *responder = row.window.firstResponder;
    if (![responder isKindOfClass:[NSView class]]) return 0;
    return [(NSView *)responder isDescendantOf:row] ? 1 : 0;
}

// Idle-time work for the rows ahead of the scroll: rows just outside the
// visible rect are mounted (and rows far from it taken out) when the main
// run loop is about to wait, so a scrolled frame finds the rows it shows
// already mounted.
//
// `ap_idle_work_new` returns a +1 token (`ap_idle_work_stop` releases it)
// that calls Crystal (`crystal_ui_callback_dispatch(tag)`) once per
// `ap_idle_work_request`, when the run loop next goes idle; requests made
// before then coalesce into one call. The notification is queued for the
// common modes, so the work also runs between frames of a scroll the person
// drags (event tracking).
static NSString *const kAPVisibleRowsIdleNotification = @"APVisibleRowsIdle";

void *ap_idle_work_new(unsigned long long tag) {
    NSObject *sender = [[NSObject alloc] init];
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName:kAPVisibleRowsIdleNotification
                                                                     object:sender
                                                                      queue:nil
                                                                 usingBlock:^(NSNotification *note) {
        crystal_ui_callback_dispatch(tag);
    }];
    NSArray *token = [[NSArray alloc] initWithObjects:observer, sender, nil];
    [sender release];
    return token;
}

void ap_idle_work_request(void *token) {
    NSArray *list = (NSArray *)token;
    NSNotification *note = [NSNotification notificationWithName:kAPVisibleRowsIdleNotification object:list[1]];
    [[NSNotificationQueue defaultQueue] enqueueNotification:note
                                               postingStyle:NSPostWhenIdle
                                               coalesceMask:(NSNotificationCoalescingOnName | NSNotificationCoalescingOnSender)
                                                   forModes:@[NSRunLoopCommonModes]];
}

// Stops the idle work *token* started (a queued request is dropped) and
// releases it. From another thread (a finalizer), the work moves to the
// main queue, which owns the notification queue it was posted on.
void ap_idle_work_stop(void *token) {
    NSArray *list = (NSArray *)token;
    void (^stop)(void) = ^{
        NSNotification *note = [NSNotification notificationWithName:kAPVisibleRowsIdleNotification object:list[1]];
        [[NSNotificationQueue defaultQueue] dequeueNotificationsMatching:note
                                                            coalesceMask:(NSNotificationCoalescingOnName | NSNotificationCoalescingOnSender)];
        [[NSNotificationCenter defaultCenter] removeObserver:list[0]];
        [list release];
    };
    if ([NSThread isMainThread]) {
        stop();
    } else {
        dispatch_async(dispatch_get_main_queue(), stop);
    }
}

#endif
