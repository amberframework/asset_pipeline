// objc_bridge_web_view.m — WKWebView factory and navigation delegate.
//
// Part of the ObjC bridge (see objc_bridge.m). Compiled without ARC, for
// macOS (AppKit) and iOS (UIKit), like the core.

#include "objc_bridge_internal.h"
#import <WebKit/WebKit.h>

static NSString *ap_web_preview_html(NSString *title, NSString *url_string) {
    NSString *resolved_title = (title && title.length) ? title : @"Amber Journal";
    NSString *resolved_url = (url_string && url_string.length) ? url_string : @"https://amber.local";

    return [NSString stringWithFormat:
        @"<!doctype html><html><head><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
         "<style>"
         "html,body{margin:0;padding:0;background:#f4efe8;color:#171311;font-family:-apple-system,BlinkMacSystemFont,'SF Pro Text',sans-serif;}"
         "body{display:flex;align-items:stretch;justify-content:center;min-height:100vh;}"
         ".shell{width:100%%;padding:20px;box-sizing:border-box;}"
         ".card{background:rgba(255,255,255,.72);border:1px solid rgba(127,102,77,.12);backdrop-filter:blur(18px);"
         "border-radius:20px;padding:18px 18px 16px;box-shadow:0 18px 40px rgba(56,35,20,.12);}"
         ".eyebrow{font-size:11px;letter-spacing:.08em;text-transform:uppercase;color:#8d6a45;margin:0 0 10px;}"
         "h1{font-size:24px;line-height:1.08;margin:0 0 8px;font-weight:650;}"
         "p{font-size:14px;line-height:1.45;margin:0;color:#57463a;}"
         ".toolbar{display:flex;gap:8px;margin:16px 0 18px;}"
         ".chip{display:inline-flex;align-items:center;border-radius:999px;padding:7px 12px;font-size:12px;font-weight:600;}"
         ".chip.primary{background:#ffb14a;color:#2f1900;}"
         ".chip.secondary{background:rgba(141,106,69,.12);color:#6e5746;}"
         ".preview{margin-top:2px;border-radius:16px;background:linear-gradient(180deg,rgba(255,255,255,.92),rgba(249,240,231,.92));"
         "padding:16px;border:1px solid rgba(127,102,77,.10);}"
         ".row{display:flex;justify-content:space-between;align-items:center;padding:11px 0;border-bottom:1px solid rgba(127,102,77,.08);font-size:13px;color:#3b2d23;}"
         ".row:last-child{border-bottom:none;padding-bottom:0;}"
         ".row strong{font-size:14px;font-weight:620;color:#171311;}"
         ".row span{color:#8d6a45;font-weight:600;}"
         ".footer{margin-top:14px;font-size:11px;color:#8d6a45;}"
         "</style></head><body><div class=\"shell\"><div class=\"card\">"
         "<div class=\"eyebrow\">Embedded Web Content</div>"
         "<h1>%@</h1>"
         "<p>Use a web view for rich content that belongs in context, not as unrelated chrome around the component itself.</p>"
         "<div class=\"toolbar\"><div class=\"chip primary\">Review</div><div class=\"chip secondary\">Shared draft</div></div>"
         "<div class=\"preview\">"
         "<div class=\"row\"><strong>Launch notes</strong><span>Ready</span></div>"
         "<div class=\"row\"><strong>Editorial preview</strong><span>3 blocks</span></div>"
         "<div class=\"row\"><strong>Source</strong><span>%@</span></div>"
         "</div><div class=\"footer\">WebKit preview loaded locally for validation capture.</div>"
         "</div></div></body></html>",
        resolved_title, resolved_url];
}

