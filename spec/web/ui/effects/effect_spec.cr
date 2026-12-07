require "../../spec_helper"
require "../../../../src/ui"

# `UI::Effect`, the effect seam (BUILD_PLAN F2a): the `runs_on` declaration,
# `UI::View#with_effect`, the web attributes the renderer writes, and the
# Android skip. Pure Crystal; the native half is in
# spec/native_macos/effect_seam_spec.cr and the Swift package's EffectsTests.

module EffectSpecSupport
  struct GlowRing < UI::Effect
    runs_on :render_server

    getter ring_width_px : Float64

    def initialize(@ring_width_px : Float64 = 2.0)
    end

    def web_attributes : UI::Effect::WebAttributes
      UI::Effect::WebAttributes.new("glow-ring", [
        UI::Effect::CustomProperty.new("--ap-glow-ring-width", "#{ring_width_px}px"),
      ])
    end

    def attach_native(layer : Void*) : Nil
    end

    def reduced_motion_form : UI::Effect::ReducedMotionForm
      UI::Effect::ReducedMotionForm::Stop
    end

    def linux_fallback : UI::Effect::LinuxFallback
      UI::Effect::LinuxFallback.new(static_look: "a 2 px accent ring", gtk_technique: "a GtkSnapshot rounded border")
    end
  end

  struct ScrollTint < UI::Effect
    runs_on :main_thread

    def web_attributes : UI::Effect::WebAttributes
      UI::Effect::WebAttributes.new("scroll-tint")
    end

    def attach_native(layer : Void*) : Nil
    end

    def reduced_motion_form : UI::Effect::ReducedMotionForm
      UI::Effect::ReducedMotionForm::CrossFade
    end

    def linux_fallback : UI::Effect::LinuxFallback
      UI::Effect::LinuxFallback.new(static_look: "the resting tint", gtk_technique: "an adjustment value-changed handler")
    end
  end

  struct TurningSpinner < UI::Effect
    runs_on :render_server

    def web_attributes : UI::Effect::WebAttributes
      UI::Effect::WebAttributes.new("turning-spinner")
    end

    def attach_native(layer : Void*) : Nil
    end

    def reduced_motion_form : UI::Effect::ReducedMotionForm
      UI::Effect::ReducedMotionForm::Continue
    end

    def linux_fallback : UI::Effect::LinuxFallback
      UI::Effect::LinuxFallback.new(static_look: "the spinner, turning", gtk_technique: "GtkSpinner")
    end
  end

  def self.render_html(view : UI::View) : String
    UI::Web::Renderer.new.render(view)
  end

  # Every view type that renders through a `fallback_view`.
  def self.list_of_fallback_views : Array(UI::View)
    [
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
end

describe UI::Effect do
  describe ".runs_on" do
    it "reads the type's declaration" do
      EffectSpecSupport::GlowRing.runs_on.should eq(UI::Effect::RunsOn::RenderServer)
      EffectSpecSupport::ScrollTint.runs_on.should eq(UI::Effect::RunsOn::MainThread)
    end

    it "is also readable from an instance" do
      EffectSpecSupport::GlowRing.new.runs_on.should eq(UI::Effect::RunsOn::RenderServer)
    end
  end

  describe ".list_of_declarations" do
    it "lists every concrete effect type with where it runs" do
      list_of_declarations = UI::Effect.list_of_declarations
      list_of_declarations.should contain(UI::Effect::Declaration.new("EffectSpecSupport::GlowRing", UI::Effect::RunsOn::RenderServer))
      list_of_declarations.should contain(UI::Effect::Declaration.new("EffectSpecSupport::ScrollTint", UI::Effect::RunsOn::MainThread))
    end
  end

  describe "#==" do
    it "is equal for the same type with the same options" do
      EffectSpecSupport::GlowRing.new(3.0).should eq(EffectSpecSupport::GlowRing.new(3.0))
      EffectSpecSupport::GlowRing.new(3.0).should_not eq(EffectSpecSupport::GlowRing.new(4.0))
    end
  end

  describe "#reduced_motion_form and #linux_fallback" do
    it "return the effect's declared forms" do
      effect = EffectSpecSupport::GlowRing.new
      effect.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::Stop)
      effect.linux_fallback.static_look.should eq("a 2 px accent ring")
    end
  end

  describe "the runs_on declaration" do
    it "fails the build when a concrete effect type leaves it out" do
      snippet = <<-CR
        require "../../src/ui"
        struct ForgetfulEffect < UI::Effect
          def web_attributes : UI::Effect::WebAttributes
            UI::Effect::WebAttributes.new("forgetful")
          end
          def attach_native(layer : Void*) : Nil
          end
          def reduced_motion_form : UI::Effect::ReducedMotionForm
            UI::Effect::ReducedMotionForm::Stop
          end
          def linux_fallback : UI::Effect::LinuxFallback
            UI::Effect::LinuxFallback.new(static_look: "", gtk_technique: "")
          end
        end
      CR
      status, output = Phase04CompileCheck.run(snippet)
      status.success?.should be_false
      output.should contain("ForgetfulEffect must declare where it runs")
    end

    it "fails the build on a place other than the two it names" do
      snippet = <<-CR
        require "../../src/ui"
        struct GpuEffect < UI::Effect
          runs_on :gpu
        end
      CR
      status, output = Phase04CompileCheck.run(snippet)
      status.success?.should be_false
      output.should contain("runs_on takes :render_server or :main_thread, not :gpu")
    end
  end
