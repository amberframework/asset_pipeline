require "spec"
require "../../src/ui"

# Control looks on AppKit: a toggle's drawn appearance mounts the machined
# switch, a tabbed form mounts plain stacks with its tabs cut to their
# outline, and a swatch picker mounts the palette facade. Nothing here opens
# a window. The inputs and the web output are in
# spec/web/ui/control_looks_spec.cr.
{% if flag?(:macos) %}
  lib LibControlLooksSpecRuntime
    fun object_getClassName(object : Void*) : UInt8*
  end

  module ControlLooksSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    def self.class_name(pointer : Void*) : String
      String.new(LibControlLooksSpecRuntime.object_getClassName(pointer))
    end

    # *pointer* and every view under it, depth first.
    def self.each_view(pointer : Void*, &block : Void* ->) : Nil
      block.call(pointer)
      subviews = Bridge.objc_send(pointer, Bridge.sel_registerName("subviews"))
      count = Bridge.objc_send(subviews, Bridge.sel_registerName("count")).address.to_i64
      count.times do |index|
        each_view(Bridge.objc_send_long(subviews, Bridge.sel_registerName("objectAtIndex:"), index), &block)
      end
    end

    def self.class_names(native : UI::NativeView) : Array(String)
      names = [] of String
      each_view(native.handle.ptr!) { |view| names << class_name(view) }
      names
    end

    # The tab outline kinds of every layer in the mounted tree.
    def self.tab_outline_kinds(native : UI::NativeView) : Array(Int32)
      kinds = [] of Int32
      each_view(native.handle.ptr!) do |view|
        layer = Bridge.objc_send(view, Bridge.sel_registerName("layer"))
        next if layer.null?
        kind = UI::Effects::LibSwiftKitSurface.apsk_surface_tab_outline_kind(layer)
        kinds << kind unless kind < 0
      end
      kinds
    end

    def self.tabbed_form(tab_shape : UI::TabShape) : UI::Form
      form = UI::Form.new
      section = form.add_section("Storage", tab_shape: tab_shape, tab_icon: "folder",
        panel_style: UI::SurfaceStyle.new(background_fill_color: UI::ColorRole::SurfacePanel),
        tab_style: UI::SurfaceStyle.new(background_fill_color: UI::ColorRole::SurfaceElevated))
      section.fields << UI::Form::Field.new(label: "Keep", content: UI::Label.new("30 days"))
      form
    end

    def self.palette : Array(UI::ColorSwatch)
      [
        UI::ColorSwatch.new(color_name: "Brass", swatch_color: UI::Color.new(r: 0.78, g: 0.6, b: 0.25)),
        UI::ColorSwatch.new(color_name: "Ink", swatch_color: UI::ColorRole::TextPrimary),
      ]
    end
  end

  describe "UI::Toggle appearance on AppKit" do
    it "mounts the machined switch for each drawn appearance" do
      {UI::ToggleAppearance::Pill, UI::ToggleAppearance::Rocker,
       UI::ToggleAppearance::Slide, UI::ToggleAppearance::LampPill}.each do |appearance|
        toggle = UI::Toggle.new("", true)
        toggle.appearance = appearance
        toggle.track_color = UI::ColorRole::SurfaceSunken
        toggle.on_color = UI::Color.new(r: 0.2, g: 0.7, b: 0.3)
        names = ControlLooksSpec.class_names(UI::AppKit::Renderer.new.full_remount(toggle))
        names.any?(&.includes?("APSKMachinedSwitch")).should be_true
      end
    end

    it "keeps the drawn system switch for the native look" do
      names = ControlLooksSpec.class_names(UI::AppKit::Renderer.new.full_remount(UI::Toggle.new("Sync", true)))
      names.any?(&.includes?("APSKMachinedSwitch")).should be_false
      names.any?(&.includes?("APSKDrawnSwitch")).should be_true
    end

    it "keeps the machined switch when its size is pinned to the track" do
      toggle = UI::Toggle.new("", false)
      toggle.appearance = UI::ToggleAppearance::Pill
      toggle.minimum_width = 34.0
      toggle.maximum_width = 34.0
      toggle.minimum_height = 20.0
      toggle.maximum_height = 20.0
      names = ControlLooksSpec.class_names(UI::AppKit::Renderer.new.full_remount(toggle))
      names.any?(&.includes?("APSKMachinedSwitch")).should be_true
    end
  end

  describe "UI::Form tabbed sections on AppKit" do
    it "mounts a tabbed form as stacks with the tab cut to its outline" do
      {UI::TabShape::Angled, UI::TabShape::Rounded, UI::TabShape::Notched}.each do |tab_shape|
        native = UI::AppKit::Renderer.new.full_remount(ControlLooksSpec.tabbed_form(tab_shape))
        ControlLooksSpec.class_name(native.handle.ptr!).should eq("NSStackView")
        ControlLooksSpec.tab_outline_kinds(native).should eq([tab_shape.value])
      end
    end

    it "cuts no outline for a flush tab" do
      native = UI::AppKit::Renderer.new.full_remount(ControlLooksSpec.tabbed_form(UI::TabShape::Flush))
      ControlLooksSpec.tab_outline_kinds(native).should be_empty
    end

    it "keeps the SwiftUI form for a form with no tabbed section" do
      form = UI::Form.new
      form.add_section("Plain").fields << UI::Form::Field.new(label: "Keep", content: UI::Label.new("30 days"))
      native = UI::AppKit::Renderer.new.full_remount(form)
      ControlLooksSpec.class_name(native.handle.ptr!).should_not eq("NSStackView")
      ControlLooksSpec.tab_outline_kinds(native).should be_empty
    end
  end

  describe UI::MountedScreen, "tabbed form" do
    build_screen = ->(value : String, tab_shape : UI::TabShape) do
      form = UI::Form.new
      section = form.add_section("Storage", tab_shape: tab_shape, tab_icon: "folder",
        panel_style: UI::SurfaceStyle.new(background_fill_color: UI::ColorRole::SurfacePanel,
          list_of_drop_shadows: [UI::DropShadow.new(UI::Color.new(r: 0.0, g: 0.0, b: 0.0, a: 0.3), offset_y: 1.0, blur_radius: 3.0)]),
        tab_style: UI::SurfaceStyle.new(background_fill_color: UI::ColorRole::SurfaceElevated))
      section.fields << UI::Form::Field.new(label: "Keep", content: UI::Label.new(value))
      section.fields << UI::Form::Field.new(label: "Sync", content: UI::Toggle.new("", true))
      screen = UI::VStack.new
      screen << form
      screen
    end

    it "keeps every native view when the form is built again the same" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call("30 days", UI::TabShape::Angled))
      column = mounted.native_view.children[0]
      summary = mounted.update(build_screen.call("30 days", UI::TabShape::Angled))
      summary.mounted_view_count.should eq(0)
      summary.root_replaced?.should be_false
      mounted.native_view.children[0].should be(column)
    end

    it "sets a changed field's text in place" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call("30 days", UI::TabShape::Angled))
      summary = mounted.update(build_screen.call("60 days", UI::TabShape::Angled))
      summary.mounted_view_count.should eq(0)
      summary.patched_view_count.should eq(1)
    end

    it "mounts a form again that stops having tabbed sections" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call("30 days", UI::TabShape::Angled))
      plain = UI::VStack.new
      form = UI::Form.new
      form.add_section("Storage").fields << UI::Form::Field.new(label: "Keep", content: UI::Label.new("30 days"))
      form_native = mounted.native_view.children[0]
      plain << form
      summary = mounted.update(plain)
      summary.mounted_view_count.should eq(1)
      summary.root_replaced?.should be_false
      mounted.native_view.children[0].should_not be(form_native)
    end

    it "mounts the form again when its own padding changes" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call("30 days", UI::TabShape::Angled))
      padded = build_screen.call("30 days", UI::TabShape::Angled)
      padded.children[0].padding = UI::EdgeInsets.new(top: 4.0)
      form_native = mounted.native_view.children[0]
      summary = mounted.update(padded)
      summary.mounted_view_count.should eq(1)
      summary.root_replaced?.should be_false
      mounted.native_view.children[0].should_not be(form_native)
    end

    it "mounts only an added section, keeping the one before it" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call("30 days", UI::TabShape::Angled))
      grown = build_screen.call("30 days", UI::TabShape::Angled)
      grown.children[0].as(UI::Form).add_section("Cleanup", tab_shape: UI::TabShape::Angled)
      column = mounted.native_view.children[0]
      first_section = column.children[0]
      summary = mounted.update(grown)
      summary.mounted_view_count.should eq(1)
      summary.removed_view_count.should eq(0)
      summary.root_replaced?.should be_false
      mounted.native_view.children[0].should be(column)
      column.children.size.should eq(2)
      column.children[0].should be(first_section)
    end

    it "mounts only the tab again when its shape changes" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call("30 days", UI::TabShape::Angled))
      column = mounted.native_view.children[0]
      section = column.children[0]
      old_tab = section.children[0]
      panel = section.children[1]
      summary = mounted.update(build_screen.call("30 days", UI::TabShape::Notched))
      summary.mounted_view_count.should eq(1)
      summary.root_replaced?.should be_false
      mounted.native_view.children[0].should be(column)
      column.children[0].should be(section)
      section.children[1].should be(panel)
      section.children[0].should_not be(old_tab)
    end
  end

  describe "UI::ColorSwatchPicker on AppKit" do
    it "mounts each swatch look, with a theme role among its colors" do
      UI::ColorSwatchPickerStyle.each do |appearance|
        picker = UI::ColorSwatchPicker.new(ControlLooksSpec.palette, selected_index: 1, appearance: appearance)
        native = UI::AppKit::Renderer.new.full_remount(picker)
        native.handle.valid?.should be_true
      end
    end
  end
{% end %}