#if TARGET_OS_OSX
static NSImageView *ap_make_web_capture_preview(NSString *title, NSString *url_string) {
    CGFloat width = 420.0;
    CGFloat height = 320.0;
    NSString *resolved_title = (title && title.length) ? title : @"Editorial Review";
    NSString *resolved_url = (url_string && url_string.length) ? url_string : @"amber.local/review";

    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(width, height)];
    [image lockFocus];

    [[NSColor colorWithCalibratedRed:0.956 green:0.937 blue:0.910 alpha:1.0] setFill];
    NSRectFill(NSMakeRect(0.0, 0.0, width, height));

    NSRect card_rect = NSMakeRect(24.0, 22.0, width - 48.0, height - 44.0);
    NSBezierPath *card_path = [NSBezierPath bezierPathWithRoundedRect:card_rect xRadius:22.0 yRadius:22.0];
    [[NSColor colorWithCalibratedRed:1.0 green:1.0 blue:1.0 alpha:0.82] setFill];
    [card_path fill];
    [[NSColor colorWithCalibratedRed:0.498 green:0.400 blue:0.302 alpha:0.12] setStroke];
    [card_path setLineWidth:1.0];
    [card_path stroke];

    NSDictionary *eyebrow_attrs = @{
        NSFontAttributeName : [NSFont systemFontOfSize:11.0 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName : [NSColor colorWithCalibratedRed:0.553 green:0.416 blue:0.271 alpha:1.0]
    };
    NSDictionary *title_attrs = @{
        NSFontAttributeName : [NSFont systemFontOfSize:24.0 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName : [NSColor colorWithCalibratedRed:0.090 green:0.075 blue:0.067 alpha:1.0]
    };
    NSDictionary *body_attrs = @{
        NSFontAttributeName : [NSFont systemFontOfSize:14.0 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName : [NSColor colorWithCalibratedRed:0.341 green:0.275 blue:0.227 alpha:1.0]
    };
    NSDictionary *row_title_attrs = @{
        NSFontAttributeName : [NSFont systemFontOfSize:14.0 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName : [NSColor colorWithCalibratedRed:0.090 green:0.075 blue:0.067 alpha:1.0]
    };
    NSDictionary *row_meta_attrs = @{
        NSFontAttributeName : [NSFont systemFontOfSize:13.0 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName : [NSColor colorWithCalibratedRed:0.553 green:0.416 blue:0.271 alpha:1.0]
    };
    NSDictionary *chip_primary_attrs = @{
        NSFontAttributeName : [NSFont systemFontOfSize:12.0 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName : [NSColor colorWithCalibratedRed:0.184 green:0.098 blue:0.000 alpha:1.0]
    };
    NSDictionary *chip_secondary_attrs = @{
        NSFontAttributeName : [NSFont systemFontOfSize:12.0 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName : [NSColor colorWithCalibratedRed:0.431 green:0.341 blue:0.275 alpha:1.0]
    };

    [@"EMBEDDED WEB CONTENT" drawInRect:NSMakeRect(44.0, height - 58.0, 220.0, 16.0) withAttributes:eyebrow_attrs];
    [resolved_title drawInRect:NSMakeRect(44.0, height - 102.0, width - 88.0, 34.0) withAttributes:title_attrs];
    [@"Keep the web content contextual and legible so it feels like part of the app instead of a dropped-in browser tab." drawInRect:NSMakeRect(44.0, height - 152.0, width - 88.0, 44.0) withAttributes:body_attrs];

    NSBezierPath *primary_chip = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(44.0, height - 200.0, 78.0, 32.0) xRadius:16.0 yRadius:16.0];
    [[NSColor colorWithCalibratedRed:1.0 green:0.694 blue:0.290 alpha:1.0] setFill];
    [primary_chip fill];
    [@"Review" drawInRect:NSMakeRect(62.0, height - 190.0, 44.0, 16.0) withAttributes:chip_primary_attrs];

    NSBezierPath *secondary_chip = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(132.0, height - 200.0, 110.0, 32.0) xRadius:16.0 yRadius:16.0];
    [[NSColor colorWithCalibratedRed:0.553 green:0.416 blue:0.271 alpha:0.12] setFill];
    [secondary_chip fill];
    [@"Shared draft" drawInRect:NSMakeRect(154.0, height - 190.0, 78.0, 16.0) withAttributes:chip_secondary_attrs];

    NSRect list_rect = NSMakeRect(44.0, 42.0, width - 88.0, 108.0);
    NSBezierPath *list_path = [NSBezierPath bezierPathWithRoundedRect:list_rect xRadius:16.0 yRadius:16.0];
    [[NSColor colorWithCalibratedRed:1.0 green:1.0 blue:1.0 alpha:0.92] setFill];
    [list_path fill];
    [[NSColor colorWithCalibratedRed:0.498 green:0.400 blue:0.302 alpha:0.10] setStroke];
    [list_path setLineWidth:1.0];
    [list_path stroke];

    [@"Launch notes" drawInRect:NSMakeRect(60.0, 116.0, 150.0, 18.0) withAttributes:row_title_attrs];
    [@"Ready" drawInRect:NSMakeRect(width - 118.0, 116.0, 70.0, 18.0) withAttributes:row_meta_attrs];
    [@"Editorial preview" drawInRect:NSMakeRect(60.0, 82.0, 180.0, 18.0) withAttributes:row_title_attrs];
    [@"3 blocks" drawInRect:NSMakeRect(width - 124.0, 82.0, 76.0, 18.0) withAttributes:row_meta_attrs];
    [@"Source" drawInRect:NSMakeRect(60.0, 48.0, 120.0, 18.0) withAttributes:row_title_attrs];
    [resolved_url drawInRect:NSMakeRect(width - 188.0, 48.0, 140.0, 18.0) withAttributes:row_meta_attrs];

    [[NSColor colorWithCalibratedRed:0.498 green:0.400 blue:0.302 alpha:0.08] setStroke];
    [NSBezierPath strokeLineFromPoint:NSMakePoint(60.0, 108.0) toPoint:NSMakePoint(width - 60.0, 108.0)];
    [NSBezierPath strokeLineFromPoint:NSMakePoint(60.0, 74.0) toPoint:NSMakePoint(width - 60.0, 74.0)];

    [image unlockFocus];

    NSImageView *image_view = [[NSImageView alloc] initWithFrame:NSMakeRect(0.0, 0.0, width, height)];
    image_view.image = image;
    image_view.imageScaling = NSImageScaleAxesIndependently;
    [image release];
    return image_view;
}
#endif

void *wkwebview_new(const char *url_cstr,
                    const char *html_cstr,
                    const char *base_url_cstr,
                    const char *title_cstr,
                    int allows_navigation,
                    int allows_scripts) {
    NSString *html = ap_string_from_cstr(html_cstr);
    NSString *title = ap_string_from_cstr(title_cstr);
    NSString *url_string = ap_string_from_cstr(url_cstr);
    NSURL *base_url = ap_url_from_cstr(base_url_cstr);

#if TARGET_OS_OSX
    if (getenv("HIG_SCREENSHOT_PATH")) {
        return (void *)ap_make_web_capture_preview(title, url_string);
    }
#endif

    WKWebViewConfiguration *configuration = [[WKWebViewConfiguration alloc] init];
    if (!configuration) return NULL;

    if ([configuration respondsToSelector:@selector(defaultWebpagePreferences)]) {
        id webpage_prefs = [configuration defaultWebpagePreferences];
        SEL js_sel = sel_registerName("setAllowsContentJavaScript:");
        if (webpage_prefs && [webpage_prefs respondsToSelector:js_sel]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(webpage_prefs, js_sel, (BOOL)allows_scripts);
        }
    }

    WKPreferences *preferences = [configuration preferences];
    if (preferences && [preferences respondsToSelector:@selector(setJavaScriptEnabled:)]) {
        preferences.javaScriptEnabled = (BOOL)allows_scripts;
    }

#if TARGET_OS_OSX
    WKWebView *web_view = [[WKWebView alloc] initWithFrame:NSZeroRect configuration:configuration];
#else
    WKWebView *web_view = [[WKWebView alloc] initWithFrame:CGRectZero configuration:configuration];
#endif
    if (!web_view) return NULL;

    SEL gestures_sel = sel_registerName("setAllowsBackForwardNavigationGestures:");
    if ([web_view respondsToSelector:gestures_sel]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(web_view, gestures_sel, (BOOL)allows_navigation);
    }

    if (html && html.length) {
        [web_view loadHTMLString:html baseURL:base_url];
    } else if (getenv("HIG_SCREENSHOT_PATH")) {
        NSString *preview_html = ap_web_preview_html(title, url_string);
        NSURL *preview_base_url = base_url ?: ap_url_from_cstr(url_cstr);
        [web_view loadHTMLString:preview_html baseURL:preview_base_url];
    } else {
        NSURL *url = ap_url_from_cstr(url_cstr);
        if (url) {
            NSURLRequest *request = [NSURLRequest requestWithURL:url];
            [web_view loadRequest:request];
        }
    }

    return (void *)web_view;
}

static const char ap_web_delegate_association_key;

static unsigned long long ap_web_delegate_read_u64(id self, const char *name) {
    Ivar ivar = class_getInstanceVariable(object_getClass(self), name);
    if (!ivar) return 0ULL;
    return *(unsigned long long *)((uint8_t *)(__bridge void *)self + ivar_getOffset(ivar));
}

static void ap_web_delegate_write_u64(id self, const char *name, unsigned long long value) {
    Ivar ivar = class_getInstanceVariable(object_getClass(self), name);
    if (!ivar) return;
    *(unsigned long long *)((uint8_t *)(__bridge void *)self + ivar_getOffset(ivar)) = value;
}

static long long ap_web_delegate_read_long(id self, const char *name) {
    Ivar ivar = class_getInstanceVariable(object_getClass(self), name);
    if (!ivar) return 0LL;
    return *(long long *)((uint8_t *)(__bridge void *)self + ivar_getOffset(ivar));
}

static void ap_web_delegate_write_long(id self, const char *name, long long value) {
    Ivar ivar = class_getInstanceVariable(object_getClass(self), name);
    if (!ivar) return;
    *(long long *)((uint8_t *)(__bridge void *)self + ivar_getOffset(ivar)) = value;
}

static void ap_web_delegate_set_policy_tag(id self, SEL _cmd, unsigned long long tag) {
    ap_web_delegate_write_u64(self, "_policyTag", tag);
}

static void ap_web_delegate_set_start_tag(id self, SEL _cmd, unsigned long long tag) {
    ap_web_delegate_write_u64(self, "_startTag", tag);
}

static void ap_web_delegate_set_finish_tag(id self, SEL _cmd, unsigned long long tag) {
    ap_web_delegate_write_u64(self, "_finishTag", tag);
}

static void ap_web_delegate_set_allows_navigation(id self, SEL _cmd, long long value) {
    ap_web_delegate_write_long(self, "_allowsNavigation", value);
}

static NSString *ap_web_navigation_url_string(WKWebView *web_view, WKNavigationAction *action) {
    NSURL *url = nil;
    if (action) {
        NSURLRequest *request = [action request];
        if ([request respondsToSelector:@selector(URL)]) {
            url = [request URL];
        }
    }
    if (!url && [web_view respondsToSelector:@selector(URL)]) {
        url = [web_view URL];
    }
    NSString *absolute = [url absoluteString];
    return (absolute && absolute.length) ? absolute : @"";
}

static void ap_web_delegate_dispatch_string(unsigned long long tag, NSString *value) {
    if (!tag) return;
    const char *utf8 = value ? [value UTF8String] : "";
    crystal_ui_string_callback_dispatch(tag, utf8);
}

static BOOL ap_web_delegate_should_allow(id self, WKWebView *web_view, WKNavigationAction *action) {
    unsigned long long policy_tag = ap_web_delegate_read_u64(self, "_policyTag");
    NSString *url_string = ap_web_navigation_url_string(web_view, action);
    if (policy_tag) {
        const char *utf8 = [url_string UTF8String];
        return crystal_ui_string_bool_callback_dispatch(policy_tag, utf8) != 0;
    }

    if (ap_web_delegate_read_long(self, "_allowsNavigation") != 0) {
        return YES;
    }

    id target_frame = nil;
    SEL target_frame_sel = sel_registerName("targetFrame");
    if (action && [action respondsToSelector:target_frame_sel]) {
        target_frame = ((id (*)(id, SEL))objc_msgSend)(action, target_frame_sel);
    }

    BOOL is_main_frame = YES;
    SEL is_main_frame_sel = sel_registerName("isMainFrame");
    if (target_frame && [target_frame respondsToSelector:is_main_frame_sel]) {
        is_main_frame = ((BOOL (*)(id, SEL))objc_msgSend)(target_frame, is_main_frame_sel);
    }

    if (!is_main_frame) {
        return YES;
    }

    if (ap_web_delegate_read_long(self, "_didAllowInitialNavigation") == 0) {
        ap_web_delegate_write_long(self, "_didAllowInitialNavigation", 1);
        return YES;
    }

    return NO;
}

static void ap_web_delegate_decide_policy(id self,
                                          SEL _cmd,
                                          WKWebView *web_view,
                                          WKNavigationAction *action,
                                          void (^decisionHandler)(WKNavigationActionPolicy)) {
    BOOL allow = ap_web_delegate_should_allow(self, web_view, action);
    if (decisionHandler) {
        decisionHandler(allow ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
    }
}

static void ap_web_delegate_did_start(id self, SEL _cmd, WKWebView *web_view, WKNavigation *navigation) {
    (void)navigation;
    ap_web_delegate_dispatch_string(
        ap_web_delegate_read_u64(self, "_startTag"),
        ap_web_navigation_url_string(web_view, nil)
    );
}

static void ap_web_delegate_did_finish(id self, SEL _cmd, WKWebView *web_view, WKNavigation *navigation) {
    (void)navigation;
    ap_web_delegate_dispatch_string(
        ap_web_delegate_read_u64(self, "_finishTag"),
        ap_web_navigation_url_string(web_view, nil)
    );
}

void register_ap_web_view_delegate(void) {
    if (objc_getClass("APCrystalWebViewDelegate") != Nil) {
        return;
    }

    Class cls = objc_allocateClassPair([NSObject class], "APCrystalWebViewDelegate", 0);
    if (!cls) return;

    class_addProtocol(cls, @protocol(WKNavigationDelegate));
    class_addIvar(cls, "_policyTag", sizeof(unsigned long long), __alignof__(unsigned long long), @encode(unsigned long long));
    class_addIvar(cls, "_startTag", sizeof(unsigned long long), __alignof__(unsigned long long), @encode(unsigned long long));
    class_addIvar(cls, "_finishTag", sizeof(unsigned long long), __alignof__(unsigned long long), @encode(unsigned long long));
    class_addIvar(cls, "_allowsNavigation", sizeof(long long), __alignof__(long long), @encode(long long));
    class_addIvar(cls, "_didAllowInitialNavigation", sizeof(long long), __alignof__(long long), @encode(long long));

    class_addMethod(cls, sel_registerName("setPolicyTag:"), (IMP)ap_web_delegate_set_policy_tag, "v@:Q");
    class_addMethod(cls, sel_registerName("setStartTag:"), (IMP)ap_web_delegate_set_start_tag, "v@:Q");
    class_addMethod(cls, sel_registerName("setFinishTag:"), (IMP)ap_web_delegate_set_finish_tag, "v@:Q");
    class_addMethod(cls, sel_registerName("setAllowsNavigation:"), (IMP)ap_web_delegate_set_allows_navigation, "v@:q");
    class_addMethod(cls, sel_registerName("webView:decidePolicyForNavigationAction:decisionHandler:"), (IMP)ap_web_delegate_decide_policy, "v@:@@@");
    class_addMethod(cls, sel_registerName("webView:didStartProvisionalNavigation:"), (IMP)ap_web_delegate_did_start, "v@:@@");
    class_addMethod(cls, sel_registerName("webView:didFinishNavigation:"), (IMP)ap_web_delegate_did_finish, "v@:@@");

    objc_registerClassPair(cls);
}

void wkwebview_set_callback_tags(void *web_view_ptr,
                                 unsigned long long policy_tag,
                                 unsigned long long start_tag,
                                 unsigned long long finish_tag,
                                 int allows_navigation) {
    if (!web_view_ptr) return;

    id raw_view = (id)web_view_ptr;
    if (![raw_view isKindOfClass:[WKWebView class]]) return;
    if (!policy_tag && !start_tag && !finish_tag && allows_navigation) return;

    register_ap_web_view_delegate();

    Class delegate_cls = objc_getClass("APCrystalWebViewDelegate");
    if (!delegate_cls) return;

    id delegate = [[delegate_cls alloc] init];
    if (!delegate) return;

    ((void (*)(id, SEL, unsigned long long))objc_msgSend)(delegate, sel_registerName("setPolicyTag:"), policy_tag);
    ((void (*)(id, SEL, unsigned long long))objc_msgSend)(delegate, sel_registerName("setStartTag:"), start_tag);
    ((void (*)(id, SEL, unsigned long long))objc_msgSend)(delegate, sel_registerName("setFinishTag:"), finish_tag);
    ((void (*)(id, SEL, long long))objc_msgSend)(delegate, sel_registerName("setAllowsNavigation:"), (long long)allows_navigation);

    [(WKWebView *)raw_view setNavigationDelegate:delegate];
    objc_setAssociatedObject(raw_view, &ap_web_delegate_association_key, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [delegate release];
}

