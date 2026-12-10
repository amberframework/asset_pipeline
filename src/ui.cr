require "./ui/fluid"
require "./ui/view"
require "./ui/form_state"
require "./ui/navigation_coordinator"
require "./ui/app_shortcuts"
require "./ui/live_activities"
require "./ui/widgets"
require "./ui/windows"
require "./ui/quick_actions"
require "./ui/views/*"
require "./ui/effects/*"
require "./ui/icon"
require "./ui/font_registry"
require "./ui/menu_bar"
require "./ui/status_bar"
require "./ui/platform_visitor"
require "./ui/theme"
require "./ui/motion"
require "./ui/notifications"
require "./ui/effects/*"
require "./ui/renderers/web_renderer"

# Reactive state and component bridge
require "./ui/state"
require "./ui/view_adapter"

# Actions that run off the main thread, and the queue that brings their
# outcomes back (the interaction contract, view-layer phase 1)
require "./ui/main_queue"
require "./ui/collection_after_release"
require "./ui/action_outcome"
require "./ui/action"

# Native platform infrastructure (memory management, FFI handles, callbacks)
# Keeps the main fiber on the main thread under execution contexts (macOS,
# iOS) and provides `UI::MainThread.assert!` for native entry points.
require "./ui/native/main_thread"
require "./ui/native/release_strategy"
require "./ui/native/lib_objc_runtime"
require "./ui/native/handle_tracker"
require "./ui/native/native_handle"
require "./ui/native/objc_handle"
require "./ui/native/jni_handle"
require "./ui/native/callback_registry"
require "./ui/native/native_view"

# Collection bridge wrappers (platform-gated: ObjC on Darwin, JNI on Android)
require "./ui/native/objc_collections"
require "./ui/native/jni_collections"

# SwiftKit bridge (Phase 3: AppKit/UIKit renderers reach SwiftUI defaults
# through this typed wrapper). Platform-gated to macos/ios; the populator
# module is unconditional so specs can exercise the default-detection
# rule without -Dmacos / -Dios.
require "./ui/native/swiftkit_bridge"
require "./ui/native/swiftkit_overrides"

# Platform-specific renderers (compile-time gated)
require "./ui/renderers/appkit_renderer"
require "./ui/renderers/uikit_renderer"
require "./ui/renderers/android_renderer"

# The effect seam on the AppKit and UIKit renderers (compile-time gated inside)
require "./ui/effect/native_renderer_hook"

# A mounted screen that patches instead of rebuilding (compile-time gated inside)
require "./ui/mounted_screen"

# The native app host: UI::App.run (compile-time gated inside)
require "./ui/app"
