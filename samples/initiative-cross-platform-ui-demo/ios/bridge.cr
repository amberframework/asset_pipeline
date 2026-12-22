# Phase 6 iOS bridge — exposed via build_crystal_lib.sh as libcascade.a.
#
# C ABI:
#   void cascade_init(void)          — must be called once before any
#                                       render call. Seeds Crystal class-var
#                                       state that the iOS embedding skips
#                                       (per Phase 3 R9 BX/class-init gap).
#   void* cascade_render(const char*) — builds a UI::View from the slug,
#                                       renders it via the UIKit renderer,
#                                       returns the raw UIView* with +1
#                                       retain (Swift takes ownership).
#
# This file is the iOS-only twin of samples/cross_platform/ios_host/hig_bridge.cr;
# both share the same cross-compile pattern documented in
# samples/cross_platform/ios_host/build_crystal_lib.sh.

{% if flag?(:ios) %}
  require "../app"
  require "../../../src/ui/renderers/uikit_renderer"
  require "../../../src/ui/probes"

  module CascadeBridge
    @@initialized = false
    @@routes : UI::MountedScreen::Routes? = nil

    def self.initialize_runtime : Nil
      return if @@initialized
      GC.init
      # Swift owns main. Run the Crystal startup code once so computed
      # constants (including the brand colors) exist before the first host.
      Crystal.init_runtime
      Crystal.main_user_code(0, Pointer(Pointer(UInt8)).null)
      UI::Probes::DismissProbe.reset
      UI::Probes::ToggleProbe.reset
      UI::Probes::SliderProbe.reset
      UI::Probes::TapProbe.reset
      UI::Probes::FormRowProbe.reset
      UI::Probes::RuntimeOverrideProbe.reset
      @@initialized = true
    end

    def self.mount(slug : String) : Void*
      # Install live metrics before the screen measures its content.
      routes = @@routes ||= begin
        renderer = UI::UIKit::Renderer.new
        renderer.design_tokens = InitiativeDemo.brand_tokens
        UI::MountedScreen::Routes.new(renderer)
      end
      screen = routes.show(slug, build_view(slug))
      LibObjCRuntime.objc_retain(screen.native_view.handle.ptr!)
    end

    def self.build_view(slug : String) : UI::View
      state = InitiativeDemo::State.new
      view = InitiativeDemo.build_screen(slug, state)
      # Tag the root for XCUITest discovery (mirrors hig-component-root
      # in the older iOS host).
      view.accessibility_label = "cascade-root-#{slug}" if view.accessibility_label.to_s.empty?
      view.test_id = "cascade-root-#{slug}" if view.test_id.to_s.empty?
      view
    end
  end

  # ---------------------------------------------------------------------------
  # C ABI exports
  # ---------------------------------------------------------------------------

  fun cascade_init : Void
    CascadeBridge.initialize_runtime
  end

  fun cascade_render(slug_ptr : LibC::Char*) : Void*
    CascadeBridge.initialize_runtime
    slug = String.new(slug_ptr)
    CascadeBridge.mount(slug)
  end
{% end %}
