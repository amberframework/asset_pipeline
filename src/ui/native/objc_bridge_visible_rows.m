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
#include <mach/mach_time.h>

// Defined in objc_bridge.m: whether a view was marked to take its stack's width.
int ap_view_takes_stack_width(void *view_pointer);

#if TARGET_OS_OSX

// The subviews' order key of *view* (rows by slot index; anything else last).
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

// Whether *view* or a view inside it waits for a constraint update or a
// layout (something in it changed size).
static BOOL ap_view_tree_asks_for_layout(NSView *view) {
    if (view.needsUpdateConstraints || view.needsLayout) return YES;
    for (NSView *subview in view.subviews) {
        if (ap_view_tree_asks_for_layout(subview)) return YES;
    }
    return NO;
}

// The row list: the scroll view's document view for a list that mounts only
// its visible rows. It is a flipped, frame-laid view (no NSStackView, no
// Auto Layout between rows): each row has a slot, a y position and a height
// the list computes, and the document view's height is the sum of the
// slots. A scroll moves the clip view's bounds only, so no frame changes,
// nothing is laid out and nothing is redrawn: the render server moves the
// layers on the GPU.
//
// A slot is a plain view the list keeps (it is not in the view tree): it
// carries the row's place in the order and the row's height, and it is the
// placeholder Crystal holds for a row that is not mounted. A mounted row's
// view is the list's subview, placed at its slot's frame. Moving a row view
// from one slot to another moves its frame within the same window (no
// `viewDidMoveToWindow`, layers and backing stores kept).
//
// A row taken out may stay at its slot, hidden (a spare row view): it keeps
// its size, its layers and its tracking areas, and a row mounted later is
// shown in it, the way a table view reuses its row views.
//
// The list measures a row (`fittingSize`) when the row is put in a slot it
// was not in, and again after a patch only when something in the row asks
// for layout; a slot whose height changes moves the slots below it, which
// change position only.

// A list row laid out by frame (APSKRowLineView, AppKitRowLine.swift in the
// SwiftKit) spans the list and answers its height for a width itself.
@interface NSView (APRowLineHeight)
- (CGFloat)apRowHeightForWidth:(CGFloat)width;
- (CGFloat)apRowNaturalWidth;
- (void)apRowPlaceChildren;
- (BOOL)apRowSizeMayHaveChanged;
- (void)childFitChanged;
@end

// The row line class typesets its labels' new texts together, spread over
// the cores, before the list asks each row about its size.
@interface NSObject (APRowLineTypesetting)
+ (void)apTypesetNewTextsInRows:(NSArray<NSView *> *)rows;
@end

static Class ap_row_line_class(void) {
    static Class rowLineClass = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class found = NSClassFromString(@"APSKRowLineView");
        if ([found respondsToSelector:@selector(apTypesetNewTextsInRows:)]) rowLineClass = found;
    });
    return rowLineClass;
}

@interface APRowListView : NSView {
    NSMutableArray<NSView *> *_slots;
    // slot -> pinned row, and row -> slot (strong both ways while pinned).
    NSMapTable<NSView *, NSView *> *_rowBySlot;
    NSMapTable<NSView *, NSView *> *_slotByRow;
    // slot -> the width its row asks for (unbounded), as an NSNumber.
    NSMapTable<NSView *, NSNumber *> *_naturalWidthBySlot;
    // row -> its last measured size (width it asks for, height), as an
    // NSValue: a row shown again in another slot takes it at once.
    NSMapTable<NSView *, NSValue *> *_measuredSizeByRow;
    // Rows a patch changed, measured again in idle time (not in the tap).
    NSMutableArray<NSView *> *_rowsToMeasure;
    // Row lines whose fit may have changed (a patched label), measured in
    // arithmetic in the list's next layout pass, once each.
    NSMutableArray<NSView *> *_rowLinesToMeasure;
    NSEdgeInsets _padding;
    CGFloat _spacing;
    // 0 leading (and fill), 1 center, 2 trailing: where a row narrower than
    // the list sits, as in a vertical NSStackView.
    NSInteger _alignment;
    BOOL _needsPlacement;
}
- (instancetype)initWithSpacing:(CGFloat)spacing padding:(NSEdgeInsets)padding alignment:(NSInteger)alignment;
- (void)placeRows;
- (void)measureWaitingRowLines;
@end

