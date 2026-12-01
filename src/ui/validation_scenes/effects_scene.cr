# EffectsScene — the effect catalog's native scene (BUILD_PLAN 3): one
# section per effect, rendered by the real AppKit and UIKit renderers, so the
# window-server capture tool can record each effect in each state it
# changes, light and dark. Each wave adds its effects here.

require "../view"

module UI
  module ValidationScenes
    # The busy indicators (BUILD_PLAN C4) and, as later waves land, every
    # other effect. Plain Crystal class: call `.build` for the view tree.
    #
    # ```
    # tree = UI::ValidationScenes::EffectsScene.new.build
    # renderer.render(tree)
    # ```
    class EffectsScene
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
