require "./busy_loop"
require "./control_shapes_bridge"

module UI
  module Effects
    # A filled button that looks lit from above (survey row 36): a soft
    # gradient fill, a line of light on its top edge, a shade on its bottom
    # edge, a tight contact shadow and a glow in the button's own color. On
    # press the light flips: the highlight and glow go, an inner shadow
    # presses in, and the button sinks 1 point.
    #
    # ```
    # UI::Button.new("Get started").with_effect(UI::Effects::LitButton.new)
    # UI::Button.new("Buy").with_effect(UI::Effects::LitButton.new(color: UI::Color.new(r: 0.36, g: 0.36, b: 0.94)))
    # ```
    #
    # Timing: the pressed look lands in the first frame with no motion (the
    # timing table's press-in color row), and the 1-point sink starts in the
    # same frame on `spring-interactive`. The release fades the light back
    # over `duration-fast` on `ease-out`, and the sink springs back on
    # `spring-snappy`. Under Reduce Motion the button does not sink; the
    # light still flips, and the release is a 100 ms cross-fade.
    #
    # On macOS the AppKit button hands its surface to the effect: the button
    # keeps its size and title, and the effect draws the fill under the
    # title. A view that cannot hand over its surface (a SwiftUI-hosted
    # button, iOS) gets the outer light only: the contact shadow and the
    # glow, which flatten on press.
    struct LitButton < UI::Effect
      runs_on :render_server

      CORNER_RADIUS_RANGE = 0.0..32.0

      # The button's fill; nil uses the brand color on the web and the
      # accent color natively.
      getter color : UI::Color?
      # The corner radius of the lit surface, in points.
      getter corner_radius : Float64
      # The motion tokens the native timing reads.
      getter motion : UI::Motion

      def initialize(@color : UI::Color? = nil, @corner_radius : Float64 = 10.0, @motion : UI::Motion = UI::Motion.default)
        unless CORNER_RADIUS_RANGE.includes?(@corner_radius)
          raise InvalidOptionError.new("LitButton corner_radius must be #{CORNER_RADIUS_RANGE.begin} to #{CORNER_RADIUS_RANGE.end}, got #{@corner_radius}")
        end
      end

      def web_attributes : UI::Effect::WebAttributes
        list_of_custom_properties = [UI::Effect::CustomProperty.new("--ap-lit-radius", "#{corner_radius.round(2)}px")]
        if fill = color
          list_of_custom_properties << UI::Effect::CustomProperty.new("--ap-lit-color", Effects.css_rgb(fill))
        end
        UI::Effect::WebAttributes.new("lit-button", list_of_custom_properties, draws_past_host: true)
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          # The brand color when one is given; the platform accent otherwise
          # (has_color 0, components unused).
          has_color, red, green, blue, alpha = 0, 0.0, 0.0, 0.0, 1.0
          if fill = color
            has_color, red, green, blue, alpha = 1, fill.r, fill.g, fill.b, fill.a
          end
          press_in = motion.spring_interactive
          release = motion.spring_snappy
          x1, y1, x2, y2 = motion.ease_out.control_points
          LibSwiftKitControlShapes.apsk_effect_lit_button_attach(layer,
            has_color, red, green, blue, alpha,
            corner_radius,
            press_in.response_seconds, press_in.damping_fraction,
            release.response_seconds, release.damping_fraction,
            motion.duration_fast.total_seconds, x1, y1, x2, y2,
            motion.duration_reduced_motion.total_seconds)
        {% end %}
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::CrossFade
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "the flat filled button, with no light layers",
          gtk_technique: "GTK CSS: a linear-gradient background with four box-shadow values (two inset), swapped on :active")
      end
    end
  end
end
