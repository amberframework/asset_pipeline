# Standalone bridge for the validation host. Both slugs mount the same views.
{% if flag?(:ios) %}
  require "../../src/ui"

  module ThemeProbe
    @@mounted : UI::NativeView? = nil

    def self.mount(amber : Bool) : Void*
      renderer = UI::UIKit::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new) if amber
      spacing = renderer.design_tokens.spacing
      root = UI::VStack.new(spacing: spacing.x3 * 16, alignment: UI::Alignment::Fill)
      root.root_fill = true
      margin = spacing.x5 * 16
      root.padding = UI::EdgeInsets.new(margin, margin, margin, margin)
      title = UI::Label.new("Pet Tracker")
      title.display_font = true
      root << title
      root << UI::Card.new(UI::Label.new("Paper and Ember"))
      root << UI::TextField.new(placeholder: "Name")
      root << UI::SecureField.new(placeholder: "Password")
      root << UI::SegmentedControl.new(["Dog", "Cat", "Rabbit"], 1)
      # Five fixed star cells must not dictate the width of the form.
      rating = UI::VStack.new(alignment: UI::Alignment::Center)
      rating << UI::RatingIndicator.new(3.0)
      root << rating
      root << UI::Slider.new(0.0, 10.0, 4.0)
      root << UI::Divider.new
      root << UI::Toggle.new("Notify crew", true)
      root << UI::Button.new("Book the job", style: UI::ButtonStyle::Prominent)
      native = renderer.full_remount(root)
      @@mounted = native
      native.handle.ptr!
    end
  end

  # The validation host calls this once before its first mount.
  fun crystal_init : Void
    GC.init
    Crystal.init_runtime
    Crystal.main_user_code(0, Pointer(Pointer(UInt8)).null)
    directory = ENV["PROBE_FONTS"]? || abort "Missing probe fonts"
    %w(Fraunces Manrope).each do |face|
      abort "Missing font" unless UI::FontRegistry.register_bundled_font_file(File.join(directory, "#{face}-Variable.woff2"))
    end
  end

  fun crystal_render_slug(slug : LibC::Char*) : Void*
    case String.new(slug)
    when "amber"  then ThemeProbe.mount(true)
    when "system" then ThemeProbe.mount(false)
    else               Pointer(Void).null
    end
  end
{% end %}
