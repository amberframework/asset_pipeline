require "spec"
require "../../../src/ui/design_tokens"

describe UI::DesignTokens::Color do
  describe ".oklch" do
    it "stores OKLCH triple and computes sRGB bake" do
      c = UI::DesignTokens::Color.oklch(0.52, 0.16, 50.0)
      c.l.should eq(0.52)
      c.c.should eq(0.16)
      c.h.should eq(50.0)
      # The bake is in [0, 1].
      c.r.should be_close(0.645, 0.01)
      c.g.should be_close(0.297, 0.01)
      c.b.should be_close(0.004, 0.01)
    end

    it "honors alpha" do
      c = UI::DesignTokens::Color.oklch(0.66, 0.15, 50.0, 0.58)
      c.alpha.should eq(0.58)
    end
  end

  describe ".rgb" do
    it "stores sRGB verbatim and computes OKLCH" do
      c = UI::DesignTokens::Color.rgb(1.0, 0.0, 0.0)
      c.r.should eq(1.0)
      c.g.should eq(0.0)
      c.b.should eq(0.0)
      c.l.should_not be_nil
    end
  end

  describe ".hex" do
    it "parses 6-digit hex" do
      c = UI::DesignTokens::Color.hex("#7c9a92")
      (c.r * 255).round.to_i.should eq(124)
      (c.g * 255).round.to_i.should eq(154)
      (c.b * 255).round.to_i.should eq(146)
      c.alpha.should eq(1.0)
    end

    it "parses 8-digit hex with alpha" do
      c = UI::DesignTokens::Color.hex("#7c9a9280")
      c.alpha.should be_close(0.502, 0.01)
    end

    it "raises on invalid input" do
      expect_raises(ArgumentError) { UI::DesignTokens::Color.hex("#xyz") }
    end
  end

  describe ".parse_oklch" do
    it "parses oklch() literal with three components" do
      c = UI::DesignTokens::Color.parse_oklch("oklch(0.52 0.16 50)")
      c.l.should eq(0.52)
      c.c.should eq(0.16)
      c.h.should eq(50.0)
      c.alpha.should eq(1.0)
    end

    it "parses oklch() literal with alpha" do
      c = UI::DesignTokens::Color.parse_oklch("oklch(0.66 0.15 50 / 0.58)")
      c.alpha.should eq(0.58)
    end
  end

  describe "#to_oklch_css" do
    it "formats with 3-decimal L/C and 2-decimal H" do
      c = UI::DesignTokens::Color.oklch(0.52, 0.16, 50.0)
      c.to_oklch_css.should eq("oklch(0.520 0.160 50.00)")
    end

    it "includes alpha when < 1" do
      c = UI::DesignTokens::Color.oklch(0.66, 0.15, 50.0, 0.58)
      c.to_oklch_css.should eq("oklch(0.660 0.150 50.00 / 0.58)")
    end
  end

  describe "#to_rgba_css" do
    it "emits integer rgba" do
      c = UI::DesignTokens::Color.rgb(1.0, 0.5, 0.0)
      c.to_rgba_css.should eq("rgba(255, 128, 0, 1)")
    end
  end

  describe "#to_hex" do
    it "round-trips through hex" do
      c = UI::DesignTokens::Color.hex("#7c9a92")
      c.to_hex.should eq("#7c9a92")
    end
  end

  describe "#to_swift_color" do
    it "emits a SwiftUI literal" do
      c = UI::DesignTokens::Color.rgb(0.835, 0.431, 0.125)
      c.to_swift_color.should eq("Color(.sRGB, red: 0.835, green: 0.431, blue: 0.125, opacity: 1.000)")
    end
  end

  describe "#to_android_argb" do
    it "packs ARGB into a 32-bit int" do
      c = UI::DesignTokens::Color.rgb(1.0, 0.0, 0.0)
      # 0xFFFF0000
      c.to_android_argb.should eq(0xFFFF0000_u32.to_i32!)
    end

    it "honors alpha" do
      c = UI::DesignTokens::Color.rgb(1.0, 0.0, 0.0, 0.5)
      argb = c.to_android_argb.to_u32!
      ((argb >> 24) & 0xFF).should eq(128)
    end
  end
