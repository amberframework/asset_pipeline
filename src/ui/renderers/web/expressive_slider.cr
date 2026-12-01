# The web renderer's expressive slider (effect survey row 62, BUILD_PLAN
# C6c): two tracks and a handle on a rail, placed from one custom property,
# `--ap-slider-value` (a percentage), with a real range input laid over
# them at opacity 0, so the keyboard, the pointer and screen readers work
# as on any range input. `public/css/ap-effects.css` draws every state and
# motion; `public/js/ap-controls.js` copies the input's value into the
# custom property.

module UI
  module Web
    class Renderer < UI::PlatformVisitor
      private def visit_expressive_slider(view : UI::Slider) : Nil
        el = Components::Elements::Div.new
        el.set_attribute("data-component", "slider")
        el.add_style("display: flex; align-items: center; gap: 8px")
        apply_common_styles(el, view)
        unless view.label.empty?
          text = Components::Elements::Span.new
          text << view.label
          el.add_child(text)
        end

        slider = Components::Elements::Div.new
        slider.set_attribute("data-ap-slider-style", "expressive")
        slider.set_attribute("data-ap-slider-stepped", "") if view.step > 0
        slider.add_style("--ap-slider-value: #{expressive_slider_percent(view)}%")
        # The rail is inset by half the handle's width; the tracks and the
        # handle are placed on it.
        rail = Components::Elements::Span.new
        rail.set_attribute("data-ap-slider-rail", "")
        rail.set_attribute("aria-hidden", "true")
        {"active", "inactive"}.each do |part|
          track = Components::Elements::Span.new
          track.set_attribute("data-ap-slider-track", part)
          rail.add_child(track)
        end
        handle = Components::Elements::Span.new
        handle.set_attribute("data-ap-slider-handle", "")
        rail.add_child(handle)
        slider.add_child(rail)

        input = Components::Elements::Input.new
        input.set_attribute("type", "range")
        input.set_attribute("min", view.minimum.to_s)
        input.set_attribute("max", view.maximum.to_s)
        input.set_attribute("value", view.value.to_s)
        input.set_attribute("step", view.step > 0 ? view.step.to_s : "any")
        input.set_attribute("disabled", "disabled") if view.disabled?
        if name = view.accessibility_label || (view.label.empty? ? nil : view.label)
          input.set_attribute("aria-label", name)
        end
        slider.add_child(input)
        el.add_child(slider)
        push_element(el)
      end

      # Where the value sits between the ends, as a percentage with three
      # decimals (the same rounding `ap-controls.js` writes).
      private def expressive_slider_percent(view : UI::Slider) : String
        span = view.maximum - view.minimum
        return "0" unless span > 0
        fraction = ((view.value - view.minimum) / span).clamp(0.0, 1.0)
        (fraction * 100).round(3).to_s
      end
    end
  end
end
