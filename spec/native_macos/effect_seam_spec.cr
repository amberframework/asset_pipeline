require "spec"
require "../../src/ui"

# The effect seam end to end on macOS (BUILD_PLAN F2a): a Crystal effect
# type, defined outside the renderer, reaches its own Swift entry point
# through the real AppKit renderer. That is the path a premium effect takes.
{% if flag?(:macos) %}
  module EffectSeamSpec
    alias Bridge = UI::AppKit::LibObjCBridge
    alias Effects = UI::Effect::LibSwiftKitEffects

    # Attaches the SwiftKit probe effect, which draws nothing, under its own
    # name, as a premium effect would call its own entry point.
    struct ProbeEffect < UI::Effect
      runs_on :render_server

      getter effect_name : String

      def initialize(@effect_name : String = "probe")
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new(effect_name)
      end

      def attach_native(layer : Void*) : Nil
        Effects.apsk_effect_probe_attach(layer, effect_name)
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::Stop
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(static_look: "unchanged", gtk_technique: "none")
      end
    end

    # A second probe type, so one view can carry two effects.
    struct SecondProbeEffect < UI::Effect
      runs_on :render_server

      getter effect_name : String

      def initialize(@effect_name : String)
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new(effect_name)
      end

      def attach_native(layer : Void*) : Nil
        Effects.apsk_effect_probe_attach(layer, effect_name)
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::Stop
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(static_look: "unchanged", gtk_technique: "none")
      end
    end

    # Every view type that renders through a `fallback_view`, plus one view
    # of each other visit shape (leaf, SwiftUI-hosted, container, detached).
    def self.list_of_visit_shapes : Array(UI::View)
      [
        UI::Label.new("Inbox"),
        UI::Toggle.new("Wi-Fi"),
        UI::TextField.new,
        UI::ScrollView.new(UI::Label.new("Body")),
        UI::Card.new(UI::Label.new("Body")),
        UI::Tooltip.new("Tip").tap { |tooltip| tooltip.content = UI::Label.new("Body") },
        UI::OutlineView.new,
        UI::ColumnView.new,
        UI::TokenField.new(placeholder: "Add a tag"),
        UI::ImageWell.new(label: "Avatar"),
        UI::Panel.new("Inspector", UI::Label.new("Body")),
        UI::Gauge.new(value: 40.0),
        UI::ActivityRing.new(value: 40.0),
        UI::ActivityRings.new(move: 0.5, exercise: 0.3, stand: 0.8),
      ] of UI::View
    end

    def self.layer_of(native : UI::NativeView) : Void*
      Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("layer"))
    end

    def self.attached?(layer : Void*, effect_name : String) : Bool
      return false if layer.null?
      Effects.apsk_effect_is_attached(layer, effect_name) == 1
    end
  end

  describe "UI::Effect on AppKit" do
    it "attaches a button's effects to the layer behind it, in order" do
      button = UI::Button.new("Save")
        .with_effect(EffectSeamSpec::ProbeEffect.new("first-probe"))
        .with_effect(EffectSeamSpec::SecondProbeEffect.new("second-probe"))
      native = UI::AppKit::Renderer.new.full_remount(button)
      layer = EffectSeamSpec.layer_of(native)
      layer.null?.should be_false
      UI::Effect::LibSwiftKitEffects.apsk_effect_count(layer).should eq(2)
      EffectSeamSpec.attached?(layer, "first-probe").should be_true
      EffectSeamSpec.attached?(layer, "second-probe").should be_true
    end

    it "attaches to containers and leaves their children alone" do
      stack = UI::VStack.new.with_effect(EffectSeamSpec::ProbeEffect.new)
      stack << UI::Label.new("Inbox")
      native = UI::AppKit::Renderer.new.full_remount(stack)
      EffectSeamSpec.attached?(EffectSeamSpec.layer_of(native), "probe").should be_true
      native.children.each do |child|
        child_layer = EffectSeamSpec.layer_of(child)
        UI::Effect::LibSwiftKitEffects.apsk_effect_count(child_layer).should eq(0) unless child_layer.null?
      end
    end

    it "attaches each visit shape's effect to its own native view, at the top level and in a stack" do
      EffectSeamSpec.list_of_visit_shapes.each do |view|
        view.with_effect(EffectSeamSpec::ProbeEffect.new)
        top_level = UI::AppKit::Renderer.new.full_remount(view)
        fail "#{view.class} at the top level has no effect" unless EffectSeamSpec.attached?(EffectSeamSpec.layer_of(top_level), "probe")
        UI::Effect::LibSwiftKitEffects.apsk_effect_count(EffectSeamSpec.layer_of(top_level)).should eq(1)

        stack = UI::VStack.new
        stack << UI::Label.new("Before")
        stack << view
        in_stack = UI::AppKit::Renderer.new.full_remount(stack)
        fail "#{view.class} in a stack has no effect" unless EffectSeamSpec.attached?(EffectSeamSpec.layer_of(in_stack.children.last), "probe")
        EffectSeamSpec.attached?(EffectSeamSpec.layer_of(in_stack.children.first), "probe").should be_false
        EffectSeamSpec.attached?(EffectSeamSpec.layer_of(in_stack), "probe").should be_false
      end
    end

    it "attaches nothing to a view with no effects" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Button.new("Save"))
      layer = EffectSeamSpec.layer_of(native)
      UI::Effect::LibSwiftKitEffects.apsk_effect_count(layer).should eq(0) unless layer.null?
    end

    it "keeps a patched control's effects, and mounts a control again when its effects change" do
      build = ->(title : String, effect_name : String) {
        root = UI::VStack.new
        root << UI::Button.new(title).with_effect(EffectSeamSpec::ProbeEffect.new(effect_name))
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("Save", "probe"))
      button_before = mounted.native_view.children[0]

      mounted.update(build.call("Save all", "probe"))
      mounted.native_view.children[0].should be(button_before)
      EffectSeamSpec.attached?(EffectSeamSpec.layer_of(button_before), "probe").should be_true

      summary = mounted.update(build.call("Save all", "other-probe"))
      summary.mounted_view_count.should eq(1)
      button_after = mounted.native_view.children[0]
      button_after.should_not be(button_before)
      EffectSeamSpec.attached?(EffectSeamSpec.layer_of(button_after), "other-probe").should be_true
    end

    it "detaches every effect through the shared entry point" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Button.new("Save").with_effect(EffectSeamSpec::ProbeEffect.new))
      layer = EffectSeamSpec.layer_of(native)
      UI::Effect::LibSwiftKitEffects.apsk_effect_detach_all(layer)
      UI::Effect::LibSwiftKitEffects.apsk_effect_count(layer).should eq(0)
    end
  end
{% end %}
