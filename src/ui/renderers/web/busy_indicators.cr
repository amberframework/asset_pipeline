# The web renderer's visits for the busy indicators (BUILD_PLAN C4). Each
# writes one accessible element (or a small group) and puts its effect on
# the element the motion belongs to; `public/css/ap-effects.css` draws the
# motion and `public/js/ap-controls.js` does the little script two of them
# need (a marquee's speed, a stagger's child indices).

module UI
  module Web
    class Renderer < UI::PlatformVisitor
      def visit(view : UI::Skeleton)
        el = Components::Elements::Div.new
        el.set_attribute("data-component", "skeleton")
        el.set_attribute("data-shape", view.shape.to_s.downcase)
        el.set_attribute("role", "status")
        el.set_attribute("aria-busy", "true")
        el.set_attribute("aria-label", view.accessibility_label || "Loading")
        el.add_style("display: block; width: #{format_points(view.width)}; max-width: 100%; height: #{format_points(view.displayed_height)}; border-radius: #{format_points(view.placeholder_corner_radius)}; background: #{UI::Effects.css_rgb(view.fill_color)}")
        UI::Effect::WebHost.check_pseudo_elements([view.shimmer.as(UI::Effect)] + view.list_of_effects)
        UI::Effect::WebHost.apply_effect(el, view.shimmer)
        apply_common_styles(el, view)
        push_element(el)
      end

      def visit(view : UI::StatusDot)
        el = Components::Elements::Span.new
        el.set_attribute("data-component", "status-dot")
        el.set_attribute("data-tone", view.tone.to_s.downcase)
        el.set_attribute("role", "status")
        el.add_style("display: inline-flex; align-items: center; gap: #{format_points(view.dot_diameter)}")

        dot = Components::Elements::Span.new
        dot.set_attribute("aria-hidden", "true")
        dot.add_style("display: inline-block; flex: none; width: #{format_points(view.dot_diameter)}; height: #{format_points(view.dot_diameter)}; border-radius: 50%; background: #{UI::Effects.css_rgb(view.tone_color)}")
        if ring = view.pulse_ring
          UI::Effect::WebHost.apply_effect(dot, ring)
        end
        el.add_child(dot)

        text = Components::Elements::Span.new
        text.add_child(view.label)
        el.add_child(text)

        apply_common_styles(el, view)
        push_element(el)
      end

      def visit(view : UI::ThinkingBar)
        el = Components::Elements::Div.new
        el.set_attribute("data-component", "thinking-bar")
        el.set_attribute("role", "progressbar")
        el.set_attribute("aria-busy", "true")
        el.set_attribute("aria-label", view.accessibility_label || "Working")
        el.add_style("display: block; width: #{format_points(view.width)}; max-width: 100%; height: #{format_points(view.height)}; border-radius: #{format_points(view.height / 2.0)}; background: #{UI::Effects.css_rgb(view.track_color)}")
        UI::Effect::WebHost.check_pseudo_elements([view.flowing_gradient.as(UI::Effect)] + view.list_of_effects)
        UI::Effect::WebHost.apply_effect(el, view.flowing_gradient)
        apply_common_styles(el, view)
        push_element(el)
      end

      def visit(view : UI::DotRingLoader)
        el = Components::Elements::Div.new
        el.set_attribute("data-component", "dot-ring-loader")
        el.set_attribute("role", "progressbar")
        el.set_attribute("aria-label", view.accessibility_label || "Loading")
        el.add_style("width: #{format_points(view.diameter)}; height: #{format_points(view.diameter)}; border-radius: 50%; --ap-ring-size: #{format_points(view.diameter)}")
        UI::Effect::WebHost.apply_effect(el, view.dot_ring)
        view.dot_count.times do |index|
          dot = Components::Elements::Span.new
          dot.add_class("ap-dot-ring__dot")
          dot.add_style("--ap-dot-index: #{index}")
          # The dots carry the ring's turn, so the base layer's Reduce Motion
          # switch leaves each one turning (design guide, section 1.6).
          dot.set_attribute("data-ap-reduced-motion", "continue")
          el.add_child(dot)
        end
        apply_common_styles(el, view)
        push_element(el)
      end

      def visit(view : UI::Marquee)
        el = Components::Elements::Div.new
        el.set_attribute("data-component", "marquee")
        el.set_attribute("role", "marquee")
        if label = view.accessibility_label
          el.set_attribute("aria-label", label)
        end
        el.add_style("width: #{format_points(view.width)}; max-width: 100%; height: #{format_points(view.height)}; overflow: hidden; display: flex; align-items: center")

        # Two copies that the track slides by half (`translateX(-50%)`).
        # Markup cannot measure text, so each copy repeats the items until
        # their gaps alone cover the window (`item_rounds_per_copy`): the
        # window then shows text across the whole loop at any font. Only the
        # first round of the first copy reaches assistive technology.
        rounds = view.item_rounds_per_copy
        track = Components::Elements::Div.new
        track.add_class("ap-marquee__track")
        UI::Effect::WebHost.apply_effect(track, view.marquee_scroll)
        2.times do |copy_index|
          copy = Components::Elements::Div.new
          copy.add_class("ap-marquee__copy")
          copy.set_attribute("aria-hidden", "true") if copy_index == 1
          copy.add_style("display: flex; flex: none; align-items: center; gap: #{format_points(view.item_spacing)}; padding-inline-end: #{format_points(view.item_spacing)}")
          rounds.times do |round_index|
            view.list_of_items.each do |item|
              item_el = Components::Elements::Span.new
              item_el.add_style("flex: none; white-space: nowrap")
              item_el.set_attribute("aria-hidden", "true") if copy_index == 0 && round_index > 0
              item_el.add_child(item)
              copy.add_child(item_el)
            end
          end
          track.add_child(copy)
        end
        el.add_child(track)

        apply_common_styles(el, view)
        push_element(el)
      end

      # A length in points as CSS pixels, without a trailing ".0".
      private def format_points(points : Float64) : String
        rounded = points.round(2)
        rounded == rounded.to_i ? "#{rounded.to_i}px" : "#{rounded}px"
      end
    end
  end
end
