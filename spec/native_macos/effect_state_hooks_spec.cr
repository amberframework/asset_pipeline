require "spec"
require "../../src/ui"
require "./latency/effect_row_registry"

# Effect seam F2b on macOS: the control a view renders as sends its state to
# the effects attached to it (SwiftKit StateCarriers.swift and
# Effects/APSKEffectControlState.swift), through the real AppKit renderer;
# and the tap-latency lane's effect rows register as the build plan names
# them (latency/effect_row_registry.cr).
{% if flag?(:macos) %}
  module EffectStateHooksSpec
    # The SwiftKit probe effect: draws nothing, receives every state.
    struct ProbeEffect < UI::Effect
      runs_on :render_server

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new("state-hook-probe")
      end

      def attach_native(layer : Void*) : Nil
        UI::Effect::LibSwiftKitEffects.apsk_effect_probe_attach(layer, "state-hook-probe")
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::Stop
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(static_look: "unchanged", gtk_technique: "none")
      end
    end
  end

  describe "UI::Effect control states (F2b)" do
    it "keeps the SwiftKit raw values" do
      UI::Effect::ControlState::Rest.value.should eq(0)
      UI::Effect::ControlState::Pressed.value.should eq(2)
      UI::Effect::ControlState::Busy.value.should eq(6)
      UI::Effect::ControlState::Revert.value.should eq(9)
    end

    it "starts an effect on a disabled button disabled" do
      button = UI::Button.new("Save") { }
      button.disabled = true
      button.with_effect(EffectStateHooksSpec::ProbeEffect.new)
      native = UI::AppKit::Renderer.new.render(button)
      UI::Effect::NativeHost.delivered_state(native).should eq(UI::Effect::ControlState::Disabled)
    end

    it "sends the button's disabled changes to its effects" do
      button = UI::Button.new("Save") { }
      button.with_effect(EffectStateHooksSpec::ProbeEffect.new)
      native = UI::AppKit::Renderer.new.render(button)
      UI::Effect::NativeHost.delivered_state(native).should eq(UI::Effect::ControlState::Rest)
      button.disabled = true
      UI::Effect::NativeHost.delivered_state(native).should eq(UI::Effect::ControlState::Disabled)
      button.disabled = false
      UI::Effect::NativeHost.delivered_state(native).should eq(UI::Effect::ControlState::Rest)
    end

    it "lets the app send a state the control does not report" do
      label = UI::Label.new("Syncing")
      label.with_effect(EffectStateHooksSpec::ProbeEffect.new)
      native = UI::AppKit::Renderer.new.render(label)
      UI::Effect::NativeHost.send_state(native, UI::Effect::ControlState::Busy)
      UI::Effect::NativeHost.delivered_state(native).should eq(UI::Effect::ControlState::Busy)
    end

    it "reads Rest for a view with no effects" do
      native = UI::AppKit::Renderer.new.render(UI::Label.new("Plain"))
      UI::Effect::NativeHost.delivered_state(native).should eq(UI::Effect::ControlState::Rest)
    end
  end

  describe TapLatencyProbe::EffectRow do
    it "names its row effect_<NN>_<slug> and finds the row it is built on" do
      row = TapLatencyProbe::EffectRow.new(1, "rotating_glow_border", :button, :loop, :busy, false, false,
        effect_builder: -> { EffectStateHooksSpec::ProbeEffect.new.as(UI::Effect) })
      row.row_name.should eq("effect_01_rotating_glow_border")
      row.base_row_name.should eq("slow")
      row.to_listing.scenario.should eq("slow")
    end

    it "puts its effect only on the views it names" do
      row = TapLatencyProbe::EffectRow.new(1, "glow", :button, :loop, :press, false, false,
        effect_builder: -> { EffectStateHooksSpec::ProbeEffect.new.as(UI::Effect) })
      button = UI::Button.new("Edit") { }
      label = UI::Label.new("Row")
      row.apply_effect(button)
      row.apply_effect(label)
      button.has_effects?.should be_true
      label.has_effects?.should be_false
    end

    it "refuses a slug that is not snake_case and a revert row off a toggle" do
      expect_raises(ArgumentError, /snake_case/) do
        TapLatencyProbe::EffectRow.new(1, "Glow-Border", :button, :loop, :press, false, false)
      end
      expect_raises(ArgumentError, /on: :toggle/) do
        TapLatencyProbe::EffectRow.new(51, "drawn_check", :button, :state, :revert, false, false)
      end
    end

    it "refuses hover off the tapped control and lists on a scenario with no 120-row screen" do
      expect_raises(ArgumentError, /hover is measured on the control the probe taps/) do
        TapLatencyProbe::EffectRow.new(2, "clip_reveal", :label, :state, :press, false, true)
      end
      expect_raises(ArgumentError, /120-row screen/) do
        TapLatencyProbe::EffectRow.new(1, "glow", :button, :loop, :busy, true, false)
      end
      TapLatencyProbe::EffectRow.new(2, "clip_reveal", :button, :state, :press, false, true).on_tapped_control?.should be_true
    end

    it "lists its row for the lane runner as JSON" do
      row = TapLatencyProbe::EffectRow.new(18, "skeleton", :added_view, :loop, :press, true, false,
        view_builder: -> { UI::Label.new("placeholder").as(UI::View) })
      listing = JSON.parse(row.to_listing.to_json)
      listing["row_name"].should eq("effect_18_skeleton")
      listing["target"].should eq("added_view")
      listing["used_in_lists"].should eq(true)
      row.added_view.should be_a(UI::Label)
    end
  end
{% end %}
