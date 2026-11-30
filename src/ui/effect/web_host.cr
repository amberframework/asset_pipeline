# The web half of the effect seam: writes each effect's name into the
# element's `data-ap-effect` list and its custom properties into the inline
# style. The CSS and the web runtime (`ap-controls.js`) do the rest.

require "../../components/elements/base/html_element"

module UI
  abstract struct Effect
    # Applies a view's effects to its rendered HTML element. The web renderer
    # calls this once per view, last in `apply_common_styles`.
    module WebHost
      # Writes the effects of *view* onto *element*. Names an element already
      # carries in `data-ap-effect` stay first; a name is written once. The
      # element is marked `data-ap-reduced-motion="continue"`, so the base
      # layer leaves its animation running, only when every effect name it
      # carries keeps running under Reduce Motion
      # (`ReducedMotionForm::Continue`, a spinner). That counts the names the
      # renderer wrote for the element's own motion (a toast, a sheet) as
      # well as the view's effects; a name not marked "continue" runs once,
      # in 100 ms. An effect with no motion (`Unchanged`, a pointer shape)
      # neither marks the element nor clears the mark; it is written after
      # the view's other effects, so it never hides them.
      def self.apply_effects(element : Components::Elements::HTMLElement, view : UI::View) : Nil
        return unless view.has_effects?
        list_of_effects = view.list_of_effects
        check_pseudo_elements(list_of_effects)
        list_of_still_effects, list_of_moving_effects = list_of_effects.partition(&.reduced_motion_form.unchanged?)
        list_of_moving_effects.each { |effect| apply_effect(element, effect) }
        list_of_still_effects.each { |effect| apply_effect(element, effect) }
      end

      # Raises `UI::Effect::ConflictingWebEffectsError` when the effects one
      # element will carry cannot all show on the web: two draw on the same
      # pseudo-element, or one draws past the element's box while another
      # clips the element to it. A renderer that writes a view's own effect
      # with `apply_effect` passes that effect first, then the view's added
      # effects.
      def self.check_pseudo_elements(list_of_effects : Array(UI::Effect)) : Nil
        claimed = {} of UI::Effect::PseudoElement => String
        list_of_effects.each do |effect|
          attributes = effect.web_attributes
          pseudo_element = attributes.pseudo_element
          next if pseudo_element.neither?
          if earlier = claimed[pseudo_element]?
            raise UI::Effect::ConflictingWebEffectsError.new(
              "#{earlier} and #{attributes.effect_name} both draw on ::#{pseudo_element.to_s.downcase} on the web; put one on a child view")
          end
          claimed[pseudo_element] = attributes.effect_name
        end
        list_of_attributes = list_of_effects.map(&.web_attributes)
        clipping = list_of_attributes.find(&.clips_host?)
        drawing_past = list_of_attributes.find(&.draws_past_host?)
        if clipping && drawing_past
          raise UI::Effect::ConflictingWebEffectsError.new(
            "#{drawing_past.effect_name} draws past the element's box, which #{clipping.effect_name} clips on the web; put #{drawing_past.effect_name} on a parent view")
        end
      end

      # Writes one *effect* onto *element*. A view drawn from several
      # elements (a status dot beside its label) uses it to put an effect on
      # the element it belongs to. The element keeps
      # `data-ap-reduced-motion="continue"` only while every effect name on it
      # (the renderer's and the effects') keeps running under Reduce Motion;
      # an `Unchanged` effect leaves the mark as it was, so write it last.
      def self.apply_effect(element : Components::Elements::HTMLElement, effect : UI::Effect) : Nil
        attributes = effect.web_attributes
        list_of_effect_names = (element["data-ap-effect"] || "").split(' ', remove_empty: true)
        form = effect.reduced_motion_form
        was_marked_continue = element["data-ap-reduced-motion"] == "continue"
        every_earlier_effect_keeps_running = list_of_effect_names.empty? || was_marked_continue
        keeps_running_under_reduced_motion = form.unchanged? ? was_marked_continue : every_earlier_effect_keeps_running && form.continue?
        list_of_effect_names << attributes.effect_name unless list_of_effect_names.includes?(attributes.effect_name)
        attributes.list_of_custom_properties.each do |custom_property|
          element.add_style(custom_property.to_css)
        end
        attributes.list_of_data_attributes.each do |data_attribute|
          element.set_attribute(data_attribute.attribute_name, data_attribute.attribute_value)
        end
        element.set_attribute("data-ap-effect", list_of_effect_names.join(' '))
        if keeps_running_under_reduced_motion
          element.set_attribute("data-ap-reduced-motion", "continue")
        else
          element.remove_attribute("data-ap-reduced-motion")
        end
      end
    end
  end
end
