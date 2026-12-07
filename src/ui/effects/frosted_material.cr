require "../view"
require "../motion"
require "./surface_support"

module UI
  module Effects
    {% if flag?(:macos) || flag?(:ios) %}
      # The SwiftKit entry point of the frosted material
      # (`Sources/AssetPipelineSwiftKit/Surfaces/FrostedMaterial.swift`).
      @[Link(framework: "QuartzCore")]
      lib LibSwiftKitFrostedMaterial
        # Puts the material behind the content of the view that owns *layer*.
        # *thickness* is a `UI::DesignTokens::ThicknessStep` value,
        # *native_material* a `FrostedMaterial::NativeMaterial` value and
        # *apple_role* a `UI::DesignTokens::AppleSemantic` value. The appear
        # fade lasts *appear_seconds* on the cubic Bézier (*x1*, *y1*, *x2*,
        # *y2*); under Reduce Motion it is a *reduced_seconds* cross-fade.
        fun apsk_effect_frosted_material_attach(layer : Void*, thickness : Int32, native_material : Int32, apple_role : Int32,
                                                has_edge : Int32, appear_seconds : Float64, x1 : Float64, y1 : Float64,
                                                x2 : Float64, y2 : Float64, reduced_seconds : Float64)
      end
    {% end %}

    # A frosted material behind a view: whatever sits behind it is blurred,
    # saturated and lifted, under a translucent fill and a faint edge. One
    # material layer serves both survey rows: Android 17's blurred panels
    # (row 08) and the Apple-like glass panel (row 61). `UI::GlassBackground`
    # draws its web surface with this effect.
    #
    # ```
    # panel = UI::VStack.new(spacing: 8.0)
    # panel.corner_radius = 20.0
    # panel.with_effect(UI::Effects::FrostedMaterial.new(thickness: :thin))
    # ```
    #
    # | Platform | How |
    # |---|---|
    # | Web | `backdrop-filter: blur() saturate() brightness()` from the material tokens, a `color-mix()` fill and a 1 px edge. Browsers without `backdrop-filter` and people who ask for reduced transparency get a solid fill |
    # | macOS | `NSGlassEffectView` (Liquid Glass) on macOS 26 and later; `NSVisualEffectView` with the `apple_role` material before, or always with `NativeMaterial::Frosted` |
    # | iOS | `UIVisualEffectView` with `UIGlassEffect` on iOS 26 and later; `UIBlurEffect` in the style matching `thickness` before, or always with `NativeMaterial::Frosted` |
    # | Linux | a translucent solid fill with the same edge (GTK CSS has no `backdrop-filter`) |
    #
    # The blur, saturation and brightness numbers are web-only (design guide,
    # section 5): Apple platforms draw their fixed system materials, which
    # already blur, saturate and lift. The window server composites the
    # material on Apple platforms and the compositor on the web, so the main
    # thread does nothing per frame.
    #
    # Timing: the material fades in with its view over `duration-fast`
    # (150 ms) on `ease-out`. Under Reduce Motion the fade is the 100 ms
    # cross-fade. It has no other motion and changes with no control state.
    struct FrostedMaterial < UI::Effect
      runs_on :render_server

      # What Apple platforms draw.
      enum NativeMaterial
        # Liquid Glass on macOS 26 and iOS 26 and later, the frosted
        # material before.
        SystemDefault
        # The frosted material on every OS version: the closest match to the
        # web's blur.
        Frosted
      end

      # The web brightness range: below 0.8 the panel reads as a shadow,
      # above 1.4 the backdrop washes out.
      BRIGHTNESS_RANGE = 0.8..1.4

      # The material's thickness: its blur radius, fill opacity and
      # saturation on the web (`UI::DesignTokens::Material`), and its blur
      # style on iOS before 26.
      getter thickness : DesignTokens::ThicknessStep
      # The web's `brightness()` lift; nil takes the thickness step's token
      # (1 + its `luminance`). Web-only: Apple materials lift by themselves.
      getter brightness : Float64?
      # Whether the material carries its faint 1 px edge.
      getter? has_edge : Bool
      getter native_material : NativeMaterial
      # The `NSVisualEffectView` material on macOS before 26 (and with
      # `NativeMaterial::Frosted`). `SystemResolved` takes `Popover`.
      getter apple_role : DesignTokens::AppleSemantic
      getter motion : UI::Motion

      def initialize(@thickness : DesignTokens::ThicknessStep = DesignTokens::ThicknessStep::Regular,
                     @brightness : Float64? = nil, @has_edge : Bool = true,
                     @native_material : NativeMaterial = NativeMaterial::SystemDefault,
                     @apple_role : DesignTokens::AppleSemantic = DesignTokens::AppleSemantic::Popover,
                     @motion : UI::Motion = UI::Motion.default)
        if lift = @brightness
          unless BRIGHTNESS_RANGE.includes?(lift)
            raise InvalidOptionError.new("FrostedMaterial brightness must be #{BRIGHTNESS_RANGE.begin} to #{BRIGHTNESS_RANGE.end}, got #{lift}")
          end
        end
      end

      def web_attributes : UI::Effect::WebAttributes
        step_key = FrostedMaterial.css_step_key(thickness)
        lift = brightness
        UI::Effect::WebAttributes.new("frosted-material", [
          UI::Effect::CustomProperty.new("--ap-frost-blur", "var(--ap-material-blur-#{step_key})"),
          UI::Effect::CustomProperty.new("--ap-frost-saturate", "var(--ap-material-saturation-#{step_key})"),
          UI::Effect::CustomProperty.new("--ap-frost-brightness", lift ? lift.round(3).to_s : "var(--ap-material-brightness-#{step_key})"),
          UI::Effect::CustomProperty.new("--ap-frost-fill", "var(--ap-material-opacity-#{step_key})"),
          UI::Effect::CustomProperty.new("--ap-frost-edge-width", has_edge? ? "1px" : "0px"),
        ])
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          x1, y1, x2, y2 = motion.ease_out.control_points
          LibSwiftKitFrostedMaterial.apsk_effect_frosted_material_attach(layer, thickness.value, native_material.value,
            apple_role.value, has_edge? ? 1 : 0, motion.duration_fast.total_seconds, x1, y1, x2, y2,
            motion.duration_reduced_motion.total_seconds)
        {% end %}
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::CrossFade
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "a translucent solid fill in the panel color with the same 1 px edge; nothing behind it is blurred",
          gtk_technique: "GTK CSS has no backdrop-filter: keep the solid fill. A custom widget could snapshot what is behind it and push gtk_snapshot_push_blur, at the cost of a full re-render per frame")
      end

      # The custom-property segment of a thickness step
      # (`--ap-material-blur-ultra-thin`).
      def self.css_step_key(step : DesignTokens::ThicknessStep) : String
        step.to_key.tr("_", "-")
      end
    end
  end
end