@implementation APRowListView

- (instancetype)initWithSpacing:(CGFloat)spacing padding:(NSEdgeInsets)padding alignment:(NSInteger)alignment {
    self = [super initWithFrame:NSZeroRect];
    if (self) {
        _slots = [[NSMutableArray alloc] init];
        _rowBySlot = [[NSMapTable strongToStrongObjectsMapTable] retain];
        _slotByRow = [[NSMapTable strongToStrongObjectsMapTable] retain];
        _naturalWidthBySlot = [[NSMapTable strongToStrongObjectsMapTable] retain];
        _measuredSizeByRow = [[NSMapTable strongToStrongObjectsMapTable] retain];
        _rowsToMeasure = [[NSMutableArray alloc] init];
        _rowLinesToMeasure = [[NSMutableArray alloc] init];
        _padding = padding;
        _spacing = spacing;
        _alignment = alignment;
        self.autoresizesSubviews = NO;
    }
    return self;
}

- (void)dealloc {
    [_slots release];
    [_rowBySlot release];
    [_slotByRow release];
    [_naturalWidthBySlot release];
    [_measuredSizeByRow release];
    [_rowsToMeasure release];
    [_rowLinesToMeasure release];
    [super dealloc];
}

- (BOOL)isFlipped {
    return YES;
}

// The list is as wide as the clip view (its superview) and as tall as its
// rows: a width change measures again the rows the old or new width bounds,
// and places the rows again.
- (void)resizeWithOldSuperviewSize:(NSSize)oldSize {
    NSView *clip = self.superview;
    if (!clip) return;
    CGFloat width = clip.bounds.size.width;
    if (width == self.frame.size.width) return;
    [self setFrameSize:NSMakeSize(width, self.frame.size.height)];
}

- (void)setFrameSize:(NSSize)size {
    CGFloat old_width = [self availableWidth];
    BOOL is_wider_or_narrower = size.width != self.frame.size.width;
    [super setFrameSize:size];
    if (is_wider_or_narrower) {
        [self measureRowsBoundedBy:old_width];
        _needsPlacement = YES;
        [self placeRows];
    }
}

// The width rows may take: the list's, less its padding.
- (CGFloat)availableWidth {
    return MAX(self.frame.size.width - _padding.left - _padding.right, 0);
}

// The width the row in *slot* asks for, unbounded (no bound when the slot
// holds no measured row, so an empty slot spans the list).
- (CGFloat)naturalWidthOfSlot:(NSView *)slot {
    NSNumber *width = [_naturalWidthBySlot objectForKey:slot];
    return width ? width.doubleValue : CGFLOAT_MAX;
}

// After a width change from *old_width*: each row whose width was or now is
// bounded by the list (its text may wrap differently) is measured again.
- (void)measureRowsBoundedBy:(CGFloat)old_width {
    CGFloat width = [self availableWidth];
    for (NSView *slot in _slots) {
        NSView *row = [_rowBySlot objectForKey:slot];
        if (!row) continue;
        CGFloat natural = [self naturalWidthOfSlot:slot];
        if (natural >= width - 0.5 || (old_width > 0 && natural >= old_width - 0.5)) [self measureRow:row inSlot:slot laidOutFirst:YES];
    }
}

- (NSArray<NSView *> *)slots {
    return _slots;
}

- (NSView *)rowInSlot:(NSView *)slot {
    return [_rowBySlot objectForKey:slot];
}

