require "spec"
require "../../../src/ui"

# Control looks: a form section's folder tab (`UI::TabShape`), a toggle's
# drawn appearance (`UI::ToggleAppearance`) and the color swatch picker
# (`UI::ColorSwatch`, `UI::ColorSwatchPicker`). The inputs, the plain views a
# native renderer mounts for a tabbed form, the native overrides, and what
# the web renderer emits; the AppKit side is in
# spec/native_macos/control_looks_spec.cr.

# Records the strings the populator sends, by setter.
private class ControlLooksSender < UI::Native::Populator::Sender
  getter strings = {} of Symbol => String

  def set_color(target : String, setter : Symbol, color : UI::Color?)
  end

  def set_number(target : String, setter : Symbol, value : Float64?)
  end

  def set_bool(target : String, setter : Symbol, value : Bool?)
  end

  def set_string(target : String, setter : Symbol, value : String?)
    strings[setter] = value if value
  end
end

private def control_looks_palette(count : Int32) : Array(UI::ColorSwatch)
  Array.new(count) do |index|
    UI::ColorSwatch.new(color_name: "Color #{index}", swatch_color: UI::Color.new(r: index / 10.0, g: 0.5, b: 0.25))
  end
end

private def control_looks_tabbed_form(tab_shape : UI::TabShape, field_count : Int32 = 2) : UI::Form
  form = UI::Form.new
  section = form.add_section("Storage", "Kept on this Mac",
    tab_shape: tab_shape,
    tab_icon: "folder",
    panel_style: UI::SurfaceStyle.new(background_fill_color: UI::ColorRole::SurfacePanel),
    tab_style: UI::SurfaceStyle.new(background_fill_color: UI::ColorRole::SurfaceElevated))
  field_count.times { |index| section.fields << UI::Form::Field.new(label: "Row #{index}", content: UI::Label.new("Value #{index}")) }
  form
end