end

describe UI::DesignTokens::Tokens do
  describe ".default" do
    it "exposes a 23-role light palette" do
      t = UI::DesignTokens::Tokens.default
      t.colors_light.to_h.size.should eq(23)
    end

    it "exposes a 23-role dark palette" do
      t = UI::DesignTokens::Tokens.default
      t.colors_dark.to_h.size.should eq(23)
    end

    it "resolves brand_primary to the Color::SYSTEM_ACCENT sentinel (post Phase 6.12A)" do
      # Phase 6.12A library-identity pivot: the legacy amber OKLCH literal
      # (`oklch(0.52 0.16 50)`) is gone from `Tokens.default`. The brand
      # primary family resolves to `Color::SYSTEM_ACCENT` so the platform
      # paints the OS-native accent. Consumers who want an opinionated
      # brand colour subclass `UI::DesignTokens::Brand` and apply it via
      # `Tokens.default.with_brand(...)`. See `phase-06.12a-cascade-preflight.md`.
      t = UI::DesignTokens::Tokens.default
      t.colors_light.brand_primary.system_accent?.should be_true
      t.colors_dark.brand_primary.system_accent?.should be_true
    end

    it "exposes touch_target_minimum_px = 44.0 by default" do
      UI::DesignTokens::Tokens.default.touch_target_minimum_px.should eq(44.0)
    end
  end

  describe "#lookup" do
    it "resolves a color path" do
      t = UI::DesignTokens::Tokens.default
      result = t.lookup("colors.light.brand_primary")
      result.should be_a(UI::DesignTokens::Color)
    end

    it "resolves a spacing path" do
      t = UI::DesignTokens::Tokens.default
      t.lookup("spacing.x4").should eq(1.0)
    end

    it "resolves a radius path" do
      t = UI::DesignTokens::Tokens.default
      t.lookup("radius.md").should eq(0.375)
    end

    it "resolves a type-step field" do
      t = UI::DesignTokens::Tokens.default
      t.lookup("type.body.size").should eq(1.0)
    end

    it "returns nil for an unknown path" do
      UI::DesignTokens::Tokens.default.lookup("colors.light.not_a_role").should be_nil
      UI::DesignTokens::Tokens.default.lookup("does.not.exist").should be_nil
    end
  end

  describe "#copy_with" do
    it "produces a new Tokens with selected fields replaced" do
      base = UI::DesignTokens::Tokens.default
      modified = base.copy_with(touch_target_minimum_px: 48.0)
      modified.touch_target_minimum_px.should eq(48.0)
      base.touch_target_minimum_px.should eq(44.0)
      modified.colors_light.brand_primary.should eq(base.colors_light.brand_primary)
    end
  end
end

private def opaque_color(red : Float64, green : Float64, blue : Float64) : UI::DesignTokens::Color
  UI::DesignTokens::Color.rgb(red, green, blue)
end

