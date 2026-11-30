# The web renderer's parts of the surfaces wave (BUILD_PLAN C5): the avatar
# visit, the corner shape value, and the helper that writes one effect onto
# an element a visit builds for itself. The rules these elements key off are
# generated with the design tokens (`UI::DesignTokens::WebGenerator`).

module UI
  module Web
    class Renderer < UI::PlatformVisitor
      def visit(view : UI::Avatar)
        frame = Components::Elements::Span.new
        frame.set_attribute("data-component", "avatar")
        frame.set_attribute("role", "img")
        frame.set_attribute("aria-label", view.accessibility_label || view.initials)
        diameter = UI::Effects.css_px(view.diameter)
        frame.add_style("position: relative; display: inline-grid; place-items: center; flex: none; overflow: hidden; " \
                        "width: #{diameter}; height: #{diameter}; border-radius: 50%; corner-shape: round; " \
                        "background: #{UI::Effects.css_rgb(view.initials_fill)}; color: #fff; " \
                        "font-size: #{UI::Effects.css_px((view.diameter * 0.4).round(1))}; font-weight: 600; line-height: 1")

        letters = Components::Elements::Span.new
        letters.set_attribute("aria-hidden", "true")
        letters.add_child(view.initials)
        frame.add_child(letters)

        if view.has_image?
          photo = Components::Elements::Img.new
          photo.set_attribute("src", view.image_source)
          photo.set_attribute("alt", "")
          photo.set_attribute("loading", "lazy")
          photo.set_attribute("decoding", "async")
          photo.set_attribute("data-ap-avatar-photo", "")
          crop = view.face_crop
          if crop && view.crop_mode.face_aware?
            photo.set_attribute("data-ap-avatar-crop", crop.origin.face? ? "face" : "center")
            photo.add_style(crop.web_image_style)
          else
            photo.set_attribute("data-ap-avatar-crop", "center")
            photo.add_style("position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; object-position: 50% 50%")
          end
          frame.add_child(photo)
        end

        apply_common_styles(frame, view)
        push_element(frame)
      end

      # The CSS `corner-shape` value for a view: its own shape, or the
      # app-wide token (`--ap-corner-shape`) when it has none.
      private def corner_shape_css(shape : UI::CornerShape?) : String
        shape ? shape.css_keyword : "var(--ap-corner-shape)"
      end

      # The CSS `corner-shape` value for a view's rounded corners: its own
      # shape, `round` for a circle or capsule (`UI::CornerShape.for_view`),
      # else the app-wide token.
      private def view_corner_shape_css(view : UI::View) : String
        shape = view.corner_shape
        return shape.css_keyword if shape
        circular = UI::CornerShape.for_view(view, UI::CornerShape::Squircle).round?
        circular ? UI::CornerShape::Round.css_keyword : "var(--ap-corner-shape)"
      end

      # Writes *effect* onto an element a visit builds for itself (not the
      # view's own element), the way `UI::Effect::WebHost` writes a view's
      # effects: its name into `data-ap-effect`, its custom properties into
      # the inline style.
      private def write_effect_attributes(element : Components::Elements::HTMLElement, effect : UI::Effect) : Nil
        attributes = effect.web_attributes
        list_of_effect_names = (element["data-ap-effect"] || "").split(' ', remove_empty: true)
        list_of_effect_names << attributes.effect_name unless list_of_effect_names.includes?(attributes.effect_name)
        element.set_attribute("data-ap-effect", list_of_effect_names.join(' '))
        attributes.list_of_custom_properties.each { |custom_property| element.add_style(custom_property.to_css) }
      end
    end
  end
end