describe UI::Form do
  it "keeps a section's tab inputs" do
    form = UI::Form.new
    panel = UI::SurfaceStyle.new(background_fill_color: UI::ColorRole::SurfacePanel)
    section = form.add_section("Storage", tab_shape: UI::TabShape::Angled, tab_icon: "folder", panel_style: panel)
    section.tab_shape.should eq(UI::TabShape::Angled)
    section.tab_icon.should eq("folder")
    section.panel_style.should eq(panel)
    section.tab_style.should eq(UI::SurfaceStyle.new)
  end

  it "has tabbed sections only once a section has a tab shape" do
    form = UI::Form.new
    form.has_tabbed_sections?.should be_false
    form.add_section("Plain")
    form.has_tabbed_sections?.should be_false
    form.add_section("Tabbed", tab_shape: UI::TabShape::Flush)
    form.has_tabbed_sections?.should be_true
  end

  it "builds an angled section as a tab over a panel with a divider between rows" do
    column = control_looks_tabbed_form(UI::TabShape::Angled).tabbed_sections_view
    column.children.size.should eq(1)
    section = column.children[0].as(UI::VStack)
    tab = section.children[0].as(UI::Form::SectionTab)
    tab.tab_shape.should eq(UI::TabShape::Angled)
    tab.children[0].as(UI::Image).source.should eq("folder")
    tab.children[1].as(UI::Label).text.should eq("Storage")
    tab.background_fill_color.should eq(UI::ColorRole::SurfaceElevated)
    tab.padding.trailing.should eq(UI::Form::ANGLED_TAB_TRAILING_PADDING_PT)
    panel = section.children[1].as(UI::VStack)
    panel.background_fill_color.should eq(UI::ColorRole::SurfacePanel)
    panel.children.map(&.class).should eq([UI::HStack, UI::Divider, UI::HStack])
    section.children[2].as(UI::Label).text.should eq("Kept on this Mac")
  end

  it "builds its column once and again after a section is added" do
    form = control_looks_tabbed_form(UI::TabShape::Angled)
    first = form.tabbed_sections_view
    form.tabbed_sections_view.should be(first)
    form.add_section("Cleanup", tab_shape: UI::TabShape::Rounded)
    rebuilt = form.tabbed_sections_view
    rebuilt.should_not be(first)
    rebuilt.children.size.should eq(2)
  end

  it "puts a flush tab inside its panel, with no tab surface" do
    section = control_looks_tabbed_form(UI::TabShape::Flush).tabbed_sections_view.children[0].as(UI::VStack)
    panel = section.children[0].as(UI::VStack)
    tab = panel.children[0].as(UI::Form::SectionTab)
    tab.tab_shape.should eq(UI::TabShape::Flush)
    tab.has_surface_style?.should be_false
  end

  it "builds one row with no divider, and no row at all for an empty section" do
    one_row = control_looks_tabbed_form(UI::TabShape::Rounded, field_count: 1).tabbed_sections_view
    one_row.children[0].as(UI::VStack).children[1].as(UI::VStack).children.map(&.class).should eq([UI::HStack])
    no_rows = control_looks_tabbed_form(UI::TabShape::Rounded, field_count: 0).tabbed_sections_view
    no_rows.children[0].as(UI::VStack).children[1].as(UI::VStack).children.should be_empty
  end

  it "keeps an untabbed section in a tabbed form plain: a header label, no panel surface" do
    form = control_looks_tabbed_form(UI::TabShape::Notched)
    form.add_section("Plain").fields << UI::Form::Field.new(label: "Row", content: UI::Label.new("Value"))
    plain = form.tabbed_sections_view.children[1].as(UI::VStack)
    plain.children[0].as(UI::Label).text.should eq("Plain")
    plain.children[1].has_surface_style?.should be_false
  end

  it "draws a tabbed section on the web as a panel with a cut tab" do
    html = UI::Web::Renderer.new.render(control_looks_tabbed_form(UI::TabShape::Angled))
    html.should contain(%(data-component="tabbed-panel"))
    html.should contain(%(data-ap-tab-shape="angled"))
    html.should contain(%(data-ap-tab-icon="folder"))
    html.should contain("clip-path: polygon(0 0, calc(100% - 16px) 0, 100% 100%, 0 100%)")
    html.should contain("background-color: var(--ap-color-surface-panel)")
    html.should contain("background-color: var(--ap-color-surface-elevated)")
  end

  it "draws a flush tab on the web as a full-width header over a hairline" do
    html = UI::Web::Renderer.new.render(control_looks_tabbed_form(UI::TabShape::Flush))
    html.should contain(%(data-ap-tab-shape="flush"))
    html.should contain("width: 100%; padding: 5px 0 8px; border-bottom: 1px solid var(--ap-color-border-subtle)")
  end

  it "draws a rounded tab with rounded top corners and a notched tab with cut corners" do
    UI::Web::Renderer.new.render(control_looks_tabbed_form(UI::TabShape::Rounded)).should contain("border-radius: 7px 7px 0 0")
    notched = UI::Web::Renderer.new.render(control_looks_tabbed_form(UI::TabShape::Notched))
    notched.should contain("clip-path: polygon(6px 0, calc(100% - 6px) 0")
  end

  it "casts a cut tab's drop shadow from a filter wrapper, and a rounded tab's as a box shadow" do
    shadow = UI::DropShadow.new(UI::Color.new(r: 0.0, g: 0.0, b: 0.0, a: 0.5), offset_y: 2.0, blur_radius: 4.0)
    {UI::TabShape::Angled, UI::TabShape::Rounded}.each do |tab_shape|
      form = UI::Form.new
      form.add_section("Storage", tab_shape: tab_shape, tab_style: UI::SurfaceStyle.new(
        background_fill_color: UI::ColorRole::SurfaceElevated, list_of_drop_shadows: [shadow]))
      html = UI::Web::Renderer.new.render(form)
      if tab_shape.angled?
        html.should contain(%(data-ap-tab-shadow="true"))
        html.should contain("filter: drop-shadow(0px 2px 2px rgba(0, 0, 0, 0.5))")
        html.should_not contain("box-shadow: 0px 2px 4px")
      else
        html.should_not contain("data-ap-tab-shadow")
        html.should contain("box-shadow: 0px 2px 4px rgba(0, 0, 0, 0.5)")
      end
    end
  end

  it "leaves an untabbed section's web output as it was" do
    form = UI::Form.new
    form.add_section("Plain")
    html = UI::Web::Renderer.new.render(form)
    html.should_not contain("data-ap-tab-shape")
    html.should contain("text-transform: uppercase")
  end
