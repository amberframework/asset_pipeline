# SurfacesScene — the effect catalog's scene for the surfaces wave
# (BUILD_PLAN C5): the frosted material, the corner shape, the background
# patterns and the avatar. The web catalog pages and the macOS capture both
# render these view trees, so the two sides of each catalog card come from
# the same Crystal.

require "../view"
require "../../asset_pipeline/images/face_crop"

module UI
  module ValidationScenes
    # The surfaces wave's catalog cards. Plain Crystal class: `.build` for
    # every section, or one section by its id.
    #
    # ```
    # tree = UI::ValidationScenes::SurfacesScene.new(portrait_path: "spec/fixtures/images/avatar_portrait.jpg").build
    # renderer.render(tree)
    # ```
    class SurfacesScene
      # The `test_id` of each section (its accessibility identifier on
      # AppKit), which the capture tool crops to, in catalog order.
      LIST_OF_SECTION_IDS = {"effect-08-frosted-material", "effect-14-squircle-corners", "effect-43-background-patterns", "effect-45-face-crop-avatar"}

      # The photo the avatar card shows: a path natively, a URL on the web.
      getter portrait_source : String
      # The crop found ahead of time for the web (`face_crops.json`).
      getter portrait_crop : AssetPipeline::Images::FaceCrop?

      def initialize(@portrait_source : String, @portrait_crop : AssetPipeline::Images::FaceCrop? = nil)
      end

      # Every section, two to a row.
      def build : View
        root = VStack.new(spacing: 32.0, alignment: Alignment::Leading)
        root.padding = EdgeInsets.new(top: 32.0, trailing: 32.0, bottom: 32.0, leading: 32.0)
        first_row = HStack.new(spacing: 48.0, alignment: Alignment::Top)
        first_row << section(LIST_OF_SECTION_IDS[0])
        first_row << section(LIST_OF_SECTION_IDS[1])
        root << first_row.as(View)
        second_row = HStack.new(spacing: 48.0, alignment: Alignment::Top)
        second_row << section(LIST_OF_SECTION_IDS[2])
        second_row << section(LIST_OF_SECTION_IDS[3])
        root << second_row.as(View)
        root
      end

      # One section: its heading over its demo.
      def section(section_id : String) : View
        title, demo = case section_id
                      when "effect-08-frosted-material"    then {"Frosted material (08, 61)", frosted_panels}
                      when "effect-14-squircle-corners"    then {"Squircle corners (14, 57)", corner_shapes}
                      when "effect-43-background-patterns" then {"Background patterns (43)", background_patterns}
                      when "effect-45-face-crop-avatar"    then {"Face-aware avatar (45)", avatars}
                      else                                      raise ArgumentError.new("no surfaces section #{section_id}")
                      end
        column = VStack.new(spacing: 12.0, alignment: Alignment::Leading)
        heading = Label.new(title)
        heading.font = Font.new(size: 13.0, weight: :semibold)
        column << heading.as(View)
        column << demo
        column.test_id = section_id
        column
      end

      # Two frosted panels over a colorful backdrop: a thin one with Apple's
      # system material and a regular one forced to the frosted look.
      private def frosted_panels : View
        stage = ZStack.new(alignment: Alignment::Center)
        stage.minimum_width = 360.0
        stage.maximum_width = 360.0
        stage.minimum_height = 200.0
        stage.corner_radius = 20.0
        stage.clip_to_bounds = true
        stage.background = Color.new(r: 0.13, g: 0.16, b: 0.32, a: 1.0)

        backdrop = full_stage_row(18.0)
        {Color.new(r: 0.98, g: 0.45, b: 0.30), Color.new(r: 0.99, g: 0.80, b: 0.25), Color.new(r: 0.25, g: 0.78, b: 0.62), Color.new(r: 0.45, g: 0.55, b: 1.0)}.each do |color|
          dot = Circle.new(size: 64.0)
          dot.fill_color = color
          backdrop << dot.as(View)
        end
        backdrop << Spacer.new.as(View)
        stage << backdrop.as(View)

        panels = full_stage_row(12.0)
        panels << frosted_panel("System", UI::Effects::FrostedMaterial.new(thickness: :thin))
        panels << frosted_panel("Frosted", UI::Effects::FrostedMaterial.new(native_material: :frosted))
        panels << Spacer.new.as(View)
        stage << panels.as(View)
        stage
      end

      # A row as large as the frosted stage, its children centered between two
      # spacers, so it lines up the same whether or not the stack centers it.
      private def full_stage_row(spacing : Float64) : HStack
        row = HStack.new(spacing: spacing, alignment: Alignment::Center)
        row.minimum_width = 360.0
        row.maximum_width = 360.0
        row.minimum_height = 200.0
        row << Spacer.new.as(View)
        row
      end

      private def frosted_panel(caption : String, effect : UI::Effects::FrostedMaterial) : View
        panel = VStack.new(spacing: 4.0, alignment: Alignment::Leading)
        panel.padding = EdgeInsets.new(top: 14.0, trailing: 16.0, bottom: 14.0, leading: 16.0)
        panel.minimum_width = 104.0
        panel.corner_radius = 18.0
        title = Label.new(caption)
        title.font = Font.new(size: 15.0, weight: :semibold)
        panel << title.as(View)
        note = Label.new("Blur behind")
        note.font = Font.new(size: 12.0)
        note.text_color_role = LabelRole::Secondary
        panel << note.as(View)
        panel.with_effect(effect)
      end

      # The same tile drawn with a quarter-circle corner and a squircle.
      private def corner_shapes : View
        row = HStack.new(spacing: 24.0, alignment: Alignment::Center)
        row << corner_tile("Round", CornerShape::Round)
        row << corner_tile("Squircle", CornerShape::Squircle)
        row
      end

      private def corner_tile(caption : String, shape : CornerShape) : View
        column = VStack.new(spacing: 8.0, alignment: Alignment::Center)
        tile = ZStack.new(alignment: Alignment::Center)
        tile.minimum_width = 120.0
        tile.maximum_width = 120.0
        tile.minimum_height = 120.0
        tile.corner_radius = 36.0
        tile.corner_shape = shape
        tile.background = Color.new(r: 0.36, g: 0.42, b: 0.95, a: 1.0)
        column << tile.as(View)
        label = Label.new(caption)
        label.font = Font.new(size: 12.0)
        column << label.as(View)
        column
      end

      # Each pattern on a small canvas, at its default size.
      private def background_patterns : View
        row = HStack.new(spacing: 12.0, alignment: Alignment::Top)
        UI::Effects::BackgroundPattern::Shape.each do |pattern_shape|
          column = VStack.new(spacing: 6.0, alignment: Alignment::Center)
          canvas = ZStack.new
          canvas.minimum_width = 84.0
          canvas.maximum_width = 84.0
          canvas.minimum_height = 84.0
          canvas.corner_radius = 12.0
          canvas.border_width = 1.0
          canvas.border_color = Color.new(r: 0.5, g: 0.5, b: 0.5, a: 0.35)
          canvas.with_effect(UI::Effects::BackgroundPattern.new(pattern_shape))
          column << canvas.as(View)
          label = Label.new(pattern_shape.to_s)
          label.font = Font.new(size: 11.0)
          column << label.as(View)
          row << column.as(View)
        end
        row
      end

      # The portrait cut to the face, the same portrait cut to the center,
      # and an initials-only avatar.
      private def avatars : View
        row = HStack.new(spacing: 20.0, alignment: Alignment::Center)
        row << captioned(UI::Avatar.new(portrait_source, diameter: 72.0, initials: "MR", face_crop: portrait_crop), "Face")
        row << captioned(UI::Avatar.new(portrait_source, diameter: 72.0, initials: "MR", crop_mode: :center), "Center")
        row << captioned(UI::Avatar.new(diameter: 72.0, initials: "AL"), "Initials")
        row
      end

      private def captioned(avatar : View, caption : String) : View
        column = VStack.new(spacing: 6.0, alignment: Alignment::Center)
        column << avatar
        label = Label.new(caption)
        label.font = Font.new(size: 11.0)
        column << label.as(View)
        column
      end
    end
  end
end
