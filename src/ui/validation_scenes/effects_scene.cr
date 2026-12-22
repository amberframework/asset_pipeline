# EffectsScene: the effect library's catalog scene (BUILD_PLAN section 3).
# One section or card per effect, rendered by the real AppKit and UIKit
# renderers, so the window-server capture tool can record each effect in each
# state it changes, light and dark; the web catalog page renders the same view
# tree, so the two sides of each catalog card come from the same Crystal. Each
# wave adds its effects here.

require "../view"
require "../../ui"

module UI
  module ValidationScenes
    # The catalog scene for the effect library. Plain Crystal class (not a
    # `UI::View`).
    #
    # Wave C4 (busy indicators): call `.new.build` for the view tree.
    #
    # ```
    # tree = UI::ValidationScenes::EffectsScene.new.build
    # screen = renderer.mount(tree)
    # ```
    #
    # Wave C2 (layout utilities): call `.layout_utilities` for the C2 cards,
    # or `.layout_utility_card(row)` for one.
    #
    # ```
    # tree = UI::ValidationScenes::EffectsScene.layout_utilities
    # screen = UI::AppKit::Renderer.new.mount(tree)
    # ```
    class EffectsScene
      # One catalog card: a survey row, what it shows, and how each platform
      # does it.
      record CardSpec,
        row : String,
        title : String,
        native_note : String

      # The C2 cards, in survey order.
      LIST_OF_LAYOUT_UTILITY_CARDS = [
        CardSpec.new("07", "Control labels do not select", "Native control labels are never selectable; the web page's base rules set user-select: none on control labels and drag handles."),
        CardSpec.new("13", "Space reserved before media loads", "aspect_ratio(16, 9): CSS aspect-ratio on the web, a width = height x 16/9 constraint on macOS and iOS."),
        CardSpec.new("20", "Scrollbar does not shift content", "The web reserves the gutter (scrollbar-gutter: stable); macOS and iOS overlay scrollbars take no space."),
        CardSpec.new("28", "Hero image loads first", "load_priority High: fetchpriority=high on the web, URLSessionTask.highPriority for an async image on macOS and iOS."),
        CardSpec.new("35", "Text cut to two lines", "number_of_lines = 2: -webkit-line-clamp on the web, a line limit with a truncated tail on macOS and iOS."),
        CardSpec.new("38", "Component styles stay inside the component", "component_css scope: writes CSS @scope on the web; native styling is per view already."),
        CardSpec.new("44", "Spaces and line breaks kept as written", "whitespace = Preserve: the same Crystal transform on every platform, plus white-space-collapse on the web."),
        CardSpec.new("46", "A glow over the button lets clicks reach it", "pass_hits_through: pointer-events: none on the web, isUserInteractionEnabled off on iOS, skipped by the ZStack's hit test on macOS."),
        CardSpec.new("52", "Formal Chinese numerals", "UI::CounterStyle::SimpChineseFormal: list-style-type on the web, the same marker text from Crystal on macOS and iOS."),
        CardSpec.new("67", "Centered in both directions", "A ZStack with center alignment: display: grid; place-items: center on the web (also the grid place-items-center utility), the overlay stack centers the label at its natural size on macOS and iOS."),
      ]

      # Every C2 card in one column.
      def self.layout_utilities : View
        column = VStack.new(spacing: 16.0, alignment: Alignment::Leading)
        column.padding = EdgeInsets.new(top: 24.0, trailing: 24.0, bottom: 24.0, leading: 24.0)
        LIST_OF_LAYOUT_UTILITY_CARDS.each { |spec| column << layout_utility_card(spec) }
        column
      end

      # The card for one C2 survey row.
      def self.layout_utility_card(spec : CardSpec) : View
        card = VStack.new(spacing: 8.0, alignment: Alignment::Leading)
        card.padding = EdgeInsets.new(top: 16.0, trailing: 16.0, bottom: 16.0, leading: 16.0)
        card.corner_radius = 12.0
        card.border_width = 1.0
        card.border_color = Color.new(r: 0.5, g: 0.5, b: 0.5, a: 0.35)
        card.id = "card-#{spec.row}"

        heading = Label.new("#{spec.row} · #{spec.title}")
        heading.font = Font.new(size: 15.0, weight: :semibold)
        card << heading
        card << demo_for(spec.row)

        note = Label.new(spec.native_note)
        note.text_color_role = LabelRole::Secondary
        note.font = Font.new(size: 12.0)
        card << wrapping_at(note, 560.0)
        card
      end

      private def self.demo_for(row : String) : View
        case row
        when "07" then control_labels
        when "13" then reserved_media
        when "20" then stable_scroller
        when "28" then hero_image
        when "35" then clamped_text
        when "38" then scoped_styles
        when "44" then preserved_whitespace
        when "46" then pass_through_ribbon
        when "52" then formal_numerals
        when "67" then centered_box
        else           Label.new(row)
        end
      end

      private def self.control_labels : View
        row = HStack.new(spacing: 12.0)
        row << Button.new("Drag across this label")
        row << Toggle.new("Sync", true)
        row
      end

      # *label*, wrapping its lines at *width*. A native label wraps only when
      # its width is fixed (minimum equal to maximum); with a maximum alone it
      # stays on one line. The web keeps the maximum alone, so the text still
      # narrows on a phone.
      private def self.wrapping_at(label : Label, width : Float64) : Label
        label.maximum_width = width
        {% if flag?(:macos) || flag?(:ios) %}
          label.minimum_width = width
        {% end %}
        label
      end

      # A tinted box with its label centered in both directions: a ZStack,
      # which centers its label on every platform (`place-items: center` on the
      # web, `APSKOverlayStackView` on macOS and iOS).
      private def self.tinted_box(width : Float64, label_text : String) : ZStack
        box = ZStack.new(Alignment::Center)
        box.background = Color.new(r: 0.36, g: 0.42, b: 0.95, a: 0.18)
        box.corner_radius = 8.0
        box.minimum_width = width
        box.maximum_width = width
        box << Label.new(label_text)
        box
      end

      private def self.reserved_media : View
        tinted_box(320.0, "16:9 reserved before load").aspect_ratio(16, 9)
      end

      private def self.stable_scroller : View
        content = VStack.new(spacing: 4.0, alignment: Alignment::Leading)
        (1..12).each { |index| content << Label.new("Article paragraph #{index}") }
        scroller = ScrollView.new(content)
        scroller.minimum_height = 96.0
        scroller.maximum_height = 96.0
        scroller.minimum_width = 320.0
        scroller.maximum_width = 320.0
        scroller
      end

      private def self.hero_image : View
        hero = tinted_box(320.0, "Hero image: high priority").aspect_ratio(16, 9)
        hero.accessibility_label = "Hero image"
        hero
      end

      private def self.clamped_text : View
        text = Label.new("Field notes from the grain: every board remembers the tree it came from, the season it was cut and the hands that planed it smooth, long after the shop has closed for the night.")
        text.number_of_lines = 2
        text.preferred_max_layout_width = 320.0
        wrapping_at(text, 320.0)
      end

      private def self.scoped_styles : View
        Label.new("@scope (.user-card) { .button { ... } }")
      end

      private def self.preserved_whitespace : View
        column = VStack.new(spacing: 4.0, alignment: Alignment::Leading)
        collapsed = Label.new("Collapse:  Name:     Ada    Role:   Admin")
        collapsed.whitespace = Whitespace::Collapse
        column << collapsed
        preserved = Label.new("Preserve:  Name:     Ada    Role:   Admin")
        preserved.whitespace = Whitespace::Preserve
        column << preserved
        column
      end

      # A translucent glow laid over a button; the glow passes clicks through,
      # so the button still takes them.
      private def self.pass_through_ribbon : View
        stack = ZStack.new(Alignment::Fill)
        stack.minimum_width = 160.0
        stack.maximum_width = 160.0
        stack.minimum_height = 36.0
        stack.maximum_height = 36.0
        stack << Button.new("Buy now")
        glow = VStack.new
        glow.background = Color.new(r: 0.95, g: 0.55, b: 0.15, a: 0.35)
        glow.corner_radius = 8.0
        glow.pass_hits_through
        stack << glow
        stack
      end

      private def self.formal_numerals : View
        column = VStack.new(spacing: 2.0, alignment: Alignment::Leading)
        {"Rice", "Tea", "Soy sauce", "Ginger"}.each_with_index do |grocery, index|
          column << Label.new("#{CounterStyle::SimpChineseFormal.marker(index + 1)}#{grocery}")
        end
        column
      end

      private def self.centered_box : View
        tinted_box(320.0, "Centered").tap do |box|
          box.minimum_height = 96.0
          box.maximum_height = 96.0
        end
      end

      # The `test_id` of each section (its accessibility identifier on
      # AppKit), which the capture tool crops to.
      LIST_OF_SECTION_IDS = {"effect-05-marquee", "effect-18-skeleton", "effect-18-busy-button", "effect-30-status-dot",
                             "effect-49-dot-ring", "effect-49-stagger", "effect-66-thinking-bar"}

      def build : View
        root = VStack.new(spacing: 28.0, alignment: Alignment::Leading)
        root.padding = EdgeInsets.new(top: 32.0, trailing: 32.0, bottom: 32.0, leading: 32.0)

        first_row = HStack.new(spacing: 48.0, alignment: Alignment::Top)
        first_row << section("Skeleton shimmer", skeleton_card, "effect-18-skeleton")
        first_row << section("Pulsating status dot", status_dots, "effect-30-status-dot")
        root << first_row.as(View)

        second_row = HStack.new(spacing: 48.0, alignment: Alignment::Top)
        second_row << section("Thinking bar", ThinkingBar.new(width: 300.0), "effect-66-thinking-bar")
        second_row << section("Dot ring loader", dot_rings, "effect-49-dot-ring")
        root << second_row.as(View)

        third_row = HStack.new(spacing: 48.0, alignment: Alignment::Top)
        third_row << section("Staggered entrance", staggered_list, "effect-49-stagger")
        third_row << section("Shimmer while busy", busy_button, "effect-18-busy-button")
        root << third_row.as(View)

        root << section("Scrolling marquee", Marquee.new(["Nimbus", "Hexlab", "Quartz", "Lumen", "Arcadia", "Northwind"], width: 560.0), "effect-05-marquee")
        root
      end

      private def section(title : String, demo : View, demo_id : String) : View
        column = VStack.new(spacing: 12.0, alignment: Alignment::Leading)
        heading = Label.new(title)
        heading.font = Font.new(size: 13.0, weight: :semibold)
        column << heading.as(View)
        column << demo
        column.test_id = demo_id
        column
      end

      private def skeleton_card : View
        card = HStack.new(spacing: 14.0, alignment: Alignment::Top)
        card << Skeleton.new(shape: :circle, width: 40.0).as(View)
        card << Skeleton.text_block(line_count: 3, width: 220.0).as(View)
        card
      end

      private def status_dots : View
        column = VStack.new(spacing: 12.0, alignment: Alignment::Leading)
        column << StatusDot.new("Online now").as(View)
        column << StatusDot.new("Deploying…", tone: :busy).as(View)
        column << StatusDot.new("REC Recording", tone: :live).as(View)
        column << StatusDot.new("Offline", tone: :offline).as(View)
        column
      end

      private def dot_rings : View
        row = HStack.new(spacing: 28.0, alignment: Alignment::Center)
        row << DotRingLoader.new(diameter: 20.0).as(View)
        row << DotRingLoader.new(diameter: 28.0).as(View)
        row << DotRingLoader.new(diameter: 44.0, dot_count: 12).as(View)
        row
      end

      private def staggered_list : View
        list = VStack.new(spacing: 8.0, alignment: Alignment::Leading).with_effect(UI::Effects::StaggeredEntrance.new)
        ["Invoice #2041 paid", "Invoice #2042 sent", "Invoice #2043 drafted", "Invoice #2044 overdue"].each do |text|
          list << Label.new(text).as(View)
        end
        list
      end

      private def busy_button : View
        Button.new("Sync").with_effect(UI::Effects::SweepingShimmer.new(trigger: :while_busy))
      end
    end
  end
end