- (void)markPlacement {
    _needsPlacement = YES;
}

// Places every slot (and the row in it) at its computed frame, and sizes the
// list to hold them. A frame that is already right is left alone, so a row
// that only moves changes its position and nothing else.
- (void)placeRows {
    if (!_needsPlacement) return;
    _needsPlacement = NO;
    CGFloat width = [self availableWidth];
    CGFloat y = _padding.top;
    NSUInteger count = _slots.count;
    for (NSUInteger index = 0; index < count; index++) {
        NSView *slot = _slots[index];
        // A row narrower than the list keeps its own width, at the list's
        // alignment, as a vertical NSStackView places it.
        CGFloat row_width = MIN([self naturalWidthOfSlot:slot], width);
        CGFloat x = _padding.left;
        if (_alignment == 1) x += floor((width - row_width) / 2);
        if (_alignment == 2) x += width - row_width;
        NSRect frame = NSMakeRect(x, y, row_width, slot.frame.size.height);
        if (!NSEqualRects(slot.frame, frame)) slot.frame = frame;
        NSView *row = [_rowBySlot objectForKey:slot];
        if (row && !NSEqualRects(row.frame, frame)) row.frame = frame;
        y += frame.size.height;
        if (index + 1 < count) y += _spacing;
    }
    CGFloat height = y + _padding.bottom;
    if (height != self.frame.size.height) [super setFrameSize:NSMakeSize(self.frame.size.width, height)];
}

- (void)insertSlot:(NSView *)slot atIndex:(NSUInteger)index {
    NSUInteger current = [_slots indexOfObjectIdenticalTo:slot];
    [slot retain];
    if (current != NSNotFound) [_slots removeObjectAtIndex:current];
    [_slots insertObject:slot atIndex:MIN(index, _slots.count)];
    [slot release];
    _needsPlacement = YES;
}

// Unpins the row in *slot* (it stays where it is in the view tree) and
// returns it, autoreleased (nil when the slot holds none).
- (NSView *)unpinSlot:(NSView *)slot {
    NSView *row = [[[_rowBySlot objectForKey:slot] retain] autorelease];
    if (!row) return nil;
    [_rowBySlot removeObjectForKey:slot];
    [_slotByRow removeObjectForKey:row];
    return row;
}

- (void)removeSlot:(NSView *)slot {
    NSView *row = [self unpinSlot:slot];
    if (row) [row removeFromSuperview];
    [_naturalWidthBySlot removeObjectForKey:slot];
    if (row) [self forgetRow:row];
    NSUInteger current = [_slots indexOfObjectIdenticalTo:slot];
    if (current != NSNotFound) [_slots removeObjectAtIndex:current];
    _needsPlacement = YES;
}

