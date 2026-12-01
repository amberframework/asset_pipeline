# OverlaysScene — wave C6a's disclosure, overlay and toast catalog scene: an
# accordion with one section open, a toast, a share button, a popover
# trigger near the window's bottom edge, and a disabled button carrying the
# state cursor effect. Each section carries a test id so a capture tool can
# find the native view inside it, pose a state (close button hovered, toast
# leaving, shared, popover open) and crop to it.

require "../view"

module UI
  module ValidationScenes
    class OverlaysScene
      LIST_OF_SECTION_IDS = {"section-accordion", "section-toast", "section-share", "section-popover", "section-state-cursor"}

      def build : View
        root = VStack.new(spacing: 28.0, alignment: Alignment::Leading)
        root.padding = EdgeInsets.new(top: 28.0, trailing: 32.0, bottom: 20.0, leading: 32.0)

        first_row = HStack.new(spacing: 48.0, alignment: Alignment::Top)
        first_row << section("Accordion", accordion, "section-accordion")
        first_row << section("Toast", toast, "section-toast")
        root << first_row.as(View)

        second_row = HStack.new(spacing: 48.0, alignment: Alignment::Top)
        second_row << section("Share button", share_button, "section-share")
        second_row << section("State cursor (disabled)", disabled_button, "section-state-cursor")
        second_row << section("Popover near the window edge", popover_trigger, "section-popover")
        root << second_row.as(View)
        root
      end

      private def section(title : String, demo : View, section_id : String) : View
        column = VStack.new(spacing: 12.0, alignment: Alignment::Leading)
        heading = Label.new(title)
        heading.font = Font.new(size: 13.0, weight: :semibold)
        column << heading.as(View)
        column << demo
        column.test_id = section_id
        column
      end

      private def accordion : View
        accordion = Accordion.new(group_name: "shipping-faq", open_index: 0)
        accordion.add_section("Shipping") { |section| section.content << Label.new("Orders ship within two business days.").as(View) }
        accordion.add_section("Returns") { |section| section.content << Label.new("Free returns for 30 days.").as(View) }
        accordion.add_section("Warranty") { |section| section.content << Label.new("One year on every part.").as(View) }
        accordion
      end

      private def toast : View
        toast = Snackbar.new("Draft saved", "Undo")
        toast.is_presented = true
        toast.dismiss_after = nil
        toast
      end

      private def share_button : View
        ShareButton.new("https://example.com/invoices/2041", title: "Invoice #2041")
      end

      private def disabled_button : View
        button = Button.new("Delete invoice") { }
        button.with_effect(UI::Effects::StateCursor.new)
        button.disabled = true
        button
      end

      private def popover_trigger : View
        content = VStack.new(spacing: 6.0, alignment: Alignment::Leading)
        content << Label.new("Show invoices").as(View)
        content << Label.new("Paid, sent and drafted").as(View)
        popover = Popover.new(content, arrow_edge: :bottom)
        popover.trigger_label = "Filters"
        popover.preferred_width = 220.0
        popover.preferred_height = 72.0
        popover
      end
    end
  end
end
