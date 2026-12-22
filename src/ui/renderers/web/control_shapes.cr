# The web renderer's visits for the control-shape styles (BUILD_PLAN C6b):
# the connected and gliding segmented controls, the split button and the
# expressive switch. Each writes plain form elements (radio inputs, buttons,
# a checkbox, a popover) with `data-ap-*` hooks; `public/css/ap-effects.css`
# draws every shape, state and motion, so none of them needs script.

module UI
  module Web
    class Renderer < UI::PlatformVisitor
      # Ids the renderer makes up for elements that must point at each other
      # (a radio group's name, a popover's id), numbered in render order so
      # the same tree always renders the same HTML.
      @generated_id_count = 0

      private def next_generated_id(prefix : String) : String
        @generated_id_count += 1
        "#{prefix}-#{@generated_id_count}"
      end

      # The connected (survey row 17) and gliding (row 55) segmented
      # controls: one radio input per segment inside its label, so the
      # selection, the arrow keys and the accessibility come from the
      # browser. The gliding style adds one indicator the CSS anchors to the
      # checked segment.
      private def visit_drawn_segmented_control(view : UI::SegmentedControl) : Nil
        el = Components::Elements::Div.new
        el.set_attribute("role", "radiogroup")
        el.set_attribute("data-component", "segmented-control")
        el.set_attribute("data-ap-segmented-style", view.style.connected? ? "connected" : "gliding")
        if label = view.accessibility_label
          el.set_attribute("aria-label", label)
        end
        group_name = view.id.try { |id| id unless @rendered_ids.includes?(id) } || next_generated_id("ap-segments")
        if view.style.gliding?
          indicator = Components::Elements::Span.new
          indicator.set_attribute("data-ap-segment-indicator", "")
          indicator.set_attribute("aria-hidden", "true")
          el.add_child(indicator)
        end
        view.segments.each_with_index do |segment, index|
          piece = Components::Elements::Label.new
          piece.set_attribute("data-ap-segment", "")
          input = Components::Elements::Input.new
          input.set_attribute("type", "radio")
          input.set_attribute("name", group_name)
          input.set_attribute("value", index.to_s)
          input.set_attribute("checked", "checked") if index == view.selected_index
          piece.add_child(input)
          text = Components::Elements::Span.new
          text << segment
          piece.add_child(text)
          piece.add_style("min-height: #{@design_tokens.touch_target_minimum_px}px")
          el.add_child(piece)
        end
        apply_common_styles(el, view)
        push_element(el)
      end

      # The split button (survey row 16): a pill of two buttons followed by
      # its popover menu. The CSS anchors the menu under the pill, flips it
      # to stay on screen, turns the chevron over and rounds the menu half
      # while the menu is open (`:has(+ :popover-open)`).
      def visit(view : UI::SplitButton)
        wrapper = Components::Elements::Div.new
        wrapper.set_attribute("data-component", "split-button")
        menu_id = view.id.try { |id| "#{id}-menu" } || next_generated_id("ap-split-menu")
        # A dashed ident takes letters, digits, `-` and `_` only; the element
        # keeps its real id.
        anchor_name = "--#{menu_id.gsub(/[^A-Za-z0-9_-]/, "_")}"

        pill = Components::Elements::Div.new
        pill.set_attribute("data-ap-split", "")
        pill.add_style("anchor-name: #{anchor_name}")

        primary = Components::Elements::Button.new(type: "button")
        primary.set_attribute("data-ap-split-part", "primary")
        primary << view.label
        primary.set_attribute("data-action", "click") if view.on_tap
        if label = view.accessibility_label
          primary.set_attribute("aria-label", label)
        end
        pill.add_child(primary)

        opener = Components::Elements::Button.new(type: "button")
        opener.set_attribute("data-ap-split-part", "menu")
        opener.set_attribute("popovertarget", menu_id)
        opener.set_attribute("aria-haspopup", "menu")
        opener.set_attribute("aria-label", view.menu_accessibility_label)
        chevron = Components::Elements::Span.new
        chevron.set_attribute("data-ap-chevron", "")
        chevron.set_attribute("aria-hidden", "true")
        opener.add_child(chevron)
        pill.add_child(opener)
        wrapper.add_child(pill)

        menu = Components::Elements::Div.new
        menu.set_attribute("id", menu_id)
        menu.set_attribute("popover", "auto")
        menu.set_attribute("role", "menu")
        menu.set_attribute("data-ap-split-menu", "")
        menu.add_style("position-anchor: #{anchor_name}")
        view.list_of_items.each do |item|
          entry = Components::Elements::Button.new(type: "button")
          entry.set_attribute("role", "menuitem")
          entry.set_attribute("data-action", "click") if item.action
          entry.set_attribute("data-destructive", "true") if item.is_destructive
          entry << item.label
          menu.add_child(entry)
        end
        wrapper.add_child(menu)

        apply_common_styles(wrapper, view)
        push_element(wrapper)
      end

      # The expressive switch (survey row 47): a checkbox drawn as a track
      # with a thumb that has three sizes. The row is a `<label>`, so the
      # whole row is the 44-point hit area while the track keeps its
      # 52 × 32 size.
      private def visit_expressive_toggle(view : UI::Toggle) : Nil
        el = Components::Elements::Label.new
        el.set_attribute("data-component", "toggle")
        el.add_style("display: inline-flex; align-items: center; gap: 8px; min-height: #{@design_tokens.touch_target_minimum_px}px; cursor: pointer")
        apply_common_styles(el, view)
        unless view.label.empty?
          text = Components::Elements::Span.new
          text << view.label
          el.add_child(text)
        end
        input = Components::Elements::Input.new
        input.set_attribute("type", "checkbox")
        input.set_attribute("role", "switch")
        input.set_attribute("data-ap-toggle-style", "expressive")
        input.set_attribute("checked", "checked") if view.is_on
        input.set_attribute("disabled", "disabled") if view.disabled
        if label = view.accessibility_label
          input.set_attribute("aria-label", label)
        end
        el.add_child(input)
        push_element(el)
      end
    end
  end
end