end

describe UI::Toggle do
  it "keeps the native look by default" do
    toggle = UI::Toggle.new("Sync", true)
    toggle.appearance.should eq(UI::ToggleAppearance::Native)
    html = UI::Web::Renderer.new.render(toggle)
    html.should_not contain("data-ap-toggle-appearance")
  end

  it "draws a pill on the web with its colors as custom properties" do
    toggle = UI::Toggle.new("", true)
    toggle.accessibility_label = "Sync"
    toggle.appearance = UI::ToggleAppearance::Pill
    toggle.on_color = UI::Color.new(r: 0.0, g: 1.0, b: 0.0)
    html = UI::Web::Renderer.new.render(toggle)
    html.should contain(%(data-ap-toggle-appearance="pill"))
    html.should contain(%(role="switch"))
    html.should contain(%(checked="checked"))
    html.should_not contain("aria-checked")
    html.should contain(%(aria-label="Sync"))
    html.should contain("--ap-toggle-on: rgba(0, 255, 0, 1.0)")
    # A color left unset falls back to the theme.
    html.should contain("--ap-toggle-track: var(--ap-color-surface-sunken)")
  end

  it "draws each drawn appearance's own parts on the web" do
    {
      UI::ToggleAppearance::LampPill => %(data-ap-toggle-lamp="true"),
      UI::ToggleAppearance::Rocker   => %(data-ap-toggle-symbol="true"),
      UI::ToggleAppearance::Slide    => %(data-ap-toggle-lamp="true"),
    }.each do |appearance, part|
      toggle = UI::Toggle.new("Sync")
      toggle.appearance = appearance
      html = UI::Web::Renderer.new.render(toggle)
      html.should contain(%(data-ap-toggle-appearance="#{appearance.to_s.underscore}"))
      html.should contain(part)
    end
  end

  it "sends a drawn appearance to native only when it is not native" do
    toggle = UI::Toggle.new("Sync")
    native = ControlLooksSender.new
    UI::Native::Populator.populate_toggle("t", toggle, native)
    native.strings.has_key?(:setDrawnAppearance).should be_false
    toggle.appearance = UI::ToggleAppearance::LampPill
    drawn = ControlLooksSender.new
    UI::Native::Populator.populate_toggle("t", toggle, drawn)
    drawn.strings[:setDrawnAppearance].should eq("lamp_pill")
  end
end

