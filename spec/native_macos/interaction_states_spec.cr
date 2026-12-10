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
    # focus ring, lift shadow.
    record Shown, phase : Int32, face : Int32, offset_down : Float64, tint_alpha : Float64,
      shows_edge : Bool, shows_focus_ring : Bool, shows_lift_shadow : Bool

    def self.layer(native : UI::NativeView) : Void*
      Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("layer"))
    end

    def self.shown(native : UI::NativeView) : Shown?
      values = StaticArray(Float64, 7).new(0.0)
      return nil if Surface.apsk_surface_interaction_probe(layer(native), values.to_unsafe) == 0
      Shown.new(values[0].to_i, values[1].to_i, values[2], values[3], values[4] == 1.0, values[5] == 1.0, values[6] == 1.0)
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
      UI::AppKit::Renderer.new.render(view)
    end
  end

  describe UI::AppKit::Renderer, "interaction looks" do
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
    it "draws into the last face (pressed) and refuses a face one past it" do
      native = InteractionStatesSpec.render(UI::VStack.new)
      layer = InteractionStatesSpec.layer(native)
      color = UI::AppKit::LibObjCBridge.objc_send(
        UI::AppKit::LibObjCBridge.objc_send(UI::AppKit::LibObjCBridge.objc_getClass("NSColor"), UI::AppKit::LibObjCBridge.sel_registerName("redColor")),
        UI::AppKit::LibObjCBridge.sel_registerName("CGColor"))
      InteractionStatesSpec::Surface.apsk_surface_face_set_fill(layer, 2, color)
      InteractionStatesSpec::Surface.apsk_surface_face_set_fill(layer, 3, color)
      InteractionStatesSpec::Surface.apsk_surface_face_set_fill(layer, -1, color)
      InteractionStatesSpec::Surface.apsk_surface_face_drawn_layer_count(layer, 2).should eq(1)
      InteractionStatesSpec::Surface.apsk_surface_face_drawn_layer_count(layer, 3).should eq(0)
      InteractionStatesSpec::Surface.apsk_surface_face_drawn_layer_count(layer, -1).should eq(0)
      InteractionStatesSpec::Surface.apsk_surface_face_drawn_layer_count(layer, 0).should eq(0)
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

  describe UI::MountedScreen, "interaction looks" do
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

    it "keeps a button whose interaction inputs did not change" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, InteractionStatesSpec.faced_button)
      summary = mounted.update(InteractionStatesSpec.faced_button)
      summary.mounted_view_count.should eq(0)
      summary.patched_view_count.should eq(0)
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