// Measures *row* for *slot* as a vertical NSStackView sizes its arranged
// views: the row is pulled toward the list's width at the stack's own
// priority (249.99998, below a view's hugging), so a row with a spacer
// spans the list and a plain row keeps its own width, never wider than the
// list. Its height is measured at that width: a row that reaches the list's
// width (where a wrapping label wraps), or *laid_out_first*, is laid out at
// the width first and measured with it held, so the label reports the
// height it has at that width.
- (void)measureRow:(NSView *)row inSlot:(NSView *)slot laidOutFirst:(BOOL)laid_out_first {
    if ([row respondsToSelector:@selector(apRowHeightForWidth:)]) {
        // A row line works out its own width (its children's, or the whole
        // list when it holds a spacer) and its height at the width it gets,
        // from cached sizes, with no layout pass.
        CGFloat available = [self availableWidth];
        CGFloat natural_width = [row apRowNaturalWidth];
        CGFloat width = available > 0 ? MIN(natural_width, available) : natural_width;
        CGFloat height = [row apRowHeightForWidth:width];
        [_naturalWidthBySlot setObject:@(natural_width) forKey:slot];
        [_measuredSizeByRow setObject:[NSValue valueWithSize:NSMakeSize(natural_width, height)] forKey:row];
        [self setHeight:height ofSlot:slot];
        // A child may have changed size inside a row that keeps its own
        // (a patched button title in a row with a spacer).
        [row apRowPlaceChildren];
        _needsPlacement = YES;
        return;
    }
    CGFloat available = [self availableWidth];
    // Its own size first (a plain row's height); then, when it is narrower
    // than the list, its width with the stack's pull toward the list's width
    // (a row with a spacer spans the list).
    NSSize natural = row.fittingSize;
    if (available > 0 && natural.width < available && ap_view_takes_stack_width((__bridge void *)row)) {
        // A row marked fill_horizontal is as wide as the list: no measuring.
        natural.width = available;
    } else if (available > 0 && natural.width < available) {
        NSLayoutConstraint *pull = [row.widthAnchor constraintEqualToConstant:available];
        pull.priority = 249.99998;
        pull.active = YES;
        natural.width = row.fittingSize.width;
        pull.active = NO;
    }
    CGFloat width = available > 0 ? MIN(natural.width, available) : natural.width;
    CGFloat height = natural.height;
    if (available > 0 && width > 0 && (laid_out_first || width >= available - 0.5)) {
        if (row.frame.size.width != width) [row setFrameSize:NSMakeSize(width, MAX(row.frame.size.height, 1))];
        [row layoutSubtreeIfNeeded];
        NSLayoutConstraint *held_width = [row.widthAnchor constraintEqualToConstant:width];
        held_width.active = YES;
        height = row.fittingSize.height;
        held_width.active = NO;
    }
    [_naturalWidthBySlot setObject:@(natural.width) forKey:slot];
    [_measuredSizeByRow setObject:[NSValue valueWithSize:NSMakeSize(natural.width, height)] forKey:row];
    [self setHeight:height ofSlot:slot];
    _needsPlacement = YES;
}

// Drops what the list knows of *row* (it left the list).
- (void)forgetRow:(NSView *)row {
    [_measuredSizeByRow removeObjectForKey:row];
    [_rowsToMeasure removeObjectIdenticalTo:row];
    [_rowLinesToMeasure removeObjectIdenticalTo:row];
}

// Asks for *row* to be measured again in idle time.
- (void)measureLater:(NSView *)row {
    if ([_rowsToMeasure indexOfObjectIdenticalTo:row] == NSNotFound) [_rowsToMeasure addObject:row];
}

// Measures the rows waiting for it, until *budget_ms* of main-thread time
// is spent (at least one), then places the rows. Returns how many wait.
- (NSUInteger)measureWaitingRowsWithin:(double)budget_ms {
    CFAbsoluteTime started = CFAbsoluteTimeGetCurrent();
    while (_rowsToMeasure.count > 0) {
        NSView *row = [[_rowsToMeasure.firstObject retain] autorelease];
        [_rowsToMeasure removeObjectAtIndex:0];
        NSView *slot = [_slotByRow objectForKey:row];
        if (slot && !row.hidden) [self measureRow:row inSlot:slot laidOutFirst:NO];
        if ((CFAbsoluteTimeGetCurrent() - started) * 1000.0 >= budget_ms) break;
    }
    [self placeRows];
    return _rowsToMeasure.count;
}

- (void)setHeight:(CGFloat)height ofSlot:(NSView *)slot {
    if (height <= 0 || height == slot.frame.size.height) return;
    [slot setFrameSize:NSMakeSize(slot.frame.size.width, height)];
    _needsPlacement = YES;
}