describe UI::DesignTokens::Color do
  describe ".hex" do
    it "reads a six-digit color" do
      UI::DesignTokens::Color.hex("#336699").to_hex.should eq("#336699")
    end

    context "at the boundary: six and eight digits, with or without the leading #" do
      it "accepts each length and both spellings" do
        UI::DesignTokens::Color.hex("#a0b1c2").to_hex.should eq("#a0b1c2")
        UI::DesignTokens::Color.hex("a0b1c2").to_hex.should eq("#a0b1c2")
        UI::DesignTokens::Color.hex("#a0b1c280").to_hex.should eq("#a0b1c280")
        UI::DesignTokens::Color.hex("a0b1c280").to_hex.should eq("#a0b1c280")
      end
    end

    context "at the boundary: the first and last character of each hex digit range" do
      it "accepts 0, 9, a, f, A and F in every pair, the alpha pair included" do
        UI::DesignTokens::Color.hex("#000000").to_hex.should eq("#000000")
        UI::DesignTokens::Color.hex("#ffffff").to_hex.should eq("#ffffff")
        UI::DesignTokens::Color.hex("#FFFFFF").to_hex.should eq("#ffffff")
        UI::DesignTokens::Color.hex("09afAF").to_hex.should eq("#09afaf")
        UI::DesignTokens::Color.hex("#00000000").to_hex.should eq("#00000000")
        UI::DesignTokens::Color.hex("#ffffff9A").to_hex.should eq("#ffffff9a")
      end
    end

    context "just past the boundary: no digits, five, seven and nine digits" do
      it "refuses each with ArgumentError" do
        ["", "#", "#a0b1c", "#a0b1c2d", "#a0b1c2d3e"].each do |value|
          expect_raises(ArgumentError, /\AInvalid hex color: #{Regex.escape(value)}\z/) { UI::DesignTokens::Color.hex(value) }
        end
      end
    end

    context "just past the boundary: the character one step outside each hex digit range (#182)" do
      it "refuses /, :, @, G, ` and g in a color pair, and in the alpha pair" do
        ["#/00000", "#:00000", "#@00000", "#G00000", "#`00000", "#g00000", "#a0b1c2g0", "#a0b1c2/0"].each do |value|
          expect_raises(ArgumentError, /\AInvalid hex color: #{Regex.escape(value)}\z/) { UI::DesignTokens::Color.hex(value) }
        end
      end

      it "refuses a sign, whitespace or any other non-hex character in a digit pair" do
        ["#-1ffff", "#+fffff", " 1 2 3", "#a0b1c ", "#a0b1g2", "#a0b1c2-1"].each do |value|
          expect_raises(ArgumentError, /\AInvalid hex color: #{Regex.escape(value)}\z/) { UI::DesignTokens::Color.hex(value) }
        end
      end
    end
  end

  describe ".parse_oklch" do
    it "reads lightness, chroma and hue" do
      UI::DesignTokens::Color.parse_oklch("oklch(0.5 0.1 30)").to_oklch_css.should eq("oklch(0.500 0.100 30.00)")
    end

    context "at the boundary: three components, with and without an alpha" do
      it "accepts both" do
        UI::DesignTokens::Color.parse_oklch("oklch(0.5 0.1 30)").alpha.should eq(1.0)
        UI::DesignTokens::Color.parse_oklch("oklch(0.5 0.1 30 / 0.25)").alpha.should eq(0.25)
      end
    end

    context "just past the boundary: no text, no components, two and four components, a word that is not a number, NaN or infinity, and a prefix or suffix next to a line break" do
      it "refuses each with ArgumentError (#198)" do
        ["", "oklch()", "oklch(0.5 0.1)", "oklch(0.5 0.1 30 40)", "oklch(0.5 0.1 x)", "oklch(0.5 0.1 30 / x)", "oklch(nan 0.1 30)", "oklch(0.5 inf 30)", "oklch(0.5 0.1 -Infinity)", "oklch(0.5 0.1 30 / nan)", "oklch(0.5 0.1)\n30", "0.5 0.1\noklch(30)"].each do |css|
          expect_raises(ArgumentError, /\AInvalid oklch\(\) literal: #{Regex.escape(css)}\z/) { UI::DesignTokens::Color.parse_oklch(css) }
        end
      end
    end
  end

  describe "#to_hex" do
    it "writes an opaque color as six digits" do
      opaque_color(0.2, 0.4, 0.6).to_hex.should eq("#336699")
    end

    context "at the boundary: channels 0 and 1, alpha 0 and the largest alpha below 1" do
      it "writes channels of 0 and 1 as 00 and ff" do
        opaque_color(1.0, 0.0, 1.0).to_hex.should eq("#ff00ff")
      end

      it "writes the alpha pair for every alpha below 1.0, down to 0.0" do
        black = opaque_color(0.0, 0.0, 0.0)
        black.copy_with(alpha: 0.0).to_hex.should eq("#00000000")
        black.copy_with(alpha: 254.0 / 255.0).to_hex.should eq("#000000fe")
        black.copy_with(alpha: 1.0.prev_float).to_hex.should eq("#000000ff")
      end
    end

    context "just past the boundary: one step past each end" do
      it "clamps a channel one 1/255 step past either end to 00 or ff" do
        opaque_color(256.0 / 255.0, -1.0 / 255.0, 1.0).to_hex.should_not contain("100")
        opaque_color(256.0 / 255.0, -1.0 / 255.0, 1.0).to_hex.should eq("#ff00ff")
      end

      it "leaves the alpha out at 1.0 and above, and clamps an alpha below 0 to 00" do
        black = opaque_color(0.0, 0.0, 0.0)
        black.copy_with(alpha: 1.0).to_hex.should eq("#000000")
        black.copy_with(alpha: 1.0.next_float).to_hex.should eq("#000000")
        black.copy_with(alpha: 1.5).to_hex.should eq("#000000")
        black.copy_with(alpha: -1.0 / 255.0).to_hex.should_not contain("-")
        black.copy_with(alpha: -1.0 / 255.0).to_hex.should eq("#00000000")
      end
    end
  end

  describe "#to_rgba_css" do
    it "writes a mid color" do
      opaque_color(0.2, 0.4, 0.6).to_rgba_css.should eq("rgba(51, 102, 153, 1)")
    end

    context "at the boundary: channels 0 and 1" do
      it "writes them as 0 and 255" do
        opaque_color(1.0, 0.0, 1.0).to_rgba_css.should eq("rgba(255, 0, 255, 1)")
      end
    end

    context "just past the boundary: one 1/255 step past either end" do
      it "clamps each channel to 0..255" do
        css = opaque_color(256.0 / 255.0, -1.0 / 255.0, 1.0).to_rgba_css
        css.should_not contain("256")
        css.should eq("rgba(255, 0, 255, 1)")
      end
    end
  end

  describe "#to_rgb_triple_css" do
    it "writes a mid color" do
      opaque_color(0.2, 0.4, 0.6).to_rgb_triple_css.should eq("51 102 153")
    end

    context "at the boundary: channels 0 and 1" do
      it "writes them as 0 and 255" do
        opaque_color(1.0, 0.0, 1.0).to_rgb_triple_css.should eq("255 0 255")
      end
    end

    context "just past the boundary: one 1/255 step past either end" do
      it "clamps each channel to 0..255" do
        css = opaque_color(256.0 / 255.0, -1.0 / 255.0, 1.0).to_rgb_triple_css
        css.should_not contain("256")
        css.should eq("255 0 255")
      end
    end
  end

  describe "#to_android_argb" do
    # The API returns the packed ARGB word as Int32, so these stay Int32.
    it "packs an opaque color" do
      opaque_color(0.2, 0.4, 0.6).to_android_argb.should eq(0xff336699_u32.to_i32!)
    end

    context "at the boundary: channels and alpha at 0 and 1" do
      it "packs them as 0x00 and 0xff" do
        opaque_color(1.0, 0.0, 1.0).to_android_argb.should eq(0xffff00ff_u32.to_i32!)
        opaque_color(0.0, 0.0, 0.0).copy_with(alpha: 0.0).to_android_argb.should eq(0)
      end
    end

    context "just past the boundary: one 1/255 step past either end" do
      it "clamps each channel and the alpha to 0..255" do
        opaque_color(256.0 / 255.0, -1.0 / 255.0, 1.0).copy_with(alpha: 256.0 / 255.0).to_android_argb.should eq(0xffff00ff_u32.to_i32!)
        opaque_color(0.0, 0.0, 0.0).copy_with(alpha: -1.0 / 255.0).to_android_argb.should_not be < 0
        opaque_color(0.0, 0.0, 0.0).copy_with(alpha: -1.0 / 255.0).to_android_argb.should eq(0)
      end
    end
  end
end
