require "../../spec_helper"
require "../../../../src/ui"

# The surfaces wave on the web (BUILD_PLAN C5): the frosted material (rows 08
# and 61), the corner shape token (rows 14 and 57), the background patterns
# (row 43) and the avatar with its face-aware crop (row 45). Each state an
# effect has is driven here: at rest, Reduce Motion, reduced transparency,
# no backdrop-filter support, and a brand override.
module SurfacesWebSpec
  SURFACES_DIRECTORY = File.expand_path("../../../../swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Surfaces", __DIR__)

  def self.render(view : UI::View, tokens : UI::DesignTokens::Tokens = UI::DesignTokens::Tokens.default) : String
    renderer = UI::Web::Renderer.new
    renderer.design_tokens = tokens
    renderer.render(view)
  end

  def self.theme_css(tokens : UI::DesignTokens::Tokens = UI::DesignTokens::Tokens.default) : String
    UI::DesignTokens::WebGenerator.generate(tokens)
  end

  # The body of the first rule in *css* whose selector starts with
  # *selector*, up to its closing brace.
  def self.rule(css : String, selector : String) : String
    start = css.index("#{selector} {") || css.index("#{selector},") || raise "no rule for #{selector}"
    css[start, (css.index('}', start) || raise "unclosed rule") - start + 1]
  end

  def self.portrait_crop : AssetPipeline::Images::FaceCrop
    image_size = AssetPipeline::Images::FaceCrop::Size.new(1200.0, 800.0)
    face = AssetPipeline::Images::FaceCrop::Rect.new(790.0, 120.0, 160.0, 200.0)
    AssetPipeline::Images::FaceCrop.around_largest_face([face], image_size)
  end
end

class RoundCornersWebSpecBrand < UI::DesignTokens::Brand
  protected def override_corner_shape(shape : UI::CornerShape) : UI::CornerShape
    UI::CornerShape::Round
  end
end