end

describe UI::Effect::CustomProperty do
  it "writes one declaration" do
    UI::Effect::CustomProperty.new("--ap-glow-ring-width", "2.0px").to_css.should eq("--ap-glow-ring-width: 2.0px")
  end

  it "accepts the values effects use" do
    ["120ms", "var(--ap-motion-ease-out)", "oklch(0.7 0.12 250 / 50%)", "cubic-bezier(0.25, 0.1, 0.25, 1)", "#1d4ed8", "calc(100% - 4px)"].each do |css_value|
      UI::Effect::CustomProperty.new("--ap-sample", css_value).css_value.should eq(css_value)
    end
  end

  it "refuses a name outside the --ap- namespace" do
    expect_raises(UI::Effect::InvalidWebAttributeError, /--ap-name-in-kebab-case/) do
      UI::Effect::CustomProperty.new("color", "red")
    end
  end

  it "refuses a value that could close the declaration or the attribute" do
    ["red; background: url(x)", "red\" onclick=\"x", "red}", "<b>"].each do |css_value|
      expect_raises(UI::Effect::InvalidWebAttributeError) do
        UI::Effect::CustomProperty.new("--ap-sample", css_value)
      end
    end
  end
end

describe UI::Effect::WebAttributes do
  it "refuses a name that is not kebab-case" do
    expect_raises(UI::Effect::InvalidWebAttributeError, /kebab-case/) do
      UI::Effect::WebAttributes.new("Glow Ring")
    end
  end
end

describe "UI::View#with_effect" do
  it "starts every view with no effects" do
    button = UI::Button.new("Save")
    button.has_effects?.should be_false
    button.list_of_effects.should be_empty
  end

  it "yields each effect in order" do
    button = UI::Button.new("Save").with_effect(EffectSpecSupport::GlowRing.new).with_effect(EffectSpecSupport::ScrollTint.new)
    list_of_yielded_types = [] of String
    button.each_effect { |effect| list_of_yielded_types << effect.class.name }
    list_of_yielded_types.should eq(["EffectSpecSupport::GlowRing", "EffectSpecSupport::ScrollTint"])
    button.has_effects?.should be_true
  end

  it "hands out a copy, so the one-per-type rule holds" do
    button = UI::Button.new("Save").with_effect(EffectSpecSupport::GlowRing.new)
    button.list_of_effects << EffectSpecSupport::GlowRing.new(9.0)
    button.list_of_effects.should eq([EffectSpecSupport::GlowRing.new] of UI::Effect)
  end

  it "adds effects in order and returns the view" do
    button = UI::Button.new("Save")
    button.with_effect(EffectSpecSupport::GlowRing.new).with_effect(EffectSpecSupport::ScrollTint.new).should be(button)
    button.list_of_effects.map(&.class).should eq([EffectSpecSupport::GlowRing, EffectSpecSupport::ScrollTint])
  end

  it "replaces an effect of the same type in its place" do
    button = UI::Button.new("Save")
      .with_effect(EffectSpecSupport::GlowRing.new(2.0))
      .with_effect(EffectSpecSupport::ScrollTint.new)
      .with_effect(EffectSpecSupport::GlowRing.new(5.0))
    button.list_of_effects.should eq([EffectSpecSupport::GlowRing.new(5.0), EffectSpecSupport::ScrollTint.new] of UI::Effect)
  end
end

