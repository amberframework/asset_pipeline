# The web renderer's visit for the floating label text field (BUILD_PLAN
# C6c, survey row 11). It writes a plain `<input>` and its `<label for>`
# inside a field box, and the message line under the box;
# `public/css/ap-effects.css` floats the label and grows the underline, so
# the field needs no script.

module UI
  module Web
    class Renderer < UI::PlatformVisitor
      # The floating label field: the field box holds the input (its
      # placeholder a single space, so `:placeholder-shown` tells an empty
      # field from a filled one) and the label, which the CSS floats on
      # `:focus-within` and while the field holds text. The message line
      # under the box is the input's `aria-describedby` while the field has
      # an error, and the place ap-controls.js writes an error it shows
      # (`data-ap-error-for`).
      private def visit_floating_label_field(view : UI::TextField) : Nil
        wrapper = Components::Elements::Div.new
        wrapper.set_attribute("data-component", "text-field")
        wrapper.set_attribute("data-ap-text-field-style", "floating-label")
        apply_common_styles(wrapper, view)

        view_id = view.id
        input_id = view_id ? "#{view_id}-input" : next_generated_id("ap-field")
        message_id = "#{input_id}-message"

        box = Components::Elements::Div.new
        box.set_attribute("data-ap-field-box", "")
        input = Components::Elements::Input.new
        input.set_attribute("id", input_id)
        write_text_input_attributes(input, view)
        input.set_attribute("placeholder", " ")
        input.set_attribute("data-ap-error-for", message_id)
        if label = view.accessibility_label
          input.set_attribute("aria-label", label)
        end
        apply_font_styles(box, view.font)
        input.add_style("color: #{color_css(view.text_color, default_token: "var(--ap-color-text-primary)")}") # secret-scan-gate:allow

        message = Components::Elements::P.new
        message.set_attribute("id", message_id)
        message.set_attribute("class", "ap-control-message")
        message.set_attribute("role", "alert")
        if error_text = view.error_message
          input.set_attribute("aria-invalid", "true")
          input.set_attribute("aria-describedby", message_id)
          message << error_text
        else
          message.set_attribute("hidden", "hidden")
        end

        field_label = Components::Elements::Label.new
        field_label.set_attribute("for", input_id)
        field_label << view.placeholder

        box.add_child(input)
        box.add_child(field_label)
        wrapper.add_child(box)
        wrapper.add_child(message)
        push_element(wrapper)
      end
    end
  end
end
