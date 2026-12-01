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
#import <objc/runtime.h>

#if TARGET_OS_OSX

// A row slot: the stack's arranged view for one row, for as long as the row
// is in the list. The row's view is not inside the slot: it is the stack's
// own subview (not arranged), pinned to the slot's four edges, so the row's
// own height decides the slot's, and moving a view from one slot to another
// re-pins it without taking it out of the window. An empty slot keeps the
// height its row last had through a required height constraint. Putting a
// row of the same height in or taking it out changes no frame outside the
// slot, so the layout pass that follows lays out that slot alone: the other
// rows keep their frames, and their controls see no geometry change.
//
// A row taken out may stay pinned to its slot, hidden (a spare row view):
// it keeps its size, its layers and its tracking areas, and a row mounted
// later re-pins it to its own slot and shows it again, the way a table view
// reuses its row views.
//
// The slot keeps its height constraint and the row pinned to it as
// associated objects (a deactivated constraint is in no view's
// `constraints`); the row keeps the four constraints that pin it.
static char kAPRowSlotHeightKey;
static char kAPRowSlotPinnedRowKey;
static char kAPRowPinKey;

void *ap_row_slot_new(double height) {
    NSView *slot = [[NSView alloc] initWithFrame:NSZeroRect];
    slot.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *pin = [slot.heightAnchor constraintEqualToConstant:height];
    pin.active = YES;
    objc_setAssociatedObject(slot, &kAPRowSlotHeightKey, pin, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return slot;
}

static NSLayoutConstraint *ap_row_slot_height(NSView *slot) {
    return objc_getAssociatedObject(slot, &kAPRowSlotHeightKey);
}

static NSView *ap_row_slot_pinned_row(NSView *slot) {
    return objc_getAssociatedObject(slot, &kAPRowSlotPinnedRowKey);
}

// Unpins whatever row is pinned to *slot*; the slot keeps the height it has
// now (the row's, once laid out). The row stays where it is in the view
// tree. Returns the row (nil when none was pinned).
static NSView *ap_row_slot_unpin(NSView *slot) {
    NSView *row = ap_row_slot_pinned_row(slot);
    if (!row) return nil;
    NSLayoutConstraint *height = ap_row_slot_height(slot);
    if (slot.frame.size.height > 0) height.constant = slot.frame.size.height;
    height.active = YES;
    NSArray<NSLayoutConstraint *> *pin = objc_getAssociatedObject(row, &kAPRowPinKey);
    if (pin) [NSLayoutConstraint deactivateConstraints:pin];
    objc_setAssociatedObject(row, &kAPRowPinKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [[row retain] autorelease];
    objc_setAssociatedObject(slot, &kAPRowSlotPinnedRowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return row;
}

// Pins *row* to *slot* in *stack* and shows it; while it is pinned the
// row's height is the slot's. A row that is not the stack's subview yet goes
// just above its slot (the subviews' order is the rows' order, which the
// accessibility order follows); a row already in the stack (a spare row view
// of another slot) is unpinned from that slot first and moved by its
// constraints alone. A different row still pinned to *slot* is unpinned and,
// when it is shown, taken out of the view tree (a patch replaced it).
void ap_row_slot_put_row(void *stack_view, void *slot_view, void *row_view) {
    NSView *stack = (NSView *)stack_view;
    NSView *slot = (NSView *)slot_view;
    NSView *row = (NSView *)row_view;
    NSView *held = ap_row_slot_pinned_row(slot);
    if (held == row) {
        row.hidden = NO;
        return;
    }
    if (held) {
        ap_row_slot_unpin(slot);
        if (!held.hidden) [held removeFromSuperview];
    }
    // Unpinning the old slot releases the row's pin array: keep it alive here.
    NSArray<NSLayoutConstraint *> *old_pin = [[objc_getAssociatedObject(row, &kAPRowPinKey) retain] autorelease];
    if (old_pin) {
        NSView *old_slot = (NSView *)old_pin.firstObject.secondItem;
        if (old_slot && ap_row_slot_pinned_row(old_slot) == row) ap_row_slot_unpin(old_slot);
        [NSLayoutConstraint deactivateConstraints:old_pin];
    }
    row.translatesAutoresizingMaskIntoConstraints = NO;
    if (row.superview != stack) [stack addSubview:row positioned:NSWindowAbove relativeTo:slot];
    NSArray<NSLayoutConstraint *> *pin = @[
        [row.leadingAnchor constraintEqualToAnchor:slot.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:slot.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:slot.topAnchor],
        [row.bottomAnchor constraintEqualToAnchor:slot.bottomAnchor],
    ];
    [NSLayoutConstraint activateConstraints:pin];
    objc_setAssociatedObject(row, &kAPRowPinKey, pin, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(slot, &kAPRowSlotPinnedRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ap_row_slot_height(slot).active = NO;
    row.hidden = NO;
}

// Hides the row pinned to *slot* and leaves it pinned there (a spare row
// view): the slot keeps its height, and the row its size and its place in
// the window.
void ap_row_slot_hide_row(void *slot_view) {
    NSView *row = ap_row_slot_pinned_row((NSView *)slot_view);
    if (row) row.hidden = YES;
}

// Takes the row pinned to *slot* out of the view tree; the empty slot keeps
// the height it has now.
void ap_row_slot_take_row(void *slot_view) {
    NSView *row = ap_row_slot_unpin((NSView *)slot_view);
    if (row) [row removeFromSuperview];
}

// Takes *row* (a spare row view, pinned to *slot* or to no slot) out of the
// view tree.
void ap_row_slot_drop_row(void *slot_view, void *row_view) {
    NSView *slot = (NSView *)slot_view;
    NSView *row = (NSView *)row_view;
    if (slot && ap_row_slot_pinned_row(slot) == row) ap_row_slot_unpin(slot);
    [row removeFromSuperview];
}

// Lays out *view* (from its superview, which places it) and draws it now, so
// the first layout and drawing of a row mounted in idle time are done (and
// timed) in that idle turn, not in the frame after.
void ap_view_lay_out_and_draw(void *view_pointer) {
    NSView *view = (NSView *)view_pointer;
    [(view.superview ?: view) layoutSubtreeIfNeeded];
    [view displayIfNeeded];
}

// Puts the subviews of *stack* in the rows' order: each slot, then the row
// pinned to it (a reused row view keeps its old place in the subviews until
// then). Does nothing when they are in order already.
static NSInteger ap_row_order_key(NSView *view, NSMapTable *keys) {
    NSNumber *key = [keys objectForKey:view];
    return key ? key.integerValue : NSIntegerMax;
}

static NSComparisonResult ap_row_order_compare(NSView *a, NSView *b, void *context) {
    NSMapTable *keys = (NSMapTable *)context;
    NSInteger key_a = ap_row_order_key(a, keys);
    NSInteger key_b = ap_row_order_key(b, keys);
    if (key_a < key_b) return NSOrderedAscending;
    if (key_a > key_b) return NSOrderedDescending;
    return NSOrderedSame;
}

void ap_stack_order_rows(void *stack_view) {
    NSStackView *stack = (NSStackView *)stack_view;
    NSMapTable *keys = [NSMapTable strongToStrongObjectsMapTable];
    NSArray<NSView *> *slots = stack.arrangedSubviews;
    for (NSUInteger index = 0; index < slots.count; index++) {
        [keys setObject:@(index * 2) forKey:slots[index]];
        NSView *row = ap_row_slot_pinned_row(slots[index]);
        if (row) [keys setObject:@(index * 2 + 1) forKey:row];
    }
    NSInteger last = -1;
    BOOL is_in_order = YES;
    for (NSView *view in stack.subviews) {
        NSInteger key = ap_row_order_key(view, keys);
        if (key < last) {
            is_in_order = NO;
            break;
        }
        last = key;
    }
    if (!is_in_order) [stack sortSubviewsUsingFunction:ap_row_order_compare context:keys];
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
