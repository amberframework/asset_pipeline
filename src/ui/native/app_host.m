// app_host.m — the native app host behind `UI::App.run` (src/ui/app.cr).
//
// Crystal owns `main` and calls `ap_app_host_run` once, on the main thread.
// The host creates the application and its window, asks Crystal once for
// the root view (an NSView or UIView the platform renderer built), and runs
// the platform's main run loop. Every Crystal callback arrives on the main
// thread, from that run loop, so work posted to the main dispatch queue (a
// future `UI::MainQueue`) and run-loop observers run there too.
//
// macOS: NSApplication with the standard menus and one window.
// - Closing the window, Cmd-Q or Quit from the Dock stops the loop and
//   returns to Crystal, which then runs the app's shutdown.
// - SIGTERM (kill, a launchd stop), SIGINT and SIGHUP stop the loop the same way.
// - A logout, restart or shutdown calls Crystal's system-quit callback, which
//   runs the app's shutdown and ends the process through Crystal's `exit`
//   (at_exit handlers, log flush), so the system quit goes ahead.
// Returns 0 after a normal close or quit, 1 when Crystal could not render the
// root view, 2 when called off the main thread, 3 when already running and 4
// when one of the host's own AppKit calls raised an Objective-C exception.
//
// iOS: UIApplicationMain with an app delegate and a UIWindowScene delegate,
// both classes made at run time. The scene delegate makes the window when
// the scene connects. `applicationWillTerminate:` calls the system-quit
// callback; iOS usually ends a suspended app without that call, so state
// belongs in a save made when the scene enters the background (a later
// phase adds that hook). UIApplicationMain does not return; the function
// returns only 2 (called off the main thread) or 3 (already running). The app's Info.plist must carry a
// `UIApplicationSceneManifest` dictionary; the app delegate supplies the
// scene configuration.
//
// Compiled without ARC, like the objc_bridge*.m sources, into
// libasset_pipeline_bridge.a by scripts/build_native_bridge.rb.

#include <TargetConditionals.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

typedef void *(*ap_app_host_build_root_view_t)(void *context);
typedef void (*ap_app_host_system_quit_t)(void *context);

enum {
    AP_APP_HOST_OK = 0,
    AP_APP_HOST_NO_ROOT_VIEW = 1,
    AP_APP_HOST_NOT_ON_MAIN_THREAD = 2,
    AP_APP_HOST_ALREADY_RUNNING = 3,
    AP_APP_HOST_OBJC_EXCEPTION = 4,
};

static ap_app_host_build_root_view_t ap_app_host_build_root_view = NULL;
static ap_app_host_system_quit_t ap_app_host_system_quit = NULL;
static void *ap_app_host_context = NULL;
// True from the start of ap_app_host_run until it returns (on iOS, for good).
static int ap_app_host_running = 0;

// Writes a host failure to the platform log at once (Crystal's Log dispatcher
// does not run while the run loop holds the main thread).
void ap_app_host_log_failure(const char *message) {
    NSLog(@"UI::App.run: %s", message ? message : "(no message)");
}

// A line for the platform log from any thread (UI::PlatformLog).
void ap_ui_log(const char *message) {
    NSLog(@"%s", message ? message : "(no message)");
}

#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#include <signal.h>
#include <string.h>

// The window title: the caller's title, else the bundle's display name or
// name, else the process name (an executable run outside a bundle).
static NSString *ap_app_host_title(const char *title) {
    if (title && title[0]) {
        NSString *given = [NSString stringWithUTF8String:title];
        if (given.length) return given;
    }
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    for (NSString *key in @[@"CFBundleDisplayName", @"CFBundleName"]) {
        id value = info[key];
        if ([value isKindOfClass:[NSString class]] && [value length]) return value;
    }
    return [[NSProcessInfo processInfo] processName];
}

// Set by a stop: a stop requested before -[NSApplication run] starts (a
// signal during start-up) skips the loop instead of being lost.
static int ap_app_host_stop_requested = 0;

// Counts calls to ap_app_host_run, so a stop deferred from one run never
// stops a later run in the same process.
static int ap_app_host_generation = 0;

// How many times, AP_APP_HOST_MODAL_RETRY_MS apart, a stop waits for a modal
// session to unwind before it gives up and logs (a session the app drives
// with beginModalSession may never end on its own): about 2 s in all.
enum { AP_APP_HOST_MODAL_STOP_ATTEMPTS = 100, AP_APP_HOST_MODAL_RETRY_MS = 20 };

