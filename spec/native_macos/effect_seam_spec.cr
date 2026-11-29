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

    def self.layer_of(native : UI::NativeView) : Void*
      Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("layer"))
    end

    def self.attached?(layer : Void*, effect_name : String) : Bool
      Effects.apsk_effect_is_attached(layer, effect_name) == 1
    end
  end

  describe "UI::Effect on AppKit" do
    it "attaches a button's effects to the layer behind it, in order" do
      button = UI::Button.new("Save")
        .with_effect(EffectSeamSpec::ProbeEffect.new("first-probe"))
      button.list_of_effects << EffectSeamSpec::ProbeEffect.new("second-probe")
      native = UI::AppKit::Renderer.new.render(button)
      layer = EffectSeamSpec.layer_of(native)
      layer.null?.should be_false
      UI::Effect::LibSwiftKitEffects.apsk_effect_count(layer).should eq(2)
      EffectSeamSpec.attached?(layer, "first-probe").should be_true
      EffectSeamSpec.attached?(layer, "second-probe").should be_true
    end

    it "attaches to containers and leaves their children alone" do
      stack = UI::VStack.new.with_effect(EffectSeamSpec::ProbeEffect.new)
      stack << UI::Label.new("Inbox")
      native = UI::AppKit::Renderer.new.render(stack)
      EffectSeamSpec.attached?(EffectSeamSpec.layer_of(native), "probe").should be_true
      native.children.each do |child|
        child_layer = EffectSeamSpec.layer_of(child)
        UI::Effect::LibSwiftKitEffects.apsk_effect_count(child_layer).should eq(0) unless child_layer.null?
      end
    end

    it "attaches nothing to a view with no effects" do
      native = UI::AppKit::Renderer.new.render(UI::Button.new("Save"))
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
      native = UI::AppKit::Renderer.new.render(UI::Button.new("Save").with_effect(EffectSeamSpec::ProbeEffect.new))
      layer = EffectSeamSpec.layer_of(native)
      UI::Effect::LibSwiftKitEffects.apsk_effect_detach_all(layer)
      UI::Effect::LibSwiftKitEffects.apsk_effect_count(layer).should eq(0)
    end
  end
{% end %}
