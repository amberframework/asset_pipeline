require "spec"
require "../../src/ui"

{% if flag?(:macos) %}
  describe "Apple brand mount" do
    it "registers both licensed families, including repeated registration and a missing file" do
      directory = File.expand_path("../../samples/cross_platform/fonts", __DIR__)
      UI::FontRegistry.register_bundled_font_file(File.join(directory, "missing.woff2")).should be_false
      %w(Fraunces Manrope).each do |face|
        File.read(File.join(directory, "OFL-#{face}.txt")).should contain("SIL OPEN FONT LICENSE Version 1.1")
        2.times do
          UI::FontRegistry.register_bundled_font_file(File.join(directory, "#{face}-Variable.woff2")).should be_true
        end
      end
    end

    it "mounts an opt-in control tree and clears the tint on a system remount" do
      renderer = UI::AppKit::Renderer.new
      title = UI::Label.new("Pet Tracker")
      title.display_font?.should be_false
      renderer.full_remount(title)
      LibSwiftKitBridge.apsk_rating_tint.null?.should be_true
      title.display_font = true
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      root = UI::VStack.new
      root << title
      root << UI::Card.new(UI::Label.new("Job"))
      root << UI::Surface.new(UI::Label.new("Crew"))
      root << UI::TextField.new(placeholder: "Name")
      root << UI::SecureField.new(placeholder: "Password")
      root << UI::RatingIndicator.new(3.0)
      root << UI::Slider.new(0.0, 10.0, 4.0)
      root << UI::Divider.new
      root << UI::Toggle.new("Notify crew", true)
      root << UI::SegmentedControl.new(["Dog", "Cat", "Rabbit"], 1)
      root << UI::Button.new("Book", style: UI::ButtonStyle::Prominent)
      root << UI::LinkButton.new("Help", "https://amberframework.org")
      native = renderer.full_remount(root)
      native.children.size.should eq(root.children.size)
      LibSwiftKitBridge.apsk_rating_tint.null?.should be_false
      LibSwiftKitBridge.apsk_install_native_theme("{}".to_unsafe).should be_false
      renderer.design_tokens = UI::DesignTokens::Tokens.default
      renderer.full_remount(title)
      LibSwiftKitBridge.apsk_rating_tint.null?.should be_true
    end
  end
{% end %}