// Puts *row* in *slot* and shows it. A row not in the list yet is added
// (above the other rows; `orderRows` puts it in place); a row in another
// slot (a spare row view) is moved, keeping its layers. A different row
// still in *slot* is unpinned and, when it is shown, taken out of the view
// tree (a patch replaced it). A row put in a slot it was not in is
// measured, and its height becomes the slot's.
- (void)putRow:(NSView *)row inSlot:(NSView *)slot {
    NSView *held = [_rowBySlot objectForKey:slot];
    if (held == row) {
        // A spare row shown again in its own slot: a patch while it was
        // hidden may have changed its size.
        row.hidden = NO;
        [self measureIfAskedRow:row inSlot:slot];
        [self placeRows];
        return;
    }
    if (held) {
        [self unpinSlot:slot];
        if (!held.hidden) [held removeFromSuperview];
    }
    NSView *old_slot = [_slotByRow objectForKey:row];
    if (old_slot) [self unpinSlot:old_slot];
    row.translatesAutoresizingMaskIntoConstraints = YES;
    row.autoresizingMask = NSViewNotSizable;
    [_rowBySlot setObject:row forKey:slot];
    [_slotByRow setObject:slot forKey:row];
    if (row.superview != self) [self addSubview:row];
    // A row shown before takes its last measured size at once; one a
    // patch changed since is measured again (measureIfAskedRow). A new
    // row is measured now.
    NSValue *measured = [_measuredSizeByRow objectForKey:row];
    if (measured) {
        [_naturalWidthBySlot setObject:@(measured.sizeValue.width) forKey:slot];
        [self setHeight:measured.sizeValue.height ofSlot:slot];
        [self measureIfAskedRow:row inSlot:slot];
    } else {
        [self measureRow:row inSlot:slot laidOutFirst:NO];
    }
    _needsPlacement = YES;
    [self placeRows];
    // A row already at the slot's frame (placeRows skips it) still needs it
    // when it came from another slot of the same height.
    if (!NSEqualRects(row.frame, slot.frame)) row.frame = slot.frame;
    row.hidden = NO;
}

// Notes the shown rows that ask for layout (a patch changed what they
// hold), so the tap does not wait for their measuring: a row line is
// measured in the list's next layout pass, any other row in idle time; a
// row whose height changed then resizes its slot.
- (void)noteRowsAskingForLayout {
    for (NSView *slot in _slots) {
        NSView *row = [_rowBySlot objectForKey:slot];
        if (!row || row.hidden) continue;
        if (!ap_view_tree_asks_for_layout(row)) continue;
        // A row line measures in arithmetic in this frame's layout pass;
        // any other row waits for idle time.
        if ([row respondsToSelector:@selector(apRowHeightForWidth:)]) {
            // Something in the row asks for layout (a patched control
            // title): the row is measured, not only checked for new label
            // widths (childFitChanged queues it here).
            [row childFitChanged];
            [self measureRowLineInLayout:row];
        } else {
            [self measureLater:row];
        }
    }
}

// Measures *row* again when its view tree asks for layout (a patch changed
// it): a row line at once, in arithmetic; any other row in idle time.
- (void)measureIfAskedRow:(NSView *)row inSlot:(NSView *)slot {
    if (!ap_view_tree_asks_for_layout(row)) return;
    if ([row respondsToSelector:@selector(apRowHeightForWidth:)]) {
        [self measureRow:row inSlot:slot laidOutFirst:NO];
    } else {
        [self measureLater:row];
    }
}

// APSKRowLineView.childFitChanged() and labelTextChanged(_:) call this by
// selector (AppKitRowLine.swift). A row line in the list may need another
// size (a patched label's new text): it is checked in the list's next layout
// pass and measured there when its size may have changed, once however
// many of its labels changed, as AppKit sizes an NSTextField with new text in
// the layout pass rather than when the text is set.
- (void)apRowFitChanged:(NSView *)row {
    NSView *slot = [_slotByRow objectForKey:row];
    if (!slot || row.hidden) return;
    [self measureRowLineInLayout:row];
}