describe "the surfaces wave (C5) on the web" do
  describe UI::Effects::FrostedMaterial do
    it "names the effect and points every value at the thickness step's tokens" do
      html = SurfacesWebSpec.render(UI::VStack.new.with_effect(UI::Effects::FrostedMaterial.new(thickness: :thin)))
      html.should contain(%(data-ap-effect="frosted-material"))
      html.should contain("--ap-frost-blur: var(--ap-material-blur-thin)")
      html.should contain("--ap-frost-saturate: var(--ap-material-saturation-thin)")
      html.should contain("--ap-frost-brightness: var(--ap-material-brightness-thin)")
      html.should contain("--ap-frost-fill: var(--ap-material-opacity-thin)")
      html.should contain("--ap-frost-edge-width: 1px")
    end

    it "takes a brightness of its own and can drop its edge" do
      html = SurfacesWebSpec.render(UI::VStack.new.with_effect(UI::Effects::FrostedMaterial.new(brightness: 1.15, has_edge: false)))
      html.should contain("--ap-frost-brightness: 1.15")
      html.should contain("--ap-frost-edge-width: 0px")
    end

    it "refuses a brightness that washes the backdrop out" do
      expect_raises(UI::Effects::InvalidOptionError, /brightness must be 0.8 to 1.4/) do
        UI::Effects::FrostedMaterial.new(brightness: 1.8)
      end
    end

    it "blurs, saturates and lifts the backdrop under a translucent fill and a 1 px edge" do
      rule = SurfacesWebSpec.rule(SurfacesWebSpec.theme_css, %(:where([data-ap-effect~="frosted-material"])))
      rule.should contain("backdrop-filter: blur(var(--ap-frost-blur")
      rule.should contain("saturate(var(--ap-frost-saturate")
      rule.should contain("brightness(var(--ap-frost-brightness")
      rule.should contain("-webkit-backdrop-filter:")
      rule.should contain("color-mix(in oklch, var(--ap-color-surface-panel) calc(var(--ap-frost-fill")
      rule.should contain("border: var(--ap-frost-edge-width, 1px) solid var(--ap-material-edge)")
    end

    it "fades in over duration-fast on ease-out, and cross-fades in 100 ms under Reduce Motion" do
      css = SurfacesWebSpec.theme_css
      SurfacesWebSpec.rule(css, %(:where([data-ap-effect~="frosted-material"]))).should contain("transition: opacity var(--ap-motion-duration-fast) var(--ap-motion-ease-out)")
      css.should contain(%(@starting-style {\n  :where([data-ap-effect~="frosted-material"]) { opacity: 0; }))
      css.should contain(%(@media (prefers-reduced-motion: reduce) {\n  :where([data-ap-effect~="frosted-material"]) { transition-duration: var(--ap-motion-duration-reduced-motion); transition-timing-function: linear; }))
      css.should contain("--ap-motion-duration-reduced-motion: 100ms")
    end

    it "gives a solid fill where backdrop-filter is missing and to people who ask for reduced transparency" do
      css = SurfacesWebSpec.theme_css
      css.should contain(%(:where([data-ap-effect~="frosted-material"]) { background: color-mix(in oklch, var(--ap-color-surface-panel) calc(min(1, var(--ap-frost-fill, var(--ap-material-opacity-regular)) + 0.25) * 100%), transparent); }))
      css.should contain(%(@media (prefers-reduced-transparency: reduce) {\n  :where([data-ap-effect~="frosted-material"]) { background: var(--ap-color-surface-panel); -webkit-backdrop-filter: none; backdrop-filter: none; }))
    end

    it "emits each step's brightness and a light and dark edge" do
      css = SurfacesWebSpec.theme_css
      css.should contain("--ap-material-brightness-ultra-thin: 1.1;")
      css.should contain("--ap-material-brightness-regular: 1.06;")
      css.should contain("--ap-material-edge: oklch(1 0 0 / 0.55);")
      css.should contain("--ap-material-edge: oklch(1 0 0 / 0.16);")
    end

    it "is the material layer of UI::GlassBackground, at the effective step" do
      html = SurfacesWebSpec.render(UI::GlassBackground.new(material: :thick))
      html.should contain(%(class="ap-glass ap-glass--thick"))
      html.should contain(%(data-ap-effect="frosted-material"))
      html.should contain("--ap-frost-blur: var(--ap-material-blur-thick)")
      html.should contain("corner-shape: inherit")
    end

    it "documents its Linux look and runs on the render server" do
      effect = UI::Effects::FrostedMaterial.new
      effect.runs_on.should eq(UI::Effect::RunsOn::RenderServer)
      effect.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::CrossFade)
      effect.linux_fallback.static_look.should contain("translucent solid fill")
    end
  end

  describe UI::CornerShape do
    it "keeps a circle or capsule round and leaves other views to the app-wide shape" do
      capsule = UI::ZStack.new
      capsule.minimum_height = 40.0
      capsule.corner_radius = 20.0
      UI::CornerShape.for_view(capsule, UI::CornerShape::Squircle).should eq(UI::CornerShape::Round)
      SurfacesWebSpec.render(capsule).should contain("corner-shape: round")
      card = UI::ZStack.new
      card.minimum_height = 120.0
      card.corner_radius = 16.0
      UI::CornerShape.for_view(card, UI::CornerShape::Squircle).should eq(UI::CornerShape::Squircle)
      SurfacesWebSpec.render(card).should contain("corner-shape: var(--ap-corner-shape)")
      card.corner_shape = UI::CornerShape::Round
      UI::CornerShape.for_view(card, UI::CornerShape::Squircle).should eq(UI::CornerShape::Round)
    end

    it "writes the app-wide shape next to a view's corner radius" do
      panel = UI::VStack.new
      panel.corner_radius = 14.0
      html = SurfacesWebSpec.render(panel)
      html.should contain("border-radius: 14.0px")
      html.should contain("corner-shape: var(--ap-corner-shape)")
    end

    it "writes a view's own shape when it has one" do
      panel = UI::VStack.new
      panel.corner_radius = 14.0
      panel.corner_shape = UI::CornerShape::Round
      SurfacesWebSpec.render(panel).should contain("corner-shape: round")
    end

    it "writes no corner shape where there is no radius" do
      SurfacesWebSpec.render(UI::VStack.new).should_not contain("corner-shape")
    end

    it "makes squircle the token default, and a brand can make it round" do
      SurfacesWebSpec.theme_css.should contain("--ap-corner-shape: squircle;")
      round_tokens = UI::DesignTokens::Tokens.default.with_brand(RoundCornersWebSpecBrand.new)
      round_tokens.corner_shape.should eq(UI::CornerShape::Round)
      SurfacesWebSpec.theme_css(round_tokens).should contain("--ap-corner-shape: round;")
      round_tokens.lookup("corner_shape").should eq("round")
    end

    it "ships corner utilities and puts the token on the design-system primitives" do
      css = SurfacesWebSpec.theme_css
      css.should contain(".ap-corner-squircle { corner-shape: squircle; }")
      css.should contain(".ap-corner-round { corner-shape: round; }")
      primitives = File.read(File.expand_path("../../../../src/components/design_system/primitives.cr", __DIR__))
      primitives.scan("border-radius: var(--ap-radius-").size.should eq(primitives.scan("corner-shape: var(--ap-corner-shape)").size)
    end

    it "maps to Core Animation's corner curves" do
      UI::CornerShape::Squircle.core_animation_corner_curve.should eq("continuous")
      UI::CornerShape::Round.core_animation_corner_curve.should eq("circular")
    end
  end

  describe UI::Effects::BackgroundPattern do
    it "draws the stripes in the tile the native platforms repeat, cell times the square root of 2" do
      rule = SurfacesWebSpec.rule(SurfacesWebSpec.theme_css, %([data-ap-effect~="pattern-stripes"], .ap-bg-stripes))
      rule.should contain("background-size: calc(var(--ap-pattern-cell, 16px) * 1.41421356) calc(var(--ap-pattern-cell, 16px) * 1.41421356)")
    end

    it "names each pattern and carries its sizes and ink" do
      html = SurfacesWebSpec.render(UI::ZStack.new.with_effect(UI::Effects::BackgroundPattern.new(:grid, cell_size: 32.0)))
      html.should contain(%(data-ap-effect="pattern-grid"))
      html.should contain("--ap-pattern-cell: 32px")
      html.should contain("--ap-pattern-mark: 1px")
      html.should contain("--ap-pattern-ink: rgb(128 128 128 / 0.22)")
    end

    it "starts each shape at its own size" do
      dots = UI::Effects::BackgroundPattern.new(:dots)
      {dots.cell_size, dots.mark_width}.should eq({20.0, 3.0})
      stripes = UI::Effects::BackgroundPattern.new(:stripes)
      {stripes.cell_size, stripes.mark_width}.should eq({16.0, 8.0})
    end

    it "refuses a mark as wide as its cell" do
      expect_raises(UI::Effects::InvalidOptionError, /less than cell_size/) do
        UI::Effects::BackgroundPattern.new(:grid, cell_size: 8.0, mark_width: 8.0)
      end
    end

    it "draws every shape with tiled gradients, and ships each as a utility class" do
      css = SurfacesWebSpec.theme_css
      SurfacesWebSpec.rule(css, %([data-ap-effect~="pattern-grid"])).should contain("linear-gradient(90deg")
      SurfacesWebSpec.rule(css, %([data-ap-effect~="pattern-dots"])).should contain("radial-gradient(circle at center")
      SurfacesWebSpec.rule(css, %([data-ap-effect~="pattern-stripes"])).should contain("repeating-linear-gradient(45deg")
      SurfacesWebSpec.rule(css, %([data-ap-effect~="pattern-checkerboard"])).should contain("repeating-conic-gradient(")
      %w[grid dots stripes checkerboard].each { |name| css.should contain(%([data-ap-effect~="pattern-#{name}"], .ap-bg-#{name} {)) }
    end

    it "is static: it stops at its look under Reduce Motion" do
      effect = UI::Effects::BackgroundPattern.new
      effect.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::Stop)
      effect.linux_fallback.gtk_technique.should contain("repeating-linear-gradient")
    end
  end

  describe AssetPipeline::Images::FaceCrop do
    it "refuses an image or a square with no area" do
      expect_raises(AssetPipeline::Images::FaceCrop::InvalidCropError, /positive size/) do
        AssetPipeline::Images::FaceCrop.center(AssetPipeline::Images::FaceCrop::Size.new(0.0, 800.0))
      end
      expect_raises(AssetPipeline::Images::FaceCrop::InvalidCropError, /positive side/) do
        AssetPipeline::Images::FaceCrop.new(AssetPipeline::Images::FaceCrop::Size.new(100.0, 100.0),
          AssetPipeline::Images::FaceCrop::Rect.new(0.0, 0.0, 0.0, 0.0), :center)
      end
    end

    it "cuts a square of 2.2 face widths around the face, kept inside the image" do
      crop = SurfacesWebSpec.portrait_crop
      crop.from_face?.should be_true
      crop.square.width.should be_close(440.0, 0.001)
      crop.square.height.should be_close(440.0, 0.001)
      crop.square.x.should be_close(650.0, 0.001)
      crop.square.y.should be_close(20.0, 0.001)
    end

    it "keeps the square inside the image when the face is at an edge" do
      image_size = AssetPipeline::Images::FaceCrop::Size.new(1000.0, 600.0)
      crop = AssetPipeline::Images::FaceCrop.around(AssetPipeline::Images::FaceCrop::Rect.new(900.0, 10.0, 100.0, 120.0), image_size)
      (crop.square.x + crop.square.width).should eq(1000.0)
      crop.square.y.should eq(0.0)
    end

    it "takes the center square when no face is found" do
      crop = AssetPipeline::Images::FaceCrop.around_largest_face([] of AssetPipeline::Images::FaceCrop::Rect,
        AssetPipeline::Images::FaceCrop::Size.new(1200.0, 800.0))
      crop.origin.should eq(AssetPipeline::Images::FaceCrop::Origin::Center)
      {crop.square.x, crop.square.y, crop.square.width}.should eq({200.0, 0.0, 800.0})
    end

    it "picks the largest face" do
      image_size = AssetPipeline::Images::FaceCrop::Size.new(1200.0, 800.0)
      small = AssetPipeline::Images::FaceCrop::Rect.new(100.0, 100.0, 50.0, 60.0)
      large = AssetPipeline::Images::FaceCrop::Rect.new(700.0, 200.0, 150.0, 180.0)
      crop = AssetPipeline::Images::FaceCrop.around_largest_face([small, large], image_size)
      crop.square.center_x.should be_close(775.0, 0.001)
    end
  end

  describe UI::Avatar do
    it "shows the photo cut to the face crop inside a round frame" do
      html = SurfacesWebSpec.render(UI::Avatar.new("/images/maya.jpg", diameter: 56.0, initials: "MR", face_crop: SurfacesWebSpec.portrait_crop))
      html.should contain(%(data-component="avatar"))
      html.should contain(%(role="img"))
      html.should contain(%(aria-label="MR"))
      html.should contain("border-radius: 50%; corner-shape: round")
      html.should contain(%(data-ap-avatar-crop="face"))
      html.should contain("width: 272.727%; left: -147.727%; top: -4.545%")
    end

    it "centers the photo when no crop was found ahead of time" do
      html = SurfacesWebSpec.render(UI::Avatar.new("/images/maya.jpg"))
      html.should contain(%(data-ap-avatar-crop="center"))
      html.should contain("object-fit: cover; object-position: 50% 50%")
    end

    it "ignores the crop when asked for the center" do
      avatar = UI::Avatar.new("/images/maya.jpg", face_crop: SurfacesWebSpec.portrait_crop, crop_mode: :center)
      SurfacesWebSpec.render(avatar).should contain(%(data-ap-avatar-crop="center"))
    end

    it "shows only the initials when there is no photo" do
      html = SurfacesWebSpec.render(UI::Avatar.new(initials: "AL"))
      html.should contain(">AL<")
      html.should_not contain("<img")
    end

    it "fades the photo in over duration-fast once it has loaded, and in 100 ms under Reduce Motion" do
      css = SurfacesWebSpec.theme_css
      css.should contain("[data-ap-avatar-photo][data-ap-avatar-waiting] { opacity: 0; transition: none; }")
      css.should_not contain("@starting-style {\n  [data-ap-avatar-photo]")
      runtime = File.read(File.expand_path("../../../../public/js/ap-controls.js", __DIR__))
      runtime.should contain(%(img.addEventListener("load", loaded, { once: true })))
      css.should contain("[data-ap-avatar-photo] { transition: opacity var(--ap-motion-duration-fast) var(--ap-motion-ease-out); }")
      css.should contain(%(@media (prefers-reduced-motion: reduce) {\n  [data-ap-avatar-photo] { transition-duration: var(--ap-motion-duration-reduced-motion)))
    end

    it "refuses a diameter outside 16 to 512 points" do
      expect_raises(ArgumentError, /diameter must be 16/) { UI::Avatar.new(diameter: 8.0) }
    end

    it "checks the range when the diameter is set later" do
      avatar = UI::Avatar.new(diameter: 40.0)
      expect_raises(ArgumentError, /diameter must be 16/) { avatar.diameter = 2.0 }
      avatar.diameter.should eq(40.0)
    end

    it "falls back to the initials circle on renderers with no avatar" do
      fallback = UI::Avatar.new(diameter: 48.0, initials: "AL").fallback_view
      fallback.corner_radius.should eq(24.0)
      fallback.corner_shape.should eq(UI::CornerShape::Round)
    end
  end

  it "keeps the Swift Surfaces/ folder free of per-frame callbacks" do
    check = UI::Effect::StructuralCheck.new(SurfacesWebSpec::SURFACES_DIRECTORY)
    Dir.glob(File.join(check.swift_directory, "*.swift")).size.should eq(3)
    check.list_of_findings.map(&.to_s).should eq([] of String)
  end

  it "declares every surface effect as running on the render server" do
    declarations = UI::Effect.list_of_declarations.select { |declaration| declaration.effect_type_name.in?("UI::Effects::FrostedMaterial", "UI::Effects::BackgroundPattern") }
    declarations.map(&.runs_on).should eq([UI::Effect::RunsOn::RenderServer, UI::Effect::RunsOn::RenderServer])
  end
end

describe UI::Effects::FrostedMaterial do
  describe "#initialize" do
    it "keeps a brightness inside the range" do
      UI::Effects::FrostedMaterial.new(brightness: 1.1).brightness.should eq(1.1)
    end

    context "at the boundary: brightness nil, 0.8 and 1.4" do
      it "accepts both edges" do
        UI::Effects::FrostedMaterial.new(brightness: 0.8).brightness.should eq(0.8)
        UI::Effects::FrostedMaterial.new(brightness: 1.4).brightness.should eq(1.4)
      end

      it "takes no brightness (nil) as the platform's own" do
        UI::Effects::FrostedMaterial.new(brightness: nil).brightness.should be_nil
      end
    end

    context "just past the boundary: the next float outside, and non-finite values" do
      it "refuses each with InvalidOptionError" do
        [0.8.prev_float, 1.4.next_float, Float64::NAN, Float64::INFINITY, -Float64::INFINITY].each do |brightness|
          expect_raises(UI::Effects::InvalidOptionError, /\AFrostedMaterial brightness must be 0\.8 to 1\.4, got /) do
            UI::Effects::FrostedMaterial.new(brightness: brightness)
          end
        end
      end
    end
  end
end

describe UI::Effects::BackgroundPattern do
  describe "#initialize" do
    it "keeps a cell_size and mark_width inside their ranges" do
      pattern = UI::Effects::BackgroundPattern.new(cell_size: 32.0, mark_width: 2.0)
      pattern.cell_size.should eq(32.0)
      pattern.mark_width.should eq(2.0)
    end

    context "at the boundary: cell_size 4 and 128 points, mark_width 0.5 and 64 points and just under cell_size" do
      it "accepts each edge" do
        UI::Effects::BackgroundPattern.new(cell_size: 4.0, mark_width: 1.0).cell_size.should eq(4.0)
        UI::Effects::BackgroundPattern.new(cell_size: 128.0, mark_width: 1.0).cell_size.should eq(128.0)
        UI::Effects::BackgroundPattern.new(cell_size: 128.0, mark_width: 0.5).mark_width.should eq(0.5)
        UI::Effects::BackgroundPattern.new(cell_size: 128.0, mark_width: 64.0).mark_width.should eq(64.0)
        UI::Effects::BackgroundPattern.new(cell_size: 4.0, mark_width: 4.0.prev_float).mark_width.should eq(4.0.prev_float)
      end
    end

    context "just past the boundary: the next float outside, non-finite values, and a mark as wide as its cell" do
      it "refuses each cell_size with InvalidOptionError" do
        [4.0.prev_float, 128.0.next_float, Float64::NAN, Float64::INFINITY, -Float64::INFINITY].each do |cell_size|
          expect_raises(UI::Effects::InvalidOptionError, /\ABackgroundPattern cell_size must be 4\.0 to 128\.0 points, got /) do
            UI::Effects::BackgroundPattern.new(cell_size: cell_size, mark_width: 1.0)
          end
        end
      end

      it "refuses each mark_width with InvalidOptionError" do
        [0.5.prev_float, 64.0.next_float, Float64::NAN, Float64::INFINITY, -Float64::INFINITY].each do |mark_width|
          expect_raises(UI::Effects::InvalidOptionError, /\ABackgroundPattern mark_width must be 0\.5 to 64\.0 points and less than cell_size \(128\.0\), got /) do
            UI::Effects::BackgroundPattern.new(cell_size: 128.0, mark_width: mark_width)
          end
        end
      end

      it "refuses a mark equal to cell_size" do
        expect_raises(UI::Effects::InvalidOptionError, /less than cell_size \(4\.0\), got 4\.0\z/) do
          UI::Effects::BackgroundPattern.new(cell_size: 4.0, mark_width: 4.0)
        end
      end
    end
  end
end

describe UI::Avatar do
  describe "#initialize" do
    it "keeps the default 40-point diameter" do
      UI::Avatar.new.diameter.should eq(40.0)
    end

    context "at the boundary: 16 and 512 points" do
      it "accepts both edges" do
        UI::Avatar.new(diameter: 16.0).diameter.should eq(16.0)
        UI::Avatar.new(diameter: 512.0).diameter.should eq(512.0)
      end
    end

    context "just past the boundary: the next float outside, and non-finite diameters" do
      it "refuses each with ArgumentError" do
        [16.0.prev_float, 512.0.next_float, Float64::NAN, Float64::INFINITY, -Float64::INFINITY].each do |diameter|
          expect_raises(ArgumentError, /\AUI::Avatar diameter must be 16\.0 to 512\.0 points, got /) { UI::Avatar.new(diameter: diameter) }
        end
      end
    end
  end

  describe "#diameter=" do
    it "sets a diameter inside the range" do
      avatar = UI::Avatar.new(diameter: 40.0)
      avatar.diameter = 64.0
      avatar.diameter.should eq(64.0)
    end

    context "at the boundary: 16 and 512 points" do
      it "accepts both edges" do
        avatar = UI::Avatar.new(diameter: 40.0)
        avatar.diameter = 16.0
        avatar.diameter.should eq(16.0)
        avatar.diameter = 512.0
        avatar.diameter.should eq(512.0)
      end
    end

    context "just past the boundary: the next float outside, and non-finite diameters" do
      it "refuses each and keeps the last good diameter" do
        avatar = UI::Avatar.new(diameter: 512.0)
        [16.0.prev_float, 512.0.next_float, Float64::NAN, Float64::INFINITY, -Float64::INFINITY].each do |diameter|
          expect_raises(ArgumentError, /\AUI::Avatar diameter must be 16\.0 to 512\.0 points, got /) { avatar.diameter = diameter }
        end
        avatar.diameter.should eq(512.0)
      end
    end
  end
end
