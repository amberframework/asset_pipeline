# A round avatar photo whose crop follows the face in it (BUILD_PLAN C5,
# survey row 45).
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "../../asset_pipeline/images/face_crop"

module UI
  # A round avatar: a photo cut to a circle, centered on the face in it, with
  # the person's initials while the photo loads or when there is none.
  #
  # ```
  # UI::Avatar.new("/images/team/ada.jpg", diameter: 56.0, initials: "AL")
  # ```
  #
  # | Platform | How the crop is found |
  # |---|---|
  # | macOS and iOS | Apple Vision (`VNDetectFaceRectanglesRequest`) on a `ui-work` worker, never on the main thread; the square from `AssetPipeline::Images::FaceCrop`, kept per image for the life of the process |
  # | Web | the square given in `face_crop` (from `AssetPipeline::Images::FaceCrop`, found ahead of time on a Mac or by your own detector); without one, the center |
  # | Linux | the center square: GTK has no face detector (`AdwAvatar` or `border-radius: 50%` draws the circle) |
  #
  # Timing: the initials show at once. Once the photo has loaded it fades in
  # over `duration-fast` (150 ms) on `ease-out`, already cropped, so the crop
  # never jumps on screen (on the web, `ap-controls.js` holds it until it
  # loads). Under Reduce Motion the fade is the 100 ms
  # cross-fade.
  class Avatar < View
    # How the square is chosen.
    enum CropMode
      # Around the largest face the platform's detector finds; the center when
      # it finds none.
      FaceAware
      # The center of the photo, with no detection.
      Center
    end

    DIAMETER_RANGE = 16.0..512.0

    # A path (native) or URL (web) of the photo; empty for initials only.
    property image_source : String
    getter diameter : Float64
    property crop_mode : CropMode
    # The letters shown while the photo loads or when there is none.
    property initials : String
    # The square to show on the web, found ahead of time. Native platforms
    # find their own.
    property face_crop : AssetPipeline::Images::FaceCrop? = nil
    # The circle's fill behind the initials.
    property initials_fill : Color = Color.new(r: 0.55, g: 0.57, b: 0.62, a: 1.0)

    def initialize(@image_source : String = "", diameter : Float64 = 40.0, @initials : String = "",
                   @crop_mode : CropMode = CropMode::FaceAware, @face_crop : AssetPipeline::Images::FaceCrop? = nil)
      @diameter = self.class.checked_diameter(diameter)
    end

    # Sets the circle's diameter, 16 to 512 points.
    def diameter=(diameter : Float64) : Float64
      @diameter = self.class.checked_diameter(diameter)
    end

    protected def self.checked_diameter(diameter : Float64) : Float64
      unless DIAMETER_RANGE.includes?(diameter)
        raise ArgumentError.new("UI::Avatar diameter must be #{DIAMETER_RANGE.begin} to #{DIAMETER_RANGE.end} points, got #{diameter}")
      end
      diameter
    end

    # Whether the avatar has a photo to show.
    def has_image? : Bool
      !image_source.empty?
    end

    # The initials circle, which renderers with no avatar support draw.
    def fallback_view : View
      circle = ZStack.new
      circle.minimum_width = diameter
      circle.maximum_width = diameter
      circle.minimum_height = diameter
      circle.corner_radius = diameter / 2.0
      circle.corner_shape = CornerShape::Round
      circle.background = initials_fill
      letters = Label.new(initials)
      letters.font = Font.new(size: (diameter * 0.4).round(1), weight: :semibold)
      letters.text_color_role = nil
      letters.text_color = Color.new(r: 1.0, g: 1.0, b: 1.0, a: 1.0)
      circle << letters.as(View)
      copy_common_properties(circle)
      circle.accessibility_label ||= initials
      circle.as(View)
    end

    # The avatar's own properties that the initials circle keeps. Its size,
    # corner and fill belong to the circle.
    private def copy_common_properties(target : View) : Nil
      target.id = id
      target.accessibility_label = accessibility_label
      target.padding = padding
      target.hidden = hidden
      target.opacity = opacity
      target.shadow_radius = shadow_radius
      target.shadow_color = shadow_color
      target.shadow_offset_x = shadow_offset_x
      target.shadow_offset_y = shadow_offset_y
      target.border_width = border_width
      target.border_color = border_color
      target.test_id = test_id
      target.adopt_effects_from(self)
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
