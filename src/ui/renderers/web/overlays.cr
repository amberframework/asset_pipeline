# The web renderer's visits for disclosure, overlays and toasts (BUILD_PLAN
# C6a): the accordion and its disclosure sections, the toast with its close
# button, the anchored tooltip, the menu and popover that stay inside the
# window, the share button and the sheet.
#
# Each visit writes plain HTML with a `data-component` name. The motion is
# CSS in `public/css/ap-overlays.css`, timed by the motion tokens; the little
# script some of them need (a toast's countdown, the share call, anchored
# placement where the browser has no CSS anchor positioning) is in
# `public/js/ap-overlays.js`, which registers with `ap-controls.js`.

require "../../../components/elements/interactive/interactive_elements"

module UI
  module Web
    # The shipped icons the overlays draw, inlined from
    # `public/icons/ap-icons.svg` at compile time, so a page needs no sprite
    # URL. The stroke rules come from `ap-overlays.css` (`.ap-icon`).
    module InlineIcon
      {% begin %}
        {% sprite_text = read_file("#{__DIR__}/../../../../public/icons/ap-icons.svg") %}
        # The inner markup of each inlined icon, keyed by its sprite name.
        LIST_OF_BODIES = {
          {% for icon_name in %w(close chevron-right chevron-down share) %}
            {% opening = "<symbol id=\"ap-icon-" + icon_name + "\" viewBox=\"0 0 24 24\">" %}
            {% unless sprite_text.includes?(opening) %}
              {% raise "public/icons/ap-icons.svg has no #{icon_name} symbol" %}
            {% end %}
            {{ icon_name }} => {{ sprite_text.split(opening)[1].split("</symbol>")[0] }},
          {% end %}
        }
      {% end %}

      # An inline `<svg>` of the icon *icon_name* (one of `LIST_OF_BODIES`),
      # hidden from assistive technology, with *class_name* added.
      def self.svg(icon_name : String, class_name : String) : Components::Elements::RawHTML
        body = LIST_OF_BODIES[icon_name]
        Components::Elements::RawHTML.new(%(<svg class="ap-icon #{class_name}" viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" focusable="false">#{body}</svg>))
      end
    end

    class Renderer < UI::PlatformVisitor
      # The CSS `position-area` of a tooltip or popover for each side it can
      # prefer. The browser flips to the opposite side when the preferred one
      # does not fit (`position-try-fallbacks` in ap-overlays.css).
      LIST_OF_PLACEMENTS = {
        top:      "top",
        bottom:   "bottom",
        leading:  "inline-start",
        trailing: "inline-end",
      }

      # Accordion -> a group of `<details>` sharing one `name`, so the
      # browser keeps one section open with no script.
      def visit(view : UI::Accordion) : Nil
        el = Components::Elements::Div.new
        el.add_class("ap-accordion")
        el.set_attribute("data-component", "accordion")
        el.set_attribute("data-ap-group", view.group_name)
        el.set_attribute("role", "group")
        if label = view.accessibility_label
          el.set_attribute("aria-label", label)
        end
        apply_common_styles(el, view)
        push_container(el) do
          view.list_of_sections.each(&.accept(self))
        end
      end

      # DisclosureGroup -> `<details>` with a `<summary>` header and a
      # content block. The content is always written, closed or open, so the
      # section can open in the browser; its height moves on `spring-smooth`
      # through `::details-content` (ap-overlays.css).
      def visit(view : UI::DisclosureGroup) : Nil
        details = Components::Elements::Details.new
        details.add_class("ap-disclosure")
        details.set_attribute("data-component", "disclosure")
        if group_name = view.group_name
          details.set_attribute("name", group_name)
        end
        details.set_attribute("open", "") if view.expanded

        summary = Components::Elements::Summary.new
        summary.add_class("ap-disclosure__header")
        if label = view.accessibility_label
          summary.set_attribute("aria-label", label)
        end
        summary.add_child(InlineIcon.svg("chevron-right", "ap-disclosure__chevron"))
        title = Components::Elements::Span.new
        title.add_class("ap-disclosure__title")
        title << view.title
        summary.add_child(title)
        details.add_child(summary)

        content = Components::Elements::Div.new
        content.add_class("ap-disclosure__content")
        @element_stack.push(content)
        view.content.each(&.accept(self))
        @element_stack.pop
        details.add_child(content)

        apply_common_styles(details, view)
        push_element(details)
      end

      # Snackbar -> a toast: the message, the optional action and the X
      # close button. ap-overlays.js runs the countdown (paused on hover and
      # focus) and plays the exit; the toast is `hidden` until presented.
      def visit(view : UI::Snackbar) : Nil
        el = Components::Elements::Div.new
        el.add_class("ap-toast")
        el.set_attribute("data-component", "toast")
        el.set_attribute("data-ap-effect", "toast")
        el.set_attribute("role", "status")
        el.set_attribute("aria-live", "polite")
        dismiss_after_ms = if span = view.dismiss_after
                             span.total_milliseconds.round.to_i
                           else
                             0
                           end
        el.set_attribute("data-ap-toast-dismiss-after", dismiss_after_ms.to_s)
        el.set_attribute("data-ap-toast-pauses-on-hover", view.pauses_on_hover?.to_s)
        el.set_attribute("hidden", "") unless view.is_presented

        message = Components::Elements::Span.new
        message.add_class("ap-toast__message")
        message << view.message
        el.add_child(message)

        if action_label = view.action_label
          action = Components::Elements::Button.new(type: "button")
          action.add_class("ap-toast__action")
          action.set_attribute("data-ap-toast-leave", "action")
          action << action_label
          enforce_touch_target(action)
          el.add_child(action)
        end

        if view.has_close_button?
          close = Components::Elements::Button.new(type: "button")
          close.add_class("ap-toast__close")
          close.set_attribute("data-ap-toast-leave", "close")
          close.set_attribute("aria-label", view.close_button_label)
          close.add_child(InlineIcon.svg("close", "ap-toast__close-icon"))
          enforce_touch_target(close)
          el.add_child(close)
        end

        apply_common_styles(el, view)
        push_element(el)
      end

      # Tooltip -> the content plus a `role="tooltip"` bubble anchored to it
      # with CSS anchor positioning. The bubble shows on hover and on focus
      # inside the content, after `delay`, and flips to the side that fits.
      def visit(view : UI::Tooltip) : Nil
        el = Components::Elements::Span.new
        el.add_class("ap-tooltip-host")
        el.set_attribute("data-component", "tooltip")
        el.set_attribute("data-ap-effect", "anchored")
        el.add_style("--ap-tooltip-delay: #{(view.delay * 1000).round.to_i}ms")
        el.set_attribute("data-visible", "true") if view.is_visible
        if content = view.content
          @element_stack.push(el)
          content.accept(self)
          @element_stack.pop
        end
        bubble = Components::Elements::Span.new
        bubble.add_class("ap-tooltip")
        # Names the bubble's own motion, so under Reduce Motion the base
        # layer keeps its 100 ms cross-fade (ap-overlays.css).
        bubble.set_attribute("data-ap-effect", "tooltip")
        bubble.set_attribute("role", "tooltip")
        bubble.set_attribute("data-ap-floating", "")
        bubble.add_style("position-area: #{placement_for(view.position)}")
        bubble.set_attribute("data-ap-placement", placement_for(view.position))
        bubble << view.text
        el.add_child(bubble)
        apply_common_styles(el, view)
        push_element(el)
      end

      # MenuButton -> a button that opens a `[popover]` menu anchored to it.
      # The browser draws the menu in the top layer, flipped to the side that
      # fits and capped to the window, so it never spills out of view; its
      # items come in one after another (`stagger-step`) and leave in reverse.
      def visit(view : UI::MenuButton) : Nil
        el = Components::Elements::Div.new
        el.add_class("ap-menu-host")
        el.set_attribute("data-component", "menu-button")
        menu_id = overlay_id(view, "menu")

        trigger = Components::Elements::Button.new(type: "button")
        trigger.add_class("ap-menu-trigger")
        trigger.set_attribute("aria-haspopup", "menu")
        trigger.set_attribute("popovertarget", menu_id) unless view.items.empty?
        if label = view.accessibility_label
          trigger.set_attribute("aria-label", label)
        end
        trigger << view.label
        trigger.add_child(InlineIcon.svg("chevron-down", "ap-menu-trigger__chevron"))
        enforce_touch_target(trigger)
        el.add_child(trigger)

        unless view.items.empty?
          menu = Components::Elements::Div.new
          menu.add_class("ap-menu")
          menu.set_attribute("id", menu_id)
          menu.set_attribute("popover", "")
          menu.set_attribute("role", "menu")
          menu.set_attribute("data-ap-effect", "anchored")
          menu.set_attribute("data-ap-floating", "")
          menu.set_attribute("data-ap-placement", LIST_OF_PLACEMENTS[:bottom])
          menu.add_style("--ap-stagger-count: #{view.items.size}")
          view.items.each_with_index do |item, index|
            item_el = Components::Elements::Button.new(type: "button")
            item_el.add_class("ap-menu__item")
            # Choosing an item closes the menu. A pop-up menu picks one
            # value, so its items are radio items that carry aria-checked.
            item_el.set_attribute("popovertarget", menu_id)
            item_el.set_attribute("popovertargetaction", "hide")
            if view.is_pull_down
              item_el.set_attribute("role", "menuitem")
            else
              item_el.set_attribute("role", "menuitemradio")
              item_el.set_attribute("aria-checked", (index == view.selected_index).to_s)
            end
            item_el.set_attribute("data-ap-destructive", "") if item.is_destructive
            item_el.add_style("--ap-stagger-index: #{index}")
            item_el << item.label
            menu.add_child(item_el)
          end
          el.add_child(menu)
        end

        apply_common_styles(el, view)
        push_element(el)
      end

      # Popover -> with a `trigger_label`, a button that opens the popover
      # anchored to it (as the menu); without one, the surface on its own.
      def visit(view : UI::Popover) : Nil
        surface = Components::Elements::Div.new
        surface.add_class("ap-popover")
        surface.set_attribute("data-component", "popover")
        if w = view.preferred_width
          surface.add_style("width: min(#{w}px, calc(100vw - 16px))")
        end
        if h = view.preferred_height
          surface.add_style("height: min(#{h}px, calc(100vh - 16px))")
        end
        if content = view.content
          @element_stack.push(surface)
          content.accept(self)
          @element_stack.pop
        end

        trigger_label = view.trigger_label
        unless trigger_label
          surface.set_attribute("hidden", "") unless view.is_presented
          apply_common_styles(surface, view)
          push_element(surface)
          return
        end

        popover_id = overlay_id(view, "popover")
        surface.set_attribute("id", popover_id)
        surface.set_attribute("popover", "")
        surface.set_attribute("data-ap-effect", "anchored")
        surface.set_attribute("data-ap-floating", "")
        surface.add_style("position-area: #{placement_for(arrow_side(view.arrow_edge))}")
        surface.set_attribute("data-ap-placement", placement_for(arrow_side(view.arrow_edge)))

        host = Components::Elements::Div.new
        host.add_class("ap-menu-host")
        host.set_attribute("data-component", "popover-host")
        trigger = Components::Elements::Button.new(type: "button")
        trigger.add_class("ap-menu-trigger")
        trigger.set_attribute("popovertarget", popover_id)
        trigger << trigger_label
        enforce_touch_target(trigger)
        host.add_child(trigger)
        host.add_child(surface)
        apply_common_styles(host, view)
        push_element(host)
      end

      # ShareButton -> a button that calls the Web Share API, or copies the
      # link where the browser has no share sheet (ap-overlays.js).
      def visit(view : UI::ShareButton) : Nil
        el = Components::Elements::Button.new(type: "button")
        el.add_class("ap-share-button")
        el.set_attribute("data-component", "share-button")
        el.set_attribute("data-ap-effect", "share")
        el.set_attribute("data-ap-state", "rest")
        el.set_attribute("data-ap-share-url", view.url)
        el.set_attribute("data-ap-share-title", view.title)
        el.set_attribute("data-ap-share-text", view.text)
        el.set_attribute("data-ap-share-shared-label", view.shared_label)
        el.set_attribute("data-ap-share-copied-label", view.copied_label)
        if label = view.accessibility_label
          el.set_attribute("aria-label", label)
        end
        el.add_child(InlineIcon.svg("share", "ap-share-button__icon"))
        label_el = Components::Elements::Span.new
        label_el.add_class("ap-share-button__label")
        label_el.set_attribute("aria-live", "polite")
        label_el << view.label
        el.add_child(label_el)
        enforce_touch_target(el)
        apply_common_styles(el, view)
        push_element(el)
      end

      # Sheet -> a panel along the bottom edge that rises in on
      # `spring-smooth` when presented (ap-overlays.css), with the drag
      # indicator and the content.
      def visit(view : UI::Sheet) : Nil
        el = Components::Elements::Div.new
        el.add_class("ap-sheet")
        el.set_attribute("data-component", "sheet")
        # Names the sheet's own motion, so under Reduce Motion the base layer
        # keeps its 100 ms cross-fade (ap-overlays.css).
        el.set_attribute("data-ap-effect", "sheet")
        el.set_attribute("role", "dialog")
        el.set_attribute("aria-modal", "true")
        if label = view.accessibility_label
          el.set_attribute("aria-label", label)
        end
        if view.is_presented
          case view.selected_detent
          when :small  then el.add_style("max-height: 25vh")
          when :medium then el.add_style("max-height: 50vh")
          when :large  then el.add_style("max-height: 90vh")
          end
        else
          el.set_attribute("hidden", "")
        end

        if view.shows_drag_indicator
          indicator = Components::Elements::Div.new
          indicator.add_class("ap-sheet__grabber")
          indicator.set_attribute("aria-hidden", "true")
          el.add_child(indicator)
        end

        if content = view.content
          content_el = Components::Elements::Div.new
          content_el.add_class("ap-sheet__content")
          @element_stack.push(content_el)
          content.accept(self)
          @element_stack.pop
          el.add_child(content_el)
        end

        apply_common_styles(el, view)
        push_element(el)
      end

      # The `position-area` value for a preferred side.
      private def placement_for(side : Symbol) : String
        case side
        when :bottom   then LIST_OF_PLACEMENTS[:bottom]
        when :leading  then LIST_OF_PLACEMENTS[:leading]
        when :trailing then LIST_OF_PLACEMENTS[:trailing]
        else                LIST_OF_PLACEMENTS[:top]
        end
      end

      # A popover's arrow sits on the edge facing its trigger, so the
      # popover opens on the opposite side (`arrow_edge: :top` opens below).
      private def arrow_side(arrow_edge : Symbol) : Symbol
        case arrow_edge
        when :top      then :bottom
        when :leading  then :trailing
        when :trailing then :leading
        else                :top
        end
      end

      # The id a popover-style overlay needs for `popovertarget`: from the
      # view's own id when it has one (stable output), else from the view.
      private def overlay_id(view : UI::View, kind : String) : String
        if view_id = view.id
          "#{view_id}-#{kind}"
        else
          "ap-#{kind}-#{view.object_id.to_s(36)}"
        end
      end
    end
  end
end