describe "UI::View#native_inputs_match? with effects" do
  it "matches views with equal effects" do
    first = UI::Label.new("Inbox").with_effect(EffectSpecSupport::GlowRing.new(2.0))
    second = UI::Label.new("Inbox").with_effect(EffectSpecSupport::GlowRing.new(2.0))
    first.native_inputs_match?(second).should be_true
  end

  it "differs when an effect's options or presence differ" do
    with_ring = UI::Label.new("Inbox").with_effect(EffectSpecSupport::GlowRing.new(2.0))
    UI::Label.new("Inbox").with_effect(EffectSpecSupport::GlowRing.new(3.0)).native_inputs_match?(with_ring).should be_false
    UI::Label.new("Inbox").native_inputs_match?(with_ring).should be_false
  end
end

describe UI::Effect::WebHost do
  it "writes nothing for a view with no effects" do
    html = EffectSpecSupport.render_html(UI::Button.new("Save"))
    html.should_not contain("data-ap-effect")
  end

  it "writes every effect name and custom property on the element" do
    button = UI::Button.new("Save")
      .with_effect(EffectSpecSupport::GlowRing.new(3.0))
      .with_effect(EffectSpecSupport::ScrollTint.new)
    html = EffectSpecSupport.render_html(button)
    html.should contain(%(data-ap-effect="glow-ring scroll-tint"))
    html.should contain("--ap-glow-ring-width: 3.0px")
  end

  it "keeps names the element already carries and writes each name once" do
    element = Components::Elements::Div.new
    element.set_attribute("data-ap-effect", "glow-ring host-owned")
    view = UI::Label.new("Inbox").with_effect(EffectSpecSupport::GlowRing.new)
    UI::Effect::WebHost.apply_effects(element, view)
    element["data-ap-effect"].should eq("glow-ring host-owned")
  end

  it "reaches every view that renders through a fallback view" do
    EffectSpecSupport.list_of_fallback_views.each do |view|
      html = EffectSpecSupport.render_html(view.with_effect(EffectSpecSupport::GlowRing.new))
      fail "#{view.class} wrote no data-ap-effect" unless html.includes?(%(data-ap-effect="glow-ring"))
      html.scan(%(data-ap-effect=")).size.should eq(1)
    end
  end

  it "marks an element whose effects all keep running under Reduce Motion" do
    spinner = UI::Label.new("Saving").with_effect(EffectSpecSupport::TurningSpinner.new)
    EffectSpecSupport.render_html(spinner).should contain(%(data-ap-reduced-motion="continue"))
  end

  it "leaves the mark off when any effect stops or cross-fades under Reduce Motion" do
    mixed = UI::Label.new("Saving")
      .with_effect(EffectSpecSupport::TurningSpinner.new)
      .with_effect(EffectSpecSupport::GlowRing.new)
    EffectSpecSupport.render_html(mixed).should_not contain("data-ap-reduced-motion")
    tinted = UI::VStack.new.with_effect(EffectSpecSupport::ScrollTint.new)
    EffectSpecSupport.render_html(tinted).should_not contain("data-ap-reduced-motion")
  end

  it "leaves the mark off for an effect with no motion, such as the state cursor" do
    button = UI::Button.new("Go").with_effect(UI::Effects::StateCursor.new)
    UI::Effects::StateCursor.new.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::Unchanged)
    EffectSpecSupport.render_html(button).should_not contain("data-ap-reduced-motion")
  end

  it "keeps the mark when an effect with no motion joins a running one, in either order" do
    {
      UI::Label.new("Saving").with_effect(UI::Effects::StateCursor.new).with_effect(EffectSpecSupport::TurningSpinner.new),
      UI::Label.new("Saving").with_effect(EffectSpecSupport::TurningSpinner.new).with_effect(UI::Effects::StateCursor.new),
    }.each do |label|
      html = EffectSpecSupport.render_html(label)
      html.should contain(%(data-ap-reduced-motion="continue"))
      html.should contain("state-cursor")
    end
  end

  it "reaches containers as well as controls" do
    stack = UI::VStack.new.with_effect(EffectSpecSupport::ScrollTint.new)
    stack << UI::Label.new("Inbox")
    EffectSpecSupport.render_html(stack).should contain(%(data-ap-effect="scroll-tint"))
  end
end

describe UI::Effect::UnsupportedHost do
  it "leaves a view in its static look on a renderer with no effect support" do
    view = UI::Label.new("Inbox").with_effect(EffectSpecSupport::GlowRing.new)
    UI::Effect::UnsupportedHost.skip_effects(view, platform_name: "Android")
    UI::Effect::UnsupportedHost.skip_effects(UI::Label.new("Plain"), platform_name: "Android")
    view.list_of_effects.size.should eq(1)
  end
end

describe UI::Effect::NativeHost do
  it "costs nothing for a view with no effects on a web build" do
    UI::Effect::NativeHost.apply_effects(Pointer(Void).null, UI::Label.new("Inbox"))
  end
end