- (void)measureRowLineInLayout:(NSView *)row {
    if ([_rowLinesToMeasure indexOfObjectIdenticalTo:row] == NSNotFound) [_rowLinesToMeasure addObject:row];
    self.needsLayout = YES;
}

// Measures the row lines waiting for it whose size may have changed (each
// places its children again), then places the rows. A row hidden as a spare since it was queued is
// measured too (arithmetic only), so it keeps its size when shown again.
- (void)measureWaitingRowLines {
    if (_rowLinesToMeasure.count == 0) return;
    NSArray<NSView *> *rows = [[_rowLinesToMeasure copy] autorelease];
    [_rowLinesToMeasure removeAllObjects];
    // The labels' new texts are typeset at once (each row's check below
    // reads their widths, and drawing reuses the same lines).
    [ap_row_line_class() apTypesetNewTextsInRows:rows];
    for (NSView *row in rows) {
        NSView *slot = [_slotByRow objectForKey:row];
        if (!slot) continue;
        // A row whose labels only took new text that fits their slots keeps its
        // size and its children's frames: the labels draw again, nothing is
        // measured or placed (PATTERN.md R2, R6).
        if ([row respondsToSelector:@selector(apRowSizeMayHaveChanged)] && ![row apRowSizeMayHaveChanged]) continue;
        [self measureRow:row inSlot:slot laidOutFirst:NO];
    }
    [self placeRows];
}

// The layout pass measures the row lines a patch changed; the row lines
// lay out after it, in the same pass.
- (void)layout {
    [super layout];
    [self measureWaitingRowLines];
}

- (NSUInteger)rowsWaitingToBeMeasured {
    return _rowsToMeasure.count;
}

// Puts the subviews in the rows' order (the accessibility order): each row
// at its slot's place. Does nothing when they are in order already.
- (void)orderRows {
    NSMapTable *keys = [NSMapTable strongToStrongObjectsMapTable];
    NSUInteger count = _slots.count;
    for (NSUInteger index = 0; index < count; index++) {
        NSView *row = [_rowBySlot objectForKey:_slots[index]];
        if (row) [keys setObject:@(index) forKey:row];
    }
    NSInteger last = -1;
    BOOL is_in_order = YES;
    for (NSView *view in self.subviews) {
        NSInteger key = ap_row_order_key(view, keys);
        if (key < last) {
            is_in_order = NO;
            break;
        }
        last = key;
    }
    if (!is_in_order) [self sortSubviewsUsingFunction:ap_row_order_compare context:keys];
}

@end

// The row list's C entry points (Crystal binds these in visible_rows.cr).

// A +1 row list with the stack's spacing, padding and alignment (0 leading or
// fill, 1 center, 2 trailing).
void *ap_row_list_new(double spacing, double top, double leading, double bottom, double trailing, long alignment) {
    return [[APRowListView alloc] initWithSpacing:spacing padding:NSEdgeInsetsMake(top, leading, bottom, trailing)
                                        alignment:(NSInteger)alignment];
}

// Makes *list* the document view of *scroll_view*: placed by frame, as wide
// as the clip view, and as tall as its rows.
void ap_row_list_become_document_view(void *scroll_view, void *list_view) {
    NSScrollView *scroll = (NSScrollView *)scroll_view;
    APRowListView *list = (APRowListView *)list_view;
    list.translatesAutoresizingMaskIntoConstraints = YES;
    list.autoresizingMask = NSViewWidthSizable;
    scroll.documentView = list;
    [list setFrameSize:NSMakeSize(scroll.contentView.bounds.size.width, list.frame.size.height)];
    [list markPlacement];
    [list placeRows];
}

// A +1 slot of *height* points (not in the view tree).
void *ap_row_slot_new(double height) {
    return [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 0, height)];
}

void ap_row_list_insert_slot(void *list_view, void *slot_view, long index) {
    [(APRowListView *)list_view insertSlot:(NSView *)slot_view atIndex:(NSUInteger)MAX(index, 0)];
}