static void ap_app_host_stop_later(NSApplication *app, int generation, int attempts_left);

// Posts an empty event, so a run loop waiting for events (the app's or a
// modal session's) wakes and sees that it should stop.
static void ap_app_host_post_wake(NSApplication *app) {
    NSEvent *wake = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                       location:NSZeroPoint
                                  modifierFlags:0
                                      timestamp:0
                                   windowNumber:0
                                        context:nil
                                        subtype:0
                                          data1:0
                                          data2:0];
    [app postEvent:wake atStart:NO];
}

// Stops the run loop and posts an empty event so -[NSApplication run]
// returns at once. Runs on the main thread.
static void ap_app_host_stop_now(NSApplication *app, int generation, int attempts_left) {
    if (!ap_app_host_running || generation != ap_app_host_generation) return;
    ap_app_host_stop_requested = 1;
    // A modal session (an alert's runModal) runs its own loop, and a stop now
    // would end only that. End the modal, then stop the app's loop once the
    // modal has unwound. A modal session that has not ended after every attempt (one the app
    // began with beginModalSession and drives itself) does not hold the quit
    // back: the app's loop stops anyway.
    if ([app modalWindow] && attempts_left > 0) {
        [app abortModal];
        ap_app_host_post_wake(app);
        // Try again shortly, once the modal session has had a pass to end.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, AP_APP_HOST_MODAL_RETRY_MS * NSEC_PER_MSEC),
                       dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                           ap_app_host_stop_later(app, generation, attempts_left - 1);
                       });
        return;
    }
    if ([app modalWindow]) {
        ap_app_host_log_failure("a modal session did not end; stopping the app anyway");
    }
    [app stop:nil];
    ap_app_host_post_wake(app);
}

// Asks the main run loop to stop the app on its next pass, in every common
// mode (the modal panel mode included). A run-loop block, not the main
// dispatch queue: that queue is serial, and a main-queue block that is
// running a modal session would hold the stop back until the modal ended.
static void ap_app_host_stop_later(NSApplication *app, int generation, int attempts_left) {
    CFRunLoopRef main_loop = CFRunLoopGetMain();
    CFRunLoopPerformBlock(main_loop, kCFRunLoopCommonModes, ^{
        ap_app_host_stop_now(app, generation, attempts_left);
    });
    CFRunLoopWakeUp(main_loop);
}

// Stops the current run from the main thread (window close, Quit).
static void ap_app_host_stop(NSApplication *app) {
    ap_app_host_stop_now(app, ap_app_host_generation, AP_APP_HOST_MODAL_STOP_ATTEMPTS);
}

// The handler for the stop signals while the loop runs: the dispatch
// sources do the work.
static volatile sig_atomic_t ap_app_host_signal_received = 0;

static void ap_app_host_ignore_signal(int signal_number) {
    (void)signal_number;
    // A signal that lands before its dispatch source is armed still stops
    // the app: the run loop is skipped when this is set.
    ap_app_host_signal_received = 1;
}

// True when the quit comes from a logout, restart or shutdown.
static BOOL ap_app_host_is_system_quit(void) {
    NSAppleEventDescriptor *event = [[NSAppleEventManager sharedAppleEventManager] currentAppleEvent];
    NSAppleEventDescriptor *reason = [event attributeDescriptorForKeyword:kAEQuitReason];
    switch ([reason enumCodeValue]) {
        case kAELogOut:
        case kAEReallyLogOut:
        case kAEShowRestartDialog:
        case kAERestart:
        case kAEShowShutdownDialog:
        case kAEShutDown:
            return YES;
        default:
            return NO;
    }
}

// applicationShouldTerminate: a system quit hands over to Crystal, which runs
// the app's shutdown and exits (the callback does not return); any other quit
// becomes a stop, so control returns to Crystal.
static NSUInteger ap_app_host_should_terminate(id self, SEL _cmd, NSApplication *app) {
    (void)self; (void)_cmd;
    if (ap_app_host_is_system_quit() && ap_app_host_system_quit) {
        ap_app_host_system_quit(ap_app_host_context);
        return NSTerminateNow;
    }
    ap_app_host_stop(app);
    return NSTerminateCancel;
}

// The application delegate, a class made at run time. The caller owns the
// returned object (+1) and releases it.
static id ap_app_host_new_delegate(void) {
    Class delegate_class = objc_getClass("APAppHostDelegate");
    if (!delegate_class) {
        delegate_class = objc_allocateClassPair([NSObject class], "APAppHostDelegate", 0);
        class_addMethod(delegate_class, @selector(applicationShouldTerminate:),
                        (IMP)ap_app_host_should_terminate, "Q@:@");
        objc_registerClassPair(delegate_class);
    }
    return [[delegate_class alloc] init];
}

