# Defines `UI::Effect`, the seam every visual effect plugs into: shimmer,
# stroke draw, value roll and the rest of the effect library, in this shard
# and in any shard that depends on it.
#
# A view carries its effects in `UI::View#each_effect`; a builder adds
# one with `UI::View#with_effect`. The web renderer writes each view's effects
# last in `apply_common_styles`; the AppKit and UIKit renderers attach them
# after every visit (`UI::Effect::NativeRendererHook`). Each effect does its
# own platform work, so a new effect type (core or from another shard) needs
# no renderer change.

module UI
  # One visual effect applied to a view: a typed value that knows how to
  # draw itself on each platform.
  #
  # A concrete effect is a struct that subclasses `UI::Effect`, declares
  # where it runs with `runs_on`, carries its options as typed getters, and
  # implements the four platform methods:
  #
  # ```
  # struct UI::Effects::SweepingShimmer < UI::Effect
  #   runs_on :render_server
  #
  #   getter band_width_fraction : Float64
  #
  #   def initialize(@band_width_fraction : Float64 = 0.3)
  #   end
  #
  #   def web_attributes : UI::Effect::WebAttributes
  #     UI::Effect::WebAttributes.new("sweeping-shimmer", [
  #       UI::Effect::CustomProperty.new("--ap-shimmer-band", "#{(band_width_fraction * 100).round}%"),
  #     ])
  #   end
  #
  #   def attach_native(layer : Void*) : Nil
  #     {% if flag?(:macos) || flag?(:ios) %}
  #       LibShimmerEffect.apsk_effect_sweeping_shimmer_attach(layer, band_width_fraction)
  #     {% end %}
  #   end
  #
  #   def reduced_motion_form : UI::Effect::ReducedMotionForm
  #     UI::Effect::ReducedMotionForm::Stop
  #   end
  #
  #   def linux_fallback : UI::Effect::LinuxFallback
  #     UI::Effect::LinuxFallback.new(
  #       static_look: "the control's resting fill, with no band",
  #       gtk_technique: "a GtkSnapshot linear gradient moved by an AdwTimedAnimation")
  #   end
  # end
  #
  # view.with_effect(UI::Effects::SweepingShimmer.new(band_width_fraction: 0.25))
  # ```
  #
  # Effects are values: two effects of the same type with equal options are
  # equal, which is how `UI::MountedScreen` knows an effect did not change.
  abstract struct Effect
    # Where an effect's per-frame work happens once it has started. The
    # performance gate reads this declaration: a `RenderServer` effect must
    # hold no per-frame callback in its Swift code, and a `MainThread`
    # effect ships only if it passes the per-frame cost check.
    enum RunsOn
      # Core Animation's render server on Apple platforms, the compositor on
      # the web: the main thread does no work per frame.
      RenderServer
      # The main thread does work every frame (a display link, a scroll
      # listener, a per-frame layout pass).
      MainThread
    end

    # What an effect does when the person turns on Reduce Motion (macOS,
    # iOS) or `prefers-reduced-motion` (web). Deadlines and budgets stay the
    # same; only the motion changes (design guide, section 1.6).
    enum ReducedMotionForm
      # Moves, scales and springs become a 100 ms cross-fade.
      CrossFade
      # A shimmer, pulse or loop stops and the effect shows its static look.
      Stop
      # The motion keeps running because it carries meaning (a spinner).
      Continue
      # The effect has no motion (a pointer shape), so Reduce Motion changes
      # nothing. It neither keeps the element's motion running nor stops it:
      # the element follows its other effects and the base layer.
      Unchanged
    end

    # The control state a native effect is sent (design guide, section 1.1).
    # The values are the C ABI shared with SwiftKit's `APSKEffectState`, so
    # they never change order. On macOS and iOS the control itself sends
    # them: hover from a tracking area on the view, pressed and focus from
    # the AppKit controls, disabled and the action phases from the control's
    # state, and revert when a value control moves back after a failure.
    enum ControlState
      Rest     = 0
      Hover    = 1
      Pressed  = 2
      Focus    = 3
      Disabled = 4
      Pending  = 5
      Busy     = 6
      Success  = 7
      Error    = 8
      Revert   = 9
    end

    # Raised when an effect builds web attributes that could break out of
    # the `data-ap-effect` attribute or the inline style they are written to.
    class InvalidWebAttributeError < ArgumentError
    end

    # One CSS custom property an effect sets on its element, for example
    # `--ap-shimmer-band: 30%`. The property name must start with `--ap-`,
    # and the value may hold only the characters CSS values need (letters,
    # digits, spaces and `. , % ( ) / # + - _ *`), so neither can close the
    # declaration or the attribute.
    struct CustomProperty
      PROPERTY_NAME_PATTERN = /\A--ap-[a-z0-9]+(?:-[a-z0-9]+)*\z/
      CSS_VALUE_PATTERN     = /\A[A-Za-z0-9 .,%()\/#+\-_*]+\z/

      getter property_name : String
      getter css_value : String

      def initialize(@property_name : String, @css_value : String)
        unless PROPERTY_NAME_PATTERN.matches?(@property_name)
          raise InvalidWebAttributeError.new("effect custom property #{@property_name.inspect} must look like --ap-name-in-kebab-case")
        end
        unless CSS_VALUE_PATTERN.matches?(@css_value)
          raise InvalidWebAttributeError.new("effect custom property #{@property_name} has a value with characters CSS values do not need: #{@css_value.inspect}")
        end
      end

      # The declaration as it goes into an inline style.
      def to_css : String
        "#{property_name}: #{css_value}"
      end
    end

    # One `data-ap-*` attribute an effect sets on its element, for an option
    # the effect's CSS selects on (CSS cannot select on a custom property),
    # for example `data-ap-loop-after="busy"`. The name must start with `data-ap-`
    # and the value must be kebab-case, so neither can break out of the
    # attribute.
    struct DataAttribute
      ATTRIBUTE_NAME_PATTERN  = /\Adata-ap-[a-z0-9]+(?:-[a-z0-9]+)*\z/
      ATTRIBUTE_VALUE_PATTERN = /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/
      # Attributes the web renderer and the web runtime own; an effect may
      # not set them.
      LIST_OF_RESERVED_NAMES = {"data-ap-effect", "data-ap-state", "data-ap-control", "data-ap-action"}

      getter attribute_name : String
      getter attribute_value : String

      def initialize(@attribute_name : String, @attribute_value : String)
        unless ATTRIBUTE_NAME_PATTERN.matches?(@attribute_name)
          raise InvalidWebAttributeError.new("effect data attribute #{@attribute_name.inspect} must look like data-ap-name-in-kebab-case")
        end
        if LIST_OF_RESERVED_NAMES.includes?(@attribute_name)
          raise InvalidWebAttributeError.new("effect data attribute #{@attribute_name} belongs to the web renderer and runtime, not to an effect")
        end
        unless ATTRIBUTE_VALUE_PATTERN.matches?(@attribute_value)
          raise InvalidWebAttributeError.new("effect data attribute #{@attribute_name} needs a kebab-case value, got #{@attribute_value.inspect}")
        end
      end
    end

    # What the web renderer writes for one effect: its name in the
    # element's `data-ap-effect` list, its custom properties in the
    # element's inline style, and its `data-ap-*` option attributes. The
    # effect's CSS keys off `[data-ap-effect~="name"]`; an effect that needs
    # script registers under the same name with the web runtime's
    # `registerEffect`.
    # The pseudo-element an effect's CSS draws on. One element has one of
    # each, so two effects on one view must not claim the same one.
    enum PseudoElement
      Neither
      Before
      After
    end

    # Raised when two effects on one view need the same pseudo-element on the
    # web, where they would overwrite each other.
    class ConflictingWebEffectsError < ArgumentError
    end

    struct WebAttributes
      EFFECT_NAME_PATTERN = /\A[a-z][a-z0-9]*(?:-[a-z0-9]+)*\z/

      getter effect_name : String
      getter list_of_custom_properties : Array(CustomProperty)
      getter list_of_data_attributes : Array(DataAttribute)
      # The pseudo-element the effect's CSS draws on, if any.
      getter pseudo_element : PseudoElement
      # True when the effect's CSS clips the element to its box
      # (`overflow: hidden` or a mask), as the shimmer and flow do.
      getter? clips_host : Bool
      # True when the effect draws past the element's box, as the pulse
      # ring's growing copy does.
      getter? draws_past_host : Bool

      def initialize(@effect_name : String, @list_of_custom_properties : Array(CustomProperty) = [] of CustomProperty,
                     @list_of_data_attributes : Array(DataAttribute) = [] of DataAttribute,
                     @pseudo_element : PseudoElement = PseudoElement::Neither,
                     @clips_host : Bool = false, @draws_past_host : Bool = false)
        unless EFFECT_NAME_PATTERN.matches?(@effect_name)
          raise InvalidWebAttributeError.new("effect name #{@effect_name.inspect} must be kebab-case, for example \"sweeping-shimmer\"")
        end
      end
    end

    # How an effect looks in a native Linux app. asset_pipeline has no GTK
    # renderer yet, so this is documentation that the catalog prints: the
    # static look the control keeps, and the GTK technique to build the
    # motion with once a GTK renderer exists.
    record LinuxFallback, static_look : String, gtk_technique : String

    # One effect type and the place it declared it runs, as the performance
    # gate and the catalog list them.
    record Declaration, effect_type_name : String, runs_on : RunsOn

    # Declares where this effect type's per-frame work runs: `:render_server`
    # or `:main_thread`. Every concrete effect type must call it once in its
    # class body; the build fails otherwise. It is a declaration the gates
    # read, not a runtime setting.
    macro runs_on(site)
      {% list_of_sites = {render_server: "RenderServer", main_thread: "MainThread"} %}
      {% unless site.is_a?(SymbolLiteral) && list_of_sites[site.id.symbolize] %}
        {% site.raise "runs_on takes :render_server or :main_thread, not #{site}" %}
      {% end %}
      # Where this effect type runs, as declared with `runs_on`.
      RUNS_ON = ::UI::Effect::RunsOn::{{ list_of_sites[site.id.symbolize].id }}

      # Where this effect type runs, as declared with `runs_on`.
      def self.runs_on : ::UI::Effect::RunsOn
        RUNS_ON
      end
    end

    macro inherited
      {% unless @type.abstract? %}
        macro finished
          \{% unless @type.has_constant?("RUNS_ON") %}
            \{% raise "#{@type} must declare where it runs: add `runs_on :render_server` or `runs_on :main_thread` to its class body" %}
          \{% end %}
        end
      {% end %}
    end

    # Where this effect runs, as its type declared with `runs_on`.
    def runs_on : RunsOn
      self.class.runs_on
    end

    # Every concrete effect type in the program and where it runs, in
    # definition order. The performance gate and the catalog read this list.
    def self.list_of_declarations : Array(Declaration)
      {% begin %}
        [
          {% for effect_type in @type.all_subclasses.reject(&.abstract?) %}
            Declaration.new({{ effect_type.name.stringify }}, {{ effect_type }}.runs_on),
          {% end %}
        ] of Declaration
      {% end %}
    end

    # The `data-ap-effect` name and the CSS custom properties the web
    # renderer writes for this effect.
    abstract def web_attributes : WebAttributes

    # Attaches this effect to *layer*, the `CALayer` behind the rendered
    # view, by calling the effect's own `@_cdecl` Swift entry point. Called
    # on the main thread by the AppKit and UIKit renderers. The Swift side
    # keeps the effect alive for as long as the layer lives, so nothing is
    # returned and nothing needs releasing.
    abstract def attach_native(layer : Void*) : Nil

    # This effect's Reduce Motion behavior.
    abstract def reduced_motion_form : ReducedMotionForm

    # This effect's documented static look on a native Linux app.
    abstract def linux_fallback : LinuxFallback
  end

  # The namespace of the effect types this shard ships. Another shard puts
  # its own effects in its own namespace and subclasses `UI::Effect` the same
  # way.
  module Effects
  end
end

require "./effect/native_host"
require "./effect/web_host"
require "./effect/unsupported_host"
require "./effect/structural_check"
require "./effects/*"
