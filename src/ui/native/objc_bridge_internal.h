// objc_bridge_internal.h — shared by every objc_bridge*.m source.
//
// Holds the platform imports, the AppKit / UIKit typedefs and the small
// string and threading helpers that more than one bridge source needs. The
// helpers are `static inline` so each object file stays self-contained and
// the static archive can drop any member the app never calls.
//
// Not a public header: Crystal binds the bridge through `lib` blocks, never
// through this file.

#ifndef AP_OBJC_BRIDGE_INTERNAL_H
#define AP_OBJC_BRIDGE_INTERNAL_H

#include <objc/runtime.h>
#include <objc/message.h>
#include <TargetConditionals.h>
#include <stdlib.h>
#include <string.h>

#if TARGET_OS_OSX
  #import <AppKit/AppKit.h>
  typedef NSView      BridgeView;
  typedef NSButton    BridgeButton;
  #define BRIDGE_RECT_MAKE(r) NSMakeRect((r).x, (r).y, (r).width, (r).height)
  typedef NSRect      BridgeRect;
#else
  #import <UIKit/UIKit.h>
  typedef UIView      BridgeView;
  typedef UIButton    BridgeButton;
  #define BRIDGE_RECT_MAKE(r) CGRectMake((r).x, (r).y, (r).width, (r).height)
  typedef CGRect      BridgeRect;
#endif

static inline NSURL *ap_url_from_cstr(const char *value) {
    if (!value || !value[0]) return nil;
    NSString *str = [NSString stringWithUTF8String:value];
    if (!str || !str.length) return nil;
    return [NSURL URLWithString:str];
}

static inline NSString *ap_string_from_cstr(const char *value) {
    if (!value || !value[0]) return nil;
    return [NSString stringWithUTF8String:value];
}

static inline void ap_run_on_main_thread_sync(dispatch_block_t block) {
    if (!block) return;
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
}

// Crystal exports these from callback_registry.cr.
extern void crystal_ui_callback_dispatch(unsigned long long tag);
extern void crystal_ui_string_callback_dispatch(unsigned long long tag, const char *value);
extern int crystal_ui_string_bool_callback_dispatch(unsigned long long tag, const char *value);

#endif