// Takes *slot* out of the list, and the row in it out of the view tree.
void ap_row_list_remove_slot(void *list_view, void *slot_view) {
    [(APRowListView *)list_view removeSlot:(NSView *)slot_view];
}

void ap_row_list_put_row(void *list_view, void *slot_view, void *row_view) {
    [(APRowListView *)list_view putRow:(NSView *)row_view inSlot:(NSView *)slot_view];
}

// Hides the row in *slot* and leaves it there (a spare row view).
void ap_row_list_hide_row(void *list_view, void *slot_view) {
    NSView *row = [(APRowListView *)list_view rowInSlot:(NSView *)slot_view];
    if (row) row.hidden = YES;
}

// Takes the row in *slot* out of the view tree; the empty slot keeps the
// row's height.
void ap_row_list_take_row(void *list_view, void *slot_view) {
    APRowListView *list = (APRowListView *)list_view;
    NSView *row = [list unpinSlot:(NSView *)slot_view];
    if (row) {
        [list forgetRow:row];
        [row removeFromSuperview];
    }
}

// Takes *row* (a spare row view, in *slot* or in no slot) out of the view
// tree.
void ap_row_list_drop_row(void *list_view, void *slot_view, void *row_view) {
    APRowListView *list = (APRowListView *)list_view;
    NSView *slot = (NSView *)slot_view;
    NSView *row = (NSView *)row_view;
    if (slot && [list rowInSlot:slot] == row) [list unpinSlot:slot];
    [list forgetRow:row];
    [row removeFromSuperview];
}

void ap_row_list_order_rows(void *list_view) {
    [(APRowListView *)list_view orderRows];
}

// Notes the shown rows a patch changed, to be measured in the list's next
// layout pass (row lines) or in idle time (`ap_row_list_measure_waiting_rows`),
// then places the rows.
void ap_row_list_note_patched_rows(void *list_view) {
    APRowListView *list = (APRowListView *)list_view;
    [list noteRowsAskingForLayout];
    [list placeRows];
}

// Measures rows waiting for it within *budget_ms*; returns how many wait.
long ap_row_list_measure_waiting_rows(void *list_view, double budget_ms) {
    return (long)[(APRowListView *)list_view measureWaitingRowsWithin:budget_ms];
}

long ap_row_list_rows_waiting_to_be_measured(void *list_view) {
    return (long)[(APRowListView *)list_view rowsWaitingToBeMeasured];
}

void ap_row_list_place_rows(void *list_view) {
    [(APRowListView *)list_view placeRows];
}

// Lays out *view* and draws it now, so the first layout and drawing of a
// row mounted in idle time are done (and timed) in that idle turn, not in
// the frame after.
void ap_view_lay_out_and_draw(void *view_pointer) {
    NSView *view = (NSView *)view_pointer;
    [view layoutSubtreeIfNeeded];
    [view displayIfNeeded];
}

