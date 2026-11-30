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
      # carries in `data-ap-effect` stay first; a name is written once. When
      # every effect on the view keeps running under Reduce Motion
      # (`ReducedMotionForm::Continue`, a spinner), the element is marked
      # `data-ap-reduced-motion="continue"`, so the base layer leaves its
      # animation running; any other effect runs once, in 100 ms.
      def self.apply_effects(element : Components::Elements::HTMLElement, view : UI::View) : Nil
        return unless view.has_effects?

        list_of_effect_names = (element["data-ap-effect"] || "").split(' ', remove_empty: true)
        keeps_running_under_reduced_motion = true
        view.each_effect do |effect|
          keeps_running_under_reduced_motion = false unless effect.reduced_motion_form.continue?
          attributes = effect.web_attributes
          list_of_effect_names << attributes.effect_name unless list_of_effect_names.includes?(attributes.effect_name)
          attributes.list_of_custom_properties.each do |custom_property|
            element.add_style(custom_property.to_css)
          end
        end
        element.set_attribute("data-ap-effect", list_of_effect_names.join(' '))
        element.set_attribute("data-ap-reduced-motion", "continue") if keeps_running_under_reduced_motion
      end
    end
  end
end