static NSMenu *ap_app_host_submenu(NSMenu *main_menu, NSString *title) {
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""] autorelease];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:title] autorelease];
    [item setSubmenu:menu];
    [main_menu addItem:item];
    return menu;
}

// The standard menus: the app menu (Hide, Quit), Edit (so text fields get
// undo, cut, copy, paste and select all), and Window (Minimize, Close).
static NSMenu *ap_app_host_main_menu(NSString *title) {
    NSMenu *main_menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];

    NSMenu *app_menu = ap_app_host_submenu(main_menu, title);
    [app_menu addItemWithTitle:[@"Hide " stringByAppendingString:title] action:@selector(hide:) keyEquivalent:@"h"];
    [app_menu addItem:[NSMenuItem separatorItem]];
    [app_menu addItemWithTitle:[@"Quit " stringByAppendingString:title] action:@selector(terminate:) keyEquivalent:@"q"];

    NSMenu *edit_menu = ap_app_host_submenu(main_menu, @"Edit");
    [edit_menu addItemWithTitle:@"Undo" action:@selector(undo:) keyEquivalent:@"z"];
    [edit_menu addItemWithTitle:@"Redo" action:@selector(redo:) keyEquivalent:@"Z"];
    [edit_menu addItem:[NSMenuItem separatorItem]];
    [edit_menu addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [edit_menu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit_menu addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [edit_menu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];

    NSMenu *window_menu = ap_app_host_submenu(main_menu, @"Window");
    [window_menu addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [window_menu addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
    return main_menu;
}

// Centers the root view in the window's content view, at most its width
// less a 20-point margin each side.
// A window with no full-screen content limits of its own re-solves every
// constraint in the window (NSWindow _doUpdateTilingConstraintsImmediately)
// whenever a view's size changes, about 13 ms on a 40-row screen, in a second
// pass after the frame that showed the change. Explicit limits remove that
// pass. These limits are wide enough that full screen and tiling still work
// at any display size (phase 2 measurements, view-layer/phase2-evidence).
static void ap_app_host_set_full_screen_limits(NSWindow *window) {
    [window setMinFullScreenContentSize:NSMakeSize(200, 150)];
    [window setMaxFullScreenContentSize:NSMakeSize(100000, 100000)];
}

// AppKit's update cycle (macOS 26, on by default for apps built with the
// macOS 26 SDK) can hold a click that has already reached the app's event
// queue until the next display frame, while the main thread sits idle. After
// a switch has been used, mouse-downs then waited 0 to 17 ms before AppKit
// dispatched them, and the pressed look reached the screen a frame later
// (the tap-latency lane's toggle_failure row; spec/native_macos/latency/
// README.md). With the update cycle off, AppKit dispatches each event as soon
// as the run loop reads it, as every macOS release before 26 did.
//
// AppKit reads NSApplicationUpdateCycleEnabled once per process, when the
// first window is made or the cycle is first asked about, so this runs before
// the host makes anything. An app that chose a value keeps it: one from its
// Info.plist, from `defaults write`, or from a launch argument
// (-NSApplicationUpdateCycleEnabled YES). Only with none of those is NO put
// in the argument domain, which AppKit honors. AppKit then logs
// "NSApplicationUpdateCycleEnabled=NO" once at launch.
void ap_app_host_dispatch_input_at_once(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *key = @"NSApplicationUpdateCycleEnabled";
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    BOOL app_chose = [[NSBundle mainBundle] objectForInfoDictionaryKey:key] != nil || [defaults objectForKey:key] != nil;
    if (!app_chose) {
        NSMutableDictionary *arguments = [[[defaults volatileDomainForName:NSArgumentDomain] mutableCopy] autorelease];
        if (!arguments) arguments = [NSMutableDictionary dictionary];
        [arguments setObject:@NO forKey:key];
        [defaults setVolatileDomain:arguments forName:NSArgumentDomain];
    }
    [pool drain];
}

static void ap_app_host_pin_root(NSView *root, NSView *content) {
    [root setTranslatesAutoresizingMaskIntoConstraints:NO];
    [NSLayoutConstraint activateConstraints:@[
        [root.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        [root.centerYAnchor constraintEqualToAnchor:content.centerYAnchor],
        [root.widthAnchor constraintLessThanOrEqualToAnchor:content.widthAnchor constant:-40],
    ]];
}

// Puts new_root where old_root is (UI::App.update_view, when a patch had
// to mount the root again). Does nothing when old_root is not shown.
void ap_app_host_replace_root_view(void *old_root, void *new_root) {
    NSView *old_view = (NSView *)old_root;
    NSView *new_view = (NSView *)new_root;
    NSView *content = [old_view superview];
    if (!content || !new_view) return;
    // The old root may hold the control whose tap asked for this update;
    // it stays alive until the current event is done.
    [[old_view retain] autorelease];
    [old_view removeFromSuperview];
    [content addSubview:new_view];
    ap_app_host_pin_root(new_view, content);
}

int ap_app_host_run(int argc, char **argv, const char *title, double width, double height,
                    ap_app_host_build_root_view_t build_root_view,
                    ap_app_host_system_quit_t system_quit, void *context) {
    (void)argc; (void)argv;
    if (![NSThread isMainThread]) return AP_APP_HOST_NOT_ON_MAIN_THREAD;
    if (ap_app_host_running) return AP_APP_HOST_ALREADY_RUNNING;
    ap_app_host_running = 1;
    ap_app_host_stop_requested = 0;
    ap_app_host_signal_received = 0;
    int generation = ++ap_app_host_generation;

    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *window_title = ap_app_host_title(title);
    ap_app_host_build_root_view = build_root_view;
    ap_app_host_system_quit = system_quit;
    ap_app_host_context = context;

    ap_app_host_dispatch_input_at_once();
    NSApplication *app = [NSApplication sharedApplication];
    int stop_signals[] = {SIGTERM, SIGINT, SIGHUP};
    enum { stop_signal_count = 3 };
    struct sigaction previous_actions[stop_signal_count];
    dispatch_source_t signal_sources[stop_signal_count];
    int installed_signal_count = 0;
    dispatch_queue_t signal_queue = NULL;
    id delegate = nil;
    NSWindow *window = nil;
    id close_observer = nil;
    int exit_code = AP_APP_HOST_OK;
    
    // An Objective-C exception from any of the host's own AppKit calls, the
    // window and menu setup included, must not unwind into Crystal's frames,
    // which cannot handle it: it is logged and the host returns 4. The cleanup
    // after the @catch undoes only what was set up before the exception.
    @try {
        delegate = ap_app_host_new_delegate();
        [app setDelegate:delegate];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [app setMainMenu:ap_app_host_main_menu(window_title)];
    
        NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                  NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
        NSRect frame = NSMakeRect(0, 0, width, height);
        window = [[NSWindow alloc] initWithContentRect:frame
                                             styleMask:style
                                               backing:NSBackingStoreBuffered
                                                 defer:NO];
        [window setReleasedWhenClosed:NO];
        ap_app_host_set_full_screen_limits(window);
        [window setTitle:window_title];
    
        // The window paints its own background (windowBackgroundColor), which
        // follows the system appearance, including a change while the app runs.
        NSView *content = [[[NSView alloc] initWithFrame:frame] autorelease];
        [window setContentView:content];
    
        // SIGTERM, SIGINT and SIGHUP stop the loop on the main queue instead
        // of killing the process, so Crystal still runs the app's shutdown.
        // The handler is an empty function rather than SIG_IGN, so processes
        // the app starts get the default dispositions back at exec. The
        // sources run on a private serial queue and hand the stop to the main
        // run loop (see ap_app_host_stop_later). The previous handlers come
        // back once the loop has stopped. They go in before Crystal builds the
        // root view, so a signal that arrives while the app starts (or while
        // rendering spins the run loop) still stops it.
        struct sigaction ignore_action;
        memset(&ignore_action, 0, sizeof(ignore_action));
        ignore_action.sa_handler = ap_app_host_ignore_signal;
        // Blocking calls on other threads restart instead of failing with EINTR.
        ignore_action.sa_flags = SA_RESTART;
        signal_queue = dispatch_queue_create("asset_pipeline.app_host.signals", DISPATCH_QUEUE_SERIAL);
        for (int i = 0; i < stop_signal_count; i++) {
            sigaction(stop_signals[i], &ignore_action, &previous_actions[i]);
            signal_sources[i] = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, stop_signals[i], 0, signal_queue);
            installed_signal_count = i + 1;
            dispatch_source_set_event_handler(signal_sources[i], ^{
                ap_app_host_stop_later(app, generation, AP_APP_HOST_MODAL_STOP_ATTEMPTS);
            });
            dispatch_resume(signal_sources[i]);
        }
    
        NSView *root = (NSView *)build_root_view(context);
        if (root) {
            [content addSubview:root];
            ap_app_host_pin_root(root, content);
    
            close_observer = [[NSNotificationCenter defaultCenter]
                addObserverForName:NSWindowWillCloseNotification
                            object:window
                             queue:nil
                        usingBlock:^(NSNotification *note) {
                            (void)note;
                            ap_app_host_stop(app);
                        }];
    
            [window center];
            [window makeKeyAndOrderFront:nil];
            [app activateIgnoringOtherApps:YES];
            if (!ap_app_host_stop_requested && !ap_app_host_signal_received) [app run];
        } else {
            exit_code = AP_APP_HOST_NO_ROOT_VIEW;
        }
    } @catch (NSException *exception) {
        NSLog(@"UI::App.run: Objective-C exception %@: %@", exception.name, exception.reason);
        exit_code = AP_APP_HOST_OBJC_EXCEPTION;
    }
    if (close_observer) [[NSNotificationCenter defaultCenter] removeObserver:close_observer];
    [window orderOut:nil];
    
    for (int i = 0; i < installed_signal_count; i++) {
        dispatch_source_cancel(signal_sources[i]);
        dispatch_release(signal_sources[i]);
        sigaction(stop_signals[i], &previous_actions[i], NULL);
    }
    if (signal_queue) dispatch_release(signal_queue);
    [window release];
    [app setDelegate:nil];
    [delegate release];
    ap_app_host_build_root_view = NULL;
    ap_app_host_system_quit = NULL;
    ap_app_host_context = NULL;
    [pool drain];
    ap_app_host_running = 0;
    return exit_code;
}

#else
#import <UIKit/UIKit.h>

// The scene's window. One scene: the Info.plist sets
// UIApplicationSupportsMultipleScenes to false (the root view can be in one
// window at a time).
static UIWindow *ap_app_host_window = nil;

static void ap_app_host_set_window(UIWindow *window) {
    if (ap_app_host_window == window) return;
    [ap_app_host_window release];
    ap_app_host_window = [window retain];
}

// -[UIWindowSceneDelegate window]
static UIWindow *ap_app_host_scene_window(id self, SEL _cmd) {
    (void)self; (void)_cmd;
    return ap_app_host_window;
}

// Shows the failure message in place of the root view, so a developer sees
// that the app could not render (the log has the details).
static void ap_app_host_show_failure_label(UIViewController *controller) {
    for (UIView *subview in [[controller.view.subviews copy] autorelease]) [subview removeFromSuperview];
    UILabel *label = [[[UILabel alloc] init] autorelease];
    label.text = @"The app's view could not be shown. See the log.";
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = [UIColor secondaryLabelColor];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [controller.view addSubview:label];
    UILayoutGuide *safe = controller.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [label.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [label.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [label.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-40],
    ]];
}

// Centers the root view in the safe area, at most its width less a 20-point
// margin each side.
static void ap_app_host_pin_root(UIView *root, UIView *container) {
    root.translatesAutoresizingMaskIntoConstraints = NO;
    UILayoutGuide *safe = container.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [root.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [root.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [root.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-40],
    ]];
}

// Puts new_root where old_root is (UI::App.update_view, when a patch had
// to mount the root again). Does nothing when old_root is not shown.
void ap_app_host_replace_root_view(void *old_root, void *new_root) {
    UIView *old_view = (UIView *)old_root;
    UIView *new_view = (UIView *)new_root;
    UIView *container = old_view.superview;
    if (!container || !new_view) return;
    // The old root may hold the control whose tap asked for this update;
    // it stays alive until the current event is done.
    [[old_view retain] autorelease];
    [old_view removeFromSuperview];
    [container addSubview:new_view];
    ap_app_host_pin_root(new_view, container);
}

// -[UISceneDelegate scene:willConnectToSession:options:] makes the window,
// asks Crystal for the root view and shows it inside the safe area. After a
// scene reconnects, Crystal hands back the same root view, which moves into
// the new window.
static void ap_app_host_scene_will_connect(id self, SEL _cmd, UIScene *scene,
                                           UISceneSession *session, UISceneConnectionOptions *options) {
    (void)self; (void)_cmd; (void)session; (void)options;
    if (![scene isKindOfClass:[UIWindowScene class]]) return;

    UIWindow *window = [[[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene] autorelease];
    UIViewController *controller = [[[UIViewController alloc] init] autorelease];
    // systemBackgroundColor follows the system appearance.
    controller.view.backgroundColor = [UIColor systemBackgroundColor];
    window.rootViewController = controller;

    // An Objective-C exception must not unwind into Crystal's frames.
    @try {
        UIView *root = ap_app_host_build_root_view ? (UIView *)ap_app_host_build_root_view(ap_app_host_context) : nil;
        if (root) {
            [controller.view addSubview:root];
            ap_app_host_pin_root(root, controller.view);
        } else {
            // Crystal logged the failure; say so on screen too, so a developer sees it.
            ap_app_host_log_failure("the root view could not be rendered");
            ap_app_host_show_failure_label(controller);
        }
    } @catch (NSException *exception) {
        NSLog(@"UI::App.run: Objective-C exception %@: %@", exception.name, exception.reason);
        ap_app_host_show_failure_label(controller);
    }
    ap_app_host_set_window(window);
    [window makeKeyAndVisible];
}

// -[UISceneDelegate sceneDidDisconnect:]
static void ap_app_host_scene_did_disconnect(id self, SEL _cmd, UIScene *scene) {
    (void)self; (void)_cmd;
    // Only the window of the scene that went away.
    if (ap_app_host_window && ap_app_host_window.windowScene == (UIWindowScene *)scene) {
        ap_app_host_set_window(nil);
    }
}

// -[UIApplicationDelegate application:configurationForConnectingSceneSession:options:]
static UISceneConfiguration *ap_app_host_scene_configuration(id self, SEL _cmd, UIApplication *application,
                                                             UISceneSession *session,
                                                             UISceneConnectionOptions *options) {
    (void)self; (void)_cmd; (void)application; (void)options;
    UISceneConfiguration *configuration =
        [[[UISceneConfiguration alloc] initWithName:@"Default" sessionRole:session.role] autorelease];
    configuration.delegateClass = objc_getClass("APAppHostSceneDelegate");
    return configuration;
}

// -[UIApplicationDelegate applicationWillTerminate:] hands over to Crystal,
// which runs the app's shutdown and exits.
static void ap_app_host_will_terminate(id self, SEL _cmd, UIApplication *application) {
    (void)self; (void)_cmd; (void)application;
    if (ap_app_host_system_quit) ap_app_host_system_quit(ap_app_host_context);
}

static void ap_app_host_register_classes(void) {
    if (!objc_getClass("APAppHostSceneDelegate")) {
        Class scene_delegate = objc_allocateClassPair([UIResponder class], "APAppHostSceneDelegate", 0);
        class_addProtocol(scene_delegate, @protocol(UIWindowSceneDelegate));
        class_addMethod(scene_delegate, @selector(scene:willConnectToSession:options:),
                        (IMP)ap_app_host_scene_will_connect, "v@:@@@");
        class_addMethod(scene_delegate, @selector(sceneDidDisconnect:),
                        (IMP)ap_app_host_scene_did_disconnect, "v@:@");
        class_addMethod(scene_delegate, @selector(window), (IMP)ap_app_host_scene_window, "@@:");
        objc_registerClassPair(scene_delegate);
    }
    if (!objc_getClass("APAppHostDelegate")) {
        Class app_delegate = objc_allocateClassPair([UIResponder class], "APAppHostDelegate", 0);
        class_addProtocol(app_delegate, @protocol(UIApplicationDelegate));
        class_addMethod(app_delegate, @selector(application:configurationForConnectingSceneSession:options:),
                        (IMP)ap_app_host_scene_configuration, "@@:@@@");
        class_addMethod(app_delegate, @selector(applicationWillTerminate:),
                        (IMP)ap_app_host_will_terminate, "v@:@");
        objc_registerClassPair(app_delegate);
    }
}

int ap_app_host_run(int argc, char **argv, const char *title, double width, double height,
                    ap_app_host_build_root_view_t build_root_view,
                    ap_app_host_system_quit_t system_quit, void *context) {
    // iOS windows fill their scene; the title and size are macOS-only.
    (void)title; (void)width; (void)height;
    if (![NSThread isMainThread]) return AP_APP_HOST_NOT_ON_MAIN_THREAD;
    if (ap_app_host_running) return AP_APP_HOST_ALREADY_RUNNING;
    ap_app_host_running = 1;

    ap_app_host_build_root_view = build_root_view;
    ap_app_host_system_quit = system_quit;
    ap_app_host_context = context;
    ap_app_host_register_classes();
    return UIApplicationMain(argc, argv, nil, @"APAppHostDelegate");
}
#endif