// The height of *view*'s frame (a slot's height is its row's).
double ap_view_frame_height(void *view) {
    return ((NSView *)view).frame.size.height;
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

// Writes the first and last index of the slots of *list* that meet the
// scroll view's visible rect grown by *margin* points above and below
// (*first*, *last*), and by *margin* plus *ahead* points (*ahead_first*,
// *ahead_last*), in order, from the slots' computed frames (no layout).
// Each is -1 when no slot meets that rect (or the list has no height yet).
void ap_row_list_rows_in_view(void *list_view, void *scroll_view, double margin, double ahead,
                              int *first, int *last, int *ahead_first, int *ahead_last) {
    *first = -1;
    *last = -1;
    *ahead_first = -1;
    *ahead_last = -1;
    APRowListView *list = (APRowListView *)list_view;
    NSScrollView *scroll = (NSScrollView *)scroll_view;
    NSClipView *clip = scroll.contentView;
    // Row lines a patch changed take their new heights before the slots are read.
    [list measureWaitingRowLines];
    [list placeRows];
    NSRect visible = [clip convertRect:clip.bounds toView:list];
    if (visible.size.height <= 0 || list.frame.size.height <= 0) return;
    NSRect near = NSInsetRect(visible, 0, -margin);
    NSRect wanted = NSInsetRect(visible, 0, -(margin + ahead));
    NSArray<NSView *> *slots = list.slots;
    NSUInteger count = slots.count;
    for (NSUInteger index = 0; index < count; index++) {
        NSRect frame = slots[index].frame;
        if (NSMinY(frame) > NSMaxY(wanted)) break;
        if (NSMaxY(frame) < NSMinY(wanted)) continue;
        if (*ahead_first < 0) *ahead_first = (int)index;
        *ahead_last = (int)index;
        if (NSMaxY(frame) >= NSMinY(near) && NSMinY(frame) <= NSMaxY(near)) {
            if (*first < 0) *first = (int)index;
            *last = (int)index;
        }
    }
}

// The number of slots in *list*, and the slot at *index* (for specs).
long ap_row_list_slot_count(void *list_view) {
    return (long)((APRowListView *)list_view).slots.count;
}

void *ap_row_list_slot_at(void *list_view, long index) {
    NSArray<NSView *> *slots = ((APRowListView *)list_view).slots;
    if (index < 0 || (NSUInteger)index >= slots.count) return NULL;
    return slots[(NSUInteger)index];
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

// When the main run loop last woke from waiting: the start of the pass the
// idle work runs in. A pass that handles a scrolled frame has used part of
// the frame's interval by the time the run loop goes idle, so the idle work
// asks how long the pass has run (`ap_idle_work_ms_into_pass`) and leaves a
// busy pass alone.
static uint64_t ap_pass_started_at = 0;

static void ap_note_pass_started(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *info) {
    ap_pass_started_at = mach_absolute_time();
}

static void ap_watch_main_run_loop_passes(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ap_pass_started_at = mach_absolute_time();
        CFRunLoopObserverRef observer = CFRunLoopObserverCreate(NULL, kCFRunLoopAfterWaiting, true, INT_MIN,
                                                                ap_note_pass_started, NULL);
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, kCFRunLoopCommonModes);
        CFRelease(observer);
    });
}

// Milliseconds of main-thread time since the main run loop last woke from
// waiting (0 before any idle work was made).
double ap_idle_work_ms_into_pass(void) {
    if (ap_pass_started_at == 0) return 0;
    static mach_timebase_info_data_t timebase;
    if (timebase.denom == 0) mach_timebase_info(&timebase);
    uint64_t elapsed = mach_absolute_time() - ap_pass_started_at;
    return (double)elapsed * timebase.numer / timebase.denom / 1.0e6;
}

void *ap_idle_work_new(unsigned long long tag) {
    ap_watch_main_run_loop_passes();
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

// Set on a list's sender while its delayed request waits.
static char kAPIdleWorkRequestWaits;

// Requests the idle work once more *delay_ms* from now (the run loop has
// usually waited by then; a turn that still meets a busy pass asks again).
// Requests made while one waits coalesce into it. Returns 1 when it
// scheduled a request, 0 when one already waits. The block keeps *token*
// alive; after `ap_idle_work_stop` its request reaches no observer.
int ap_idle_work_request_after(void *token, double delay_ms) {
    NSArray *list = (NSArray *)token;
    NSObject *sender = list[1];
    if (objc_getAssociatedObject(sender, &kAPIdleWorkRequestWaits)) return 0;
    objc_setAssociatedObject(sender, &kAPIdleWorkRequestWaits, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [list retain];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(delay_ms, 0) * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        objc_setAssociatedObject(sender, &kAPIdleWorkRequestWaits, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ap_idle_work_request(list);
        [list release];
    });
    return 1;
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
