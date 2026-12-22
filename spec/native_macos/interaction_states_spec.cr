require "spec"
require "../../src/ui"

# A view's hover, press and preview looks on AppKit
# (`UI::View#interaction_feedback`, `#preview_state`, and a button's
# `hovered_surface_style` and `pressed_surface_style`). Nothing here opens a
# window: the pointer is simulated through the same flags the tracking area
# and the mouse-down relay set, and the look is read back from its layers.
{% if flag?(:macos) %}
  module InteractionStatesSpec
    alias Bridge = UI::AppKit::LibObjCBridge
    alias Surface = UI::Effects::LibSwiftKitSurface

    RESTING = 0
    HOVERED = 1
    PRESSED = 2

    # What the look shows: phase, face, offset down, tint alpha, edge bar,
    # focus ring, lift shadow, and a press the mouse-down relay holds.
    record Shown, phase : Int32, face : Int32, offset_down : Float64, tint_alpha : Float64,
      shows_edge : Bool, shows_focus_ring : Bool, shows_lift_shadow : Bool, is_relay_pressed : Bool

    def self.layer(native : UI::NativeView) : Void*
      Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("layer"))
    end

    def self.shown(native : UI::NativeView) : Shown?
      values = StaticArray(Float64, 8).new(0.0)
      return nil if Surface.apsk_surface_interaction_probe(layer(native), values.to_unsafe) == 0
      Shown.new(values[0].to_i, values[1].to_i, values[2], values[3], values[4] == 1.0, values[5] == 1.0, values[6] == 1.0, values[7] == 1.0)
    end

    def self.shown!(native : UI::NativeView) : Shown
      shown(native) || raise "the view carries no interaction look"
    end

    def self.simulate(native : UI::NativeView, *, hovered : Bool = false, pressed : Bool = false) : Nil
      Surface.apsk_surface_interaction_simulate(layer(native), hovered ? 1 : 0, pressed ? 1 : 0)
    end

    def self.face_shown?(native : UI::NativeView, face : Int32) : Bool
      Surface.apsk_surface_face_is_shown(layer(native), face) == 1
    end

    # How many times each face (resting, hovered, pressed) was cleared for
    # new values.
    def self.face_clear_counts(native : UI::NativeView) : Array(Int32)
      [RESTING, HOVERED, PRESSED].map { |face| Surface.apsk_surface_face_clear_count(layer(native), face) }
    end

    # Sends the mouse-down relay one event (kinds in the Swift entry point).
    def self.relay(kind : Int32, view : UI::NativeView? = nil) : Nil
      pointer = view ? view.handle.ptr! : Pointer(Void).null
      Surface.apsk_surface_interaction_relay_receive(kind, pointer, 0.0, 0.0)
    end

    RELAY_MOUSE_DOWN    = 0
    RELAY_MOUSE_UP      = 2
    RELAY_BUTTON_UP     = 3
    RELAY_MENU_TRACKING = 4
    RELAY_RESIGN_KEY    = 5

    def self.face_layer_count(native : UI::NativeView, face : Int32) : Int32
      Surface.apsk_surface_face_drawn_layer_count(layer(native), face)
    end

    def self.color(red : Float64) : UI::Color
      UI::Color.new(r: red, g: 0.5, b: 0.5)
    end

    # A borderless button with a corner radius (so the SwiftUI facade, held
    # by a backing view) and a resting, hovered and pressed face.
    def self.faced_button(*, hovered : Bool = true, pressed : Bool = true) : UI::Button
      button = UI::Button.new("Save", style: UI::ButtonStyle::Borderless) { }
      button.corner_radius = 6.0
      button.background_fill_color = color(0.2)
      button.hovered_surface_style = UI::SurfaceStyle.new(background_fill_color: color(0.4)) if hovered
      if pressed
        button.pressed_surface_style = UI::SurfaceStyle.new(
          background_fill_color: color(0.6),
          list_of_inner_shadows: [UI::InnerShadow.new(UI::Color.new(r: 0.0, g: 0.0, b: 0.0, a: 0.3), offset_y: 1.0, blur_radius: 2.0)])
      end
      button
    end

    def self.render(view : UI::View) : UI::NativeView
      UI::AppKit::Renderer.new.full_remount(view)
    end
  end

  describe UI::AppKit::Renderer, "interaction looks" do
    # The motion assertions need full motion even on a reduced-motion host.
    before_all { UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(0) }
    after_all { UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(-1) }

    it "attaches no look to a view at the defaults" do
      button = UI::Button.new("Save") { }
      button.background_fill_color = InteractionStatesSpec.color(0.2)
      InteractionStatesSpec.shown(InteractionStatesSpec.render(button)).should be_nil
    end

    it "draws a button's hovered and pressed faces once, beside a resting face, hidden" do
      native = InteractionStatesSpec.render(InteractionStatesSpec.faced_button)
      InteractionStatesSpec.face_layer_count(native, InteractionStatesSpec::RESTING).should eq(1)
      InteractionStatesSpec.face_layer_count(native, InteractionStatesSpec::HOVERED).should eq(1)
      InteractionStatesSpec.face_layer_count(native, InteractionStatesSpec::PRESSED).should eq(2)
      InteractionStatesSpec.face_shown?(native, InteractionStatesSpec::RESTING).should be_true
      InteractionStatesSpec.face_shown?(native, InteractionStatesSpec::HOVERED).should be_false
      InteractionStatesSpec.face_shown?(native, InteractionStatesSpec::PRESSED).should be_false
    end

    it "shows the hovered face while hovered and the pressed face while pressed, then rests" do
      native = InteractionStatesSpec.render(InteractionStatesSpec.faced_button)
      InteractionStatesSpec.simulate(native, hovered: true)
      InteractionStatesSpec.shown!(native).face.should eq(InteractionStatesSpec::HOVERED)
      InteractionStatesSpec.face_shown?(native, InteractionStatesSpec::RESTING).should be_false
      InteractionStatesSpec.shown!(native).tint_alpha.should eq(0.0)

      InteractionStatesSpec.simulate(native, hovered: true, pressed: true)
      InteractionStatesSpec.shown!(native).face.should eq(InteractionStatesSpec::PRESSED)
      InteractionStatesSpec.face_shown?(native, InteractionStatesSpec::PRESSED).should be_true
      InteractionStatesSpec.face_shown?(native, InteractionStatesSpec::HOVERED).should be_false

      InteractionStatesSpec.simulate(native)
      InteractionStatesSpec.shown!(native).face.should eq(InteractionStatesSpec::RESTING)
      InteractionStatesSpec.face_shown?(native, InteractionStatesSpec::RESTING).should be_true
    end

    it "tints the resting face for a phase that has no face of its own" do
      native = InteractionStatesSpec.render(InteractionStatesSpec.faced_button(hovered: false, pressed: false).tap { |button|
        button.interaction_feedback = UI::InteractionFeedback::Sink
      })
      InteractionStatesSpec.simulate(native, hovered: true)
      shown = InteractionStatesSpec.shown!(native)
      shown.face.should eq(InteractionStatesSpec::RESTING)
      shown.tint_alpha.should be_close(0.035, 0.001)
      InteractionStatesSpec.simulate(native, pressed: true)
      InteractionStatesSpec.shown!(native).tint_alpha.should be_close(0.1, 0.001)
    end

    it "pins the shown face to a preview state whatever the pointer does" do
      button = InteractionStatesSpec.faced_button
      button.preview_state = UI::PreviewState::Pressed
      native = InteractionStatesSpec.render(button)
      InteractionStatesSpec.shown!(native).face.should eq(InteractionStatesSpec::PRESSED)
      InteractionStatesSpec.simulate(native, hovered: true)
      InteractionStatesSpec.shown!(native).face.should eq(InteractionStatesSpec::PRESSED)
    end

    it "keeps a disabled button resting under hover and press" do
      button = InteractionStatesSpec.faced_button
      button.disabled = true
      native = InteractionStatesSpec.render(button)
      InteractionStatesSpec.simulate(native, hovered: true, pressed: true)
      shown = InteractionStatesSpec.shown!(native)
      shown.phase.should eq(0)
      shown.face.should eq(InteractionStatesSpec::RESTING)
    end

    it "moves a Sink view down one point only while pressed" do
      toggle = UI::Toggle.new("Sync", true)
      toggle.interaction_feedback = UI::InteractionFeedback::Sink
      native = InteractionStatesSpec.render(toggle)
      InteractionStatesSpec.simulate(native, hovered: true)
      InteractionStatesSpec.shown!(native).offset_down.should eq(0.0)
      InteractionStatesSpec.simulate(native, hovered: true, pressed: true)
      InteractionStatesSpec.shown!(native).offset_down.should eq(1.0)
      InteractionStatesSpec.simulate(native)
      InteractionStatesSpec.shown!(native).offset_down.should eq(0.0)
    end

    it "raises a Lift view two points over a shadow while hovered" do
      stack = UI::HStack.new
      stack.interaction_feedback = UI::InteractionFeedback::Lift
      stack << UI::Label.new("Row")
      native = InteractionStatesSpec.render(stack)
      InteractionStatesSpec.shown!(native).shows_lift_shadow.should be_false
      InteractionStatesSpec.simulate(native, hovered: true)
      shown = InteractionStatesSpec.shown!(native)
      shown.offset_down.should eq(-2.0)
      shown.shows_lift_shadow.should be_true
    end

    it "shows an Edge view's accent bar on hover and on a focus preview, and no focus ring" do
      stack = UI::HStack.new
      stack.interaction_feedback = UI::InteractionFeedback::Edge
      stack << UI::Label.new("Row")
      native = InteractionStatesSpec.render(stack)
      InteractionStatesSpec.shown!(native).shows_edge.should be_false
      InteractionStatesSpec.simulate(native, hovered: true)
      InteractionStatesSpec.shown!(native).shows_edge.should be_true

      stack.preview_state = UI::PreviewState::Focus
      focused = InteractionStatesSpec.shown!(InteractionStatesSpec.render(stack))
      focused.shows_edge.should be_true
      focused.shows_focus_ring.should be_false
    end

    it "draws a focus ring for a Focus preview on a view without Edge feedback" do
      stack = UI::VStack.new
      stack.preview_state = UI::PreviewState::Focus
      stack << UI::Label.new("Row")
      shown = InteractionStatesSpec.shown!(InteractionStatesSpec.render(stack))
      shown.phase.should eq(3)
      shown.shows_focus_ring.should be_true
    end
  end

  describe "SwiftKit interaction entry points at their edges" do
    it "clears the first and last face (resting, pressed) and refuses a face one past either end" do
      native = InteractionStatesSpec.render(InteractionStatesSpec.faced_button)
      layer = InteractionStatesSpec.layer(native)
      resting, hovered, pressed = InteractionStatesSpec.face_clear_counts(native)
      InteractionStatesSpec::Surface.apsk_surface_face_clear(layer, 0)
      InteractionStatesSpec::Surface.apsk_surface_face_clear(layer, 2)
      InteractionStatesSpec.face_clear_counts(native).should eq([resting + 1, hovered, pressed + 1])
      InteractionStatesSpec.face_layer_count(native, InteractionStatesSpec::RESTING).should eq(0)
      InteractionStatesSpec.face_layer_count(native, InteractionStatesSpec::PRESSED).should eq(0)

      InteractionStatesSpec::Surface.apsk_surface_face_clear(layer, -1)
      InteractionStatesSpec::Surface.apsk_surface_face_clear(layer, 3)
      InteractionStatesSpec.face_clear_counts(native).should eq([resting + 1, hovered, pressed + 1])
      InteractionStatesSpec.face_layer_count(native, InteractionStatesSpec::HOVERED).should eq(1)
    end

    it "updates a look to the last feedback (Edge) and preview (Focus), and treats one step above as None" do
      stack = UI::VStack.new
      stack.interaction_feedback = UI::InteractionFeedback::Sink
      stack << UI::Label.new("Row")
      native = InteractionStatesSpec.render(stack)
      layer = InteractionStatesSpec.layer(native)

      InteractionStatesSpec::Surface.apsk_surface_interaction_update(layer, 3, 3, 0).should eq(1)
      shown = InteractionStatesSpec.shown!(native)
      shown.phase.should eq(3)
      shown.shows_edge.should be_true

      InteractionStatesSpec::Surface.apsk_surface_interaction_update(layer, 4, 4, 0).should eq(1)
      InteractionStatesSpec.simulate(native, hovered: true, pressed: true)
      shown = InteractionStatesSpec.shown!(native)
      shown.phase.should eq(2)
      shown.shows_edge.should be_false
      shown.offset_down.should eq(0.0)
      InteractionStatesSpec.simulate(native)
    end

    it "updates nothing and answers 0 for a view with no look" do
      native = InteractionStatesSpec.render(UI::VStack.new)
      InteractionStatesSpec::Surface.apsk_surface_interaction_update(InteractionStatesSpec.layer(native), 1, 0, 0).should eq(0)
      InteractionStatesSpec.shown(native).should be_nil
    end

    it "refuses a face one past either end and draws into the first and last face (resting, pressed)" do
      native = InteractionStatesSpec.render(UI::VStack.new)
      layer = InteractionStatesSpec.layer(native)
      color = UI::AppKit::LibObjCBridge.objc_send(
        UI::AppKit::LibObjCBridge.objc_send(UI::AppKit::LibObjCBridge.objc_getClass("NSColor"), UI::AppKit::LibObjCBridge.sel_registerName("redColor")),
        UI::AppKit::LibObjCBridge.sel_registerName("CGColor"))
      # One past either end first: a value mapped onto a real face would
      # show up in that face's count.
      InteractionStatesSpec::Surface.apsk_surface_face_set_fill(layer, 3, color)
      InteractionStatesSpec::Surface.apsk_surface_face_set_fill(layer, -1, color)
      {0, 1, 2}.each do |face|
        InteractionStatesSpec::Surface.apsk_surface_face_drawn_layer_count(layer, face).should eq(0)
      end

      InteractionStatesSpec::Surface.apsk_surface_face_set_fill(layer, 0, color)
      InteractionStatesSpec::Surface.apsk_surface_face_set_fill(layer, 2, color)
      InteractionStatesSpec::Surface.apsk_surface_face_drawn_layer_count(layer, 0).should eq(1)
      InteractionStatesSpec::Surface.apsk_surface_face_drawn_layer_count(layer, 1).should eq(0)
      InteractionStatesSpec::Surface.apsk_surface_face_drawn_layer_count(layer, 2).should eq(1)
      InteractionStatesSpec::Surface.apsk_surface_face_drawn_layer_count(layer, 3).should eq(0)
      InteractionStatesSpec::Surface.apsk_surface_face_drawn_layer_count(layer, -1).should eq(0)
    end

    it "treats feedback and preview -1 as None, on attach and on update" do
      sink_stack = UI::VStack.new
      sink_stack.interaction_feedback = UI::InteractionFeedback::Sink
      sink_stack << UI::Label.new("Row")

      attached = InteractionStatesSpec.render(sink_stack)
      InteractionStatesSpec::Surface.apsk_surface_interaction_attach(InteractionStatesSpec.layer(attached), -1, -1, 0)
      InteractionStatesSpec.shown!(attached).phase.should eq(0)
      InteractionStatesSpec.simulate(attached, hovered: true)
      InteractionStatesSpec.shown!(attached).phase.should eq(1)
      InteractionStatesSpec.simulate(attached, hovered: true, pressed: true)
      shown = InteractionStatesSpec.shown!(attached)
      shown.offset_down.should eq(0.0)
      shown.shows_edge.should be_false
      InteractionStatesSpec.simulate(attached)

      updated = InteractionStatesSpec.render(sink_stack)
      InteractionStatesSpec::Surface.apsk_surface_interaction_update(InteractionStatesSpec.layer(updated), -1, -1, 0).should eq(1)
      InteractionStatesSpec.shown!(updated).phase.should eq(0)
      InteractionStatesSpec.simulate(updated, hovered: true)
      InteractionStatesSpec.shown!(updated).phase.should eq(1)
      InteractionStatesSpec.simulate(updated, hovered: true, pressed: true)
      shown = InteractionStatesSpec.shown!(updated)
      shown.offset_down.should eq(0.0)
      shown.shows_edge.should be_false
      InteractionStatesSpec.simulate(updated)
    end

    it "takes the last feedback (Edge) and treats a value one past it as None" do
      edge_native = InteractionStatesSpec.render(UI::VStack.new)
      InteractionStatesSpec::Surface.apsk_surface_interaction_attach(InteractionStatesSpec.layer(edge_native), 3, 0, 0)
      InteractionStatesSpec.simulate(edge_native, hovered: true)
      InteractionStatesSpec.shown!(edge_native).shows_edge.should be_true

      unknown_native = InteractionStatesSpec.render(UI::VStack.new)
      InteractionStatesSpec::Surface.apsk_surface_interaction_attach(InteractionStatesSpec.layer(unknown_native), 4, 0, 0)
      InteractionStatesSpec.simulate(unknown_native, hovered: true, pressed: true)
      shown = InteractionStatesSpec.shown!(unknown_native)
      shown.shows_edge.should be_false
      shown.offset_down.should eq(0.0)
    end

    it "takes the last preview state (Focus) and follows the pointer for a value one past it" do
      focus_native = InteractionStatesSpec.render(UI::VStack.new)
      InteractionStatesSpec::Surface.apsk_surface_interaction_attach(InteractionStatesSpec.layer(focus_native), 0, 3, 0)
      InteractionStatesSpec.shown!(focus_native).phase.should eq(3)

      unknown_native = InteractionStatesSpec.render(UI::VStack.new)
      InteractionStatesSpec::Surface.apsk_surface_interaction_attach(InteractionStatesSpec.layer(unknown_native), 0, 4, 0)
      InteractionStatesSpec.shown!(unknown_native).phase.should eq(0)
      InteractionStatesSpec.simulate(unknown_native, hovered: true)
      InteractionStatesSpec.shown!(unknown_native).phase.should eq(1)
    end
  end

  describe "the mouse-down relay" do
    it "presses the nearest view with a look under a mouse-down and releases it at the mouse-up" do
      native = InteractionStatesSpec.render(InteractionStatesSpec.faced_button)
      InteractionStatesSpec.relay(InteractionStatesSpec::RELAY_MOUSE_DOWN, native)
      shown = InteractionStatesSpec.shown!(native)
      shown.is_relay_pressed.should be_true
      shown.face.should eq(InteractionStatesSpec::PRESSED)
      InteractionStatesSpec.relay(InteractionStatesSpec::RELAY_MOUSE_UP)
      shown = InteractionStatesSpec.shown!(native)
      shown.is_relay_pressed.should be_false
      shown.face.should eq(InteractionStatesSpec::RESTING)
    end

    it "releases a press whose mouse-up a tracking loop took, at the next button check" do
      native = InteractionStatesSpec.render(InteractionStatesSpec.faced_button)
      InteractionStatesSpec.relay(InteractionStatesSpec::RELAY_MOUSE_DOWN, native)
      InteractionStatesSpec.relay(InteractionStatesSpec::RELAY_BUTTON_UP)
      InteractionStatesSpec.shown!(native).is_relay_pressed.should be_false
    end

    it "releases a press when a menu starts tracking or the window resigns key" do
      native = InteractionStatesSpec.render(InteractionStatesSpec.faced_button)
      {InteractionStatesSpec::RELAY_MENU_TRACKING, InteractionStatesSpec::RELAY_RESIGN_KEY}.each do |kind|
        InteractionStatesSpec.relay(InteractionStatesSpec::RELAY_MOUSE_DOWN, native)
        InteractionStatesSpec.shown!(native).is_relay_pressed.should be_true
        InteractionStatesSpec.relay(kind)
        InteractionStatesSpec.shown!(native).is_relay_pressed.should be_false
      end
    end

    it "presses nothing for a mouse-down on a view with no look, or on no view" do
      faced = InteractionStatesSpec.render(InteractionStatesSpec.faced_button)
      plain = InteractionStatesSpec.render(UI::VStack.new)
      InteractionStatesSpec.relay(InteractionStatesSpec::RELAY_MOUSE_DOWN, plain)
      InteractionStatesSpec.relay(InteractionStatesSpec::RELAY_MOUSE_DOWN)
      InteractionStatesSpec.shown!(faced).is_relay_pressed.should be_false
    end

    it "leaves an AppKit button that reports its own press to that report" do
      leaf = UI::Button.new("Save") { }
      leaf.interaction_feedback = UI::InteractionFeedback::Sink
      native = InteractionStatesSpec.render(leaf)
      # The plain AppKit button view holds the NSButton, which is what a
      # click hits.
      subviews = InteractionStatesSpec::Bridge.objc_send(native.handle.ptr!, InteractionStatesSpec::Bridge.sel_registerName("subviews"))
      ns_button = InteractionStatesSpec::Bridge.objc_send(subviews, InteractionStatesSpec::Bridge.sel_registerName("firstObject"))
      ns_button.null?.should be_false
      InteractionStatesSpec::Surface.apsk_surface_interaction_relay_receive(InteractionStatesSpec::RELAY_MOUSE_DOWN, ns_button, 0.0, 0.0)
      InteractionStatesSpec.shown!(native).is_relay_pressed.should be_false
      InteractionStatesSpec.relay(InteractionStatesSpec::RELAY_MOUSE_UP)
    end
  end

  describe UI::MountedScreen, "interaction looks" do
    # The motion assertions need full motion even on a reduced-motion host.
    before_all { UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(0) }
    after_all { UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(-1) }

    it "sets a new preview state on the mounted button, mounting nothing" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, InteractionStatesSpec.faced_button)
      before = mounted.native_view
      changed = InteractionStatesSpec.faced_button
      changed.preview_state = UI::PreviewState::Hover
      summary = mounted.update(changed)
      summary.mounted_view_count.should eq(0)
      mounted.native_view.should be(before)
      InteractionStatesSpec.shown!(mounted.native_view).face.should eq(InteractionStatesSpec::HOVERED)
    end

    it "sets a new pressed face on the mounted button, mounting nothing" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, InteractionStatesSpec.faced_button)
      summary = mounted.update(InteractionStatesSpec.faced_button(pressed: false))
      summary.mounted_view_count.should eq(0)
      InteractionStatesSpec.face_layer_count(mounted.native_view, InteractionStatesSpec::PRESSED).should eq(0)
      InteractionStatesSpec.face_layer_count(mounted.native_view, InteractionStatesSpec::HOVERED).should eq(1)
    end

    it "rests a button disabled by a patch, mounting nothing, and follows the pointer again when enabled" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, InteractionStatesSpec.faced_button)
      InteractionStatesSpec.simulate(mounted.native_view, hovered: true, pressed: true)
      InteractionStatesSpec.shown!(mounted.native_view).face.should eq(InteractionStatesSpec::PRESSED)

      disabled = InteractionStatesSpec.faced_button
      disabled.disabled = true
      mounted.update(disabled).mounted_view_count.should eq(0)
      shown = InteractionStatesSpec.shown!(mounted.native_view)
      shown.phase.should eq(0)
      shown.face.should eq(InteractionStatesSpec::RESTING)

      mounted.update(InteractionStatesSpec.faced_button).mounted_view_count.should eq(0)
      InteractionStatesSpec.simulate(mounted.native_view, hovered: true)
      InteractionStatesSpec.shown!(mounted.native_view).face.should eq(InteractionStatesSpec::HOVERED)
    end

    it "steps a preview state in place: no face is redrawn and a relayed press survives" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, InteractionStatesSpec.faced_button)
      counts_before = InteractionStatesSpec.face_clear_counts(mounted.native_view)
      InteractionStatesSpec.relay(InteractionStatesSpec::RELAY_MOUSE_DOWN, mounted.native_view)
      InteractionStatesSpec.shown!(mounted.native_view).is_relay_pressed.should be_true

      {UI::PreviewState::Hover, UI::PreviewState::Focus, UI::PreviewState::None}.each do |state|
        stepped = InteractionStatesSpec.faced_button
        stepped.preview_state = state
        summary = mounted.update(stepped)
        summary.mounted_view_count.should eq(0)
        summary.patched_view_count.should eq(1)
      end
      InteractionStatesSpec.face_clear_counts(mounted.native_view).should eq(counts_before)
      shown = InteractionStatesSpec.shown!(mounted.native_view)
      shown.is_relay_pressed.should be_true
      shown.face.should eq(InteractionStatesSpec::PRESSED)
      InteractionStatesSpec.relay(InteractionStatesSpec::RELAY_MOUSE_UP)
    end

    it "redraws only the face a patch changed" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, InteractionStatesSpec.faced_button)
      resting, hovered, pressed = InteractionStatesSpec.face_clear_counts(mounted.native_view)
      changed = InteractionStatesSpec.faced_button
      changed.pressed_surface_style = UI::SurfaceStyle.new(background_fill_color: InteractionStatesSpec.color(0.9))
      mounted.update(changed).mounted_view_count.should eq(0)
      InteractionStatesSpec.face_clear_counts(mounted.native_view).should eq([resting, hovered, pressed + 1])
      InteractionStatesSpec.face_layer_count(mounted.native_view, InteractionStatesSpec::PRESSED).should eq(1)
    end

    it "keeps a button whose interaction inputs did not change" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, InteractionStatesSpec.faced_button)
      summary = mounted.update(InteractionStatesSpec.faced_button)
      summary.mounted_view_count.should eq(0)
      summary.patched_view_count.should eq(0)
    end

    it "attaches a look in place to a plain stack patched to Lift, and lifts it under hover" do
      plain = UI::VStack.new
      plain << UI::Label.new("Row")
      lifted = UI::VStack.new
      lifted.interaction_feedback = UI::InteractionFeedback::Lift
      lifted << UI::Label.new("Row")
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, plain)
      before = mounted.native_view
      InteractionStatesSpec.shown(before).should be_nil

      summary = mounted.update(lifted)
      summary.mounted_view_count.should eq(0)
      mounted.native_view.should be(before)
      InteractionStatesSpec.simulate(mounted.native_view, hovered: true)
      shown = InteractionStatesSpec.shown!(mounted.native_view)
      shown.offset_down.should eq(-2.0)
      shown.shows_lift_shadow.should be_true
    end

    it "takes the look off a stack whose interaction inputs return to the defaults" do
      lifted = UI::VStack.new
      lifted.interaction_feedback = UI::InteractionFeedback::Lift
      lifted << UI::Label.new("Row")
      plain = UI::VStack.new
      plain << UI::Label.new("Row")
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, lifted)
      mounted.update(plain).mounted_view_count.should eq(0)
      InteractionStatesSpec.shown(mounted.native_view).should be_nil
    end
  end
{% end %}
