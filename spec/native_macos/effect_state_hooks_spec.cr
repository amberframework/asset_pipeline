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
      listing["taps_added_view"].should eq(false)
    end

    it "makes an added view the tapped control, clicked at two points in turn" do
      row = TapLatencyProbe::EffectRow.new(17, "connected_buttons", :added_view, :state, :press, false, false,
        view_builder: -> { UI::Label.new("segments").as(UI::View) }, taps_added_view: true, click_fractions: {0.17, 0.83})
      row.taps_added_view?.should be_true
      row.click_fractions.should eq({0.17, 0.83})
      JSON.parse(row.to_listing.to_json)["taps_added_view"].should eq(true)
      expect_raises(ArgumentError, /click fractions/) do
        TapLatencyProbe::EffectRow.new(17, "connected_buttons", :added_view, :state, :press, false, false,
          view_builder: -> { UI::Label.new("segments").as(UI::View) }, taps_added_view: true, click_fractions: {0.17, 1.5})
      end
      expect_raises(ArgumentError, /only an added view/) do
        TapLatencyProbe::EffectRow.new(16, "split_button", :button, :state, :press, false, false, taps_added_view: true)
      end
    end

    it "reports a tapped added view's callback to the probe's tap handler" do
      taps = 0
      TapLatencyProbe::EffectRows.on_tap { taps += 1 }
      TapLatencyProbe::EffectRows.record_tap
      TapLatencyProbe::EffectRows.record_tap
      taps.should eq(2)
    end

    it "gives every toggle a switch style, reading no effect states on the tapped switch" do
      row = TapLatencyProbe::EffectRow.new(47, "expressive_switch_revert", :toggle, :state, :revert, false, false,
        toggle_style: UI::ToggleStyle::Expressive)
      toggle = UI::Toggle.new("Sync", false)
      row.apply_effect(toggle)
      toggle.style.should eq(UI::ToggleStyle::Expressive)
      row.on_tapped_control?.should be_false
      row.base_row_name.should eq("toggle_failure")
    end

    it "runs an added view on the press or patch scenario only" do
      patch_row = TapLatencyProbe::EffectRow.new(78, "stepper_roll", :added_view, :state, :patch, false, false,
        view_builder: -> { UI::Stepper.new(0.0, 99.0, 3.0).as(UI::View) })
      patch_row.base_row_name.should eq("rerender")
      patch_row.to_listing.scenario.should eq("rerender")
      patch_row.on_tapped_control?.should be_false
      expect_raises(ArgumentError, /an added view runs on the press or patch scenario only/) do
        TapLatencyProbe::EffectRow.new(78, "stepper_roll", :added_view, :state, :busy, false, false)
      end
      expect_raises(ArgumentError, /an added view runs on the press or patch scenario only/) do
        TapLatencyProbe::EffectRows.add_view(97, "spec_only_view", motion: :state, scenario: :failure) { UI::Label.new("x").as(UI::View) }
      end
      TapLatencyProbe::EffectRows.find("effect_97_spec_only_view").should be_nil
    end

    it "refuses add_style on an added view, naming add_view" do
      expect_raises(ArgumentError, /use add_view/) do
        TapLatencyProbe::EffectRows.add_style(98, "spec_only_style", on: :added_view, motion: :state) { |_view| }
      end
      TapLatencyProbe::EffectRows.find("effect_98_spec_only_style").should be_nil
    end

    it "styles the views it names and adds no effect" do
      row = TapLatencyProbe::EffectRow.new(51, "drawn_check_mark", :toggle, :state, :revert, false, false,
        style_builder: ->(view : UI::View) { view.style = UI::ToggleStyle::Checkbox if view.is_a?(UI::Toggle); nil })
      toggle = UI::Toggle.new("Sync", false)
      button = UI::Button.new("Edit") { }
      row.apply_effect(toggle)
      row.apply_effect(button)
      toggle.style.should eq(UI::ToggleStyle::Checkbox)
      toggle.has_effects?.should be_false
      button.has_effects?.should be_false
    end

    it "applies the style before the effect when a row has both" do
      list_of_steps = [] of String
      row = TapLatencyProbe::EffectRow.new(51, "drawn_check_mark", :toggle, :state, :revert, false, false,
        effect_builder: -> { list_of_steps << "effect"; EffectStateHooksSpec::ProbeEffect.new.as(UI::Effect) },
        style_builder: ->(_view : UI::View) { list_of_steps << "style"; nil })
      toggle = UI::Toggle.new("Sync", false)
      row.apply_effect(toggle)
      list_of_steps.should eq(["style", "effect"])
      toggle.has_effects?.should be_true
    end

    it "tells a style row, which carries no effect, from an effect row" do
      style_row = TapLatencyProbe::EffectRow.new(51, "drawn_check_mark", :toggle, :state, :revert, false, false,
        style_builder: ->(_view : UI::View) { nil })
      effect_row = TapLatencyProbe::EffectRow.new(1, "glow", :button, :loop, :press, false, false,
        effect_builder: -> { EffectStateHooksSpec::ProbeEffect.new.as(UI::Effect) })
      both_row = TapLatencyProbe::EffectRow.new(52, "drawn_check_glow", :toggle, :state, :revert, false, false,
        effect_builder: -> { EffectStateHooksSpec::ProbeEffect.new.as(UI::Effect) },
        style_builder: ->(_view : UI::View) { nil })
      style_row.styles_without_an_effect?.should be_true
      style_row.on_tapped_control?.should be_true
      effect_row.styles_without_an_effect?.should be_false
      both_row.styles_without_an_effect?.should be_false
    end
  end
{% end %}