describe UI::ColorSwatchPicker do
  it "takes a palette of one swatch and refuses an empty one" do
    UI::ColorSwatchPicker.new(control_looks_palette(1)).options.should eq(["Color 0"])
    expect_raises(UI::SurfaceCraftError, "at least one swatch") do
      UI::ColorSwatchPicker.new([] of UI::ColorSwatch)
    end
  end

  it "uses the swatch names as its options and keeps them in step" do
    picker = UI::ColorSwatchPicker.new(control_looks_palette(3), selected_index: 1, label: "Color")
    picker.options.should eq(["Color 0", "Color 1", "Color 2"])
    picker.label.should eq("Color")
    picker.list_of_color_swatches = control_looks_palette(2)
    picker.options.should eq(["Color 0", "Color 1"])
    expect_raises(UI::SurfaceCraftError) { picker.list_of_color_swatches = [] of UI::ColorSwatch }
  end

  it "selects a swatch at the palette's first and last index and none outside it" do
    picker = UI::ColorSwatchPicker.new(control_looks_palette(3))
    picker.selected_index = 0
    picker.selected_swatch.try(&.color_name).should eq("Color 0")
    picker.selected_index = 2
    picker.selected_swatch.try(&.color_name).should eq("Color 2")
    picker.selected_index = 3
    picker.selected_swatch.should be_nil
    picker.selected_index = -1
    picker.selected_swatch.should be_nil
  end

  it "passes the chosen index to its block" do
    chosen = -1
    picker = UI::ColorSwatchPicker.new(control_looks_palette(2)) { |index| chosen = index }
    picker.on_change.try &.call(1)
    chosen.should eq(1)
  end

  it "draws a swatch row on the web as radios with the chosen one ringed" do
    picker = UI::ColorSwatchPicker.new(control_looks_palette(2), selected_index: 1, appearance: UI::ColorSwatchPickerStyle::SwatchRow)
    html = UI::Web::Renderer.new.render(picker)
    html.should contain(%(data-ap-swatch-style="swatch_row"))
    html.should contain(%(role="radiogroup"))
    html.should contain(%(aria-checked="true" aria-label="Color 1"))
    html.should contain("outline: 2px solid var(--ap-color-text-primary)")
  end

  it "draws a bezel lamp on the web as a menu whose button shows the chosen swatch" do
    picker = UI::ColorSwatchPicker.new(control_looks_palette(2), appearance: UI::ColorSwatchPickerStyle::BezelLamp)
    html = UI::Web::Renderer.new.render(picker)
    html.should contain(%(data-ap-swatch-style="bezel_lamp"))
    html.should contain(%(aria-label="Choose color, Color 0"))
    html.should contain("<details")
    html.should contain(%(role="menuitemradio"))
  end

  it "draws a swatch button with a chevron and a named popup with the color's name" do
    button = UI::Web::Renderer.new.render(UI::ColorSwatchPicker.new(control_looks_palette(2)))
    button.should contain(%(data-ap-swatch-style="swatch_button"))
    button.should contain("⌄")
    popup = UI::Web::Renderer.new.render(UI::ColorSwatchPicker.new(control_looks_palette(2), selected_index: 1, appearance: UI::ColorSwatchPickerStyle::NamedPopup))
    popup.should contain(%(<span>Color 1</span>))
  end

  it "sends its look to native, which a plain picker does not" do
    swatches = ControlLooksSender.new
    UI::Native::Populator.populate_picker("p", UI::ColorSwatchPicker.new(control_looks_palette(1), appearance: UI::ColorSwatchPickerStyle::NamedPopup), swatches)
    swatches.strings[:setSwatchAppearance].should eq("named_popup")
    plain = ControlLooksSender.new
    UI::Native::Populator.populate_picker("p", UI::Picker.new(["A"]), plain)
    plain.strings.has_key?(:setSwatchAppearance).should be_false
  end
end

private def swatch_limit_palette(count : Int32) : Array(UI::ColorSwatch)
  Array(UI::ColorSwatch).new(count) { |index| UI::ColorSwatch.new(color_name: "Swatch #{index}", swatch_color: UI::Color.new(r: index / 10.0, g: 0.5, b: 0.25)) }
end

describe UI::ColorSwatchPicker do
  describe ".names_of" do
    it "accepts a palette of one swatch and refuses an empty one" do
      UI::ColorSwatchPicker.names_of(swatch_limit_palette(1)).should eq(["Swatch 0"])
      expect_raises(UI::SurfaceCraftError, /needs at least one swatch/) do
        UI::ColorSwatchPicker.names_of(swatch_limit_palette(0))
      end
    end
  end

  describe "#selected_swatch" do
    it "finds the swatch at 0 and at the last index, and gives nil at -1 and at the palette size" do
      picker = UI::ColorSwatchPicker.new(swatch_limit_palette(3))
      picker.selected_index = 0
      picker.selected_swatch.try(&.color_name).should eq("Swatch 0")
      picker.selected_index = 2
      picker.selected_swatch.try(&.color_name).should eq("Swatch 2")
      picker.selected_index = -1
      picker.selected_swatch.should be_nil
      picker.selected_index = 3
      picker.selected_swatch.should be_nil
    end
  end
end
