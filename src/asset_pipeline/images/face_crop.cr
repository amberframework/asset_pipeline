# The face-aware crop step (BUILD_PLAN C5, survey row 45): where to cut a
# square avatar out of a photo so the face sits in the middle. Plain
# geometry, shared by every platform: Apple Vision finds the faces on macOS
# and iOS (`UI::Avatar`), and every platform turns the result into the same
# square here.

module AssetPipeline
  module Images
    # A square cut out of an image, centered on the largest face in it, or on
    # the image's center when there is no face.
    #
    # ```
    # image_size = AssetPipeline::Images::FaceCrop::Size.new(1200.0, 800.0)
    # face = AssetPipeline::Images::FaceCrop::Rect.new(700.0, 180.0, 160.0, 200.0)
    # crop = AssetPipeline::Images::FaceCrop.around_largest_face([face], image_size)
    # crop.square     # => a 440 px square around the face, inside the image
    # crop.from_face? # => true
    # ```
    #
    # Coordinates are image pixels with the origin at the top left.
    struct FaceCrop
      # Raised for an image or a square with no area, whose crop math would
      # divide by zero.
      class InvalidCropError < ArgumentError
      end

      # An image's width and height, in pixels.
      record Size, width : Float64, height : Float64

      # A rectangle in image pixels, origin at the top left.
      record Rect, x : Float64, y : Float64, width : Float64, height : Float64 do
        def center_x : Float64
          x + width / 2.0
        end

        def center_y : Float64
          y + height / 2.0
        end

        def area : Float64
          width * height
        end
      end

      # Where the square came from.
      enum Origin
        # The largest face the detector found.
        Face
        # The image's center: no face was found, or no detector ran (Linux).
        Center
      end

      # How many face widths the square spans, so hair, chin and a little
      # shoulder fit.
      FACE_SPAN = 2.2

      # How far below the face's center the square's center sits, as a share
      # of the face height, so the eyes land a little above the middle.
      FACE_CENTER_DROP = 0.1

      getter image_size : Size
      getter square : Rect
      getter origin : Origin

      def initialize(@image_size : Size, @square : Rect, @origin : Origin)
        unless @image_size.width > 0 && @image_size.height > 0
          raise InvalidCropError.new("an image to crop needs a positive size, got #{@image_size.width} x #{@image_size.height}")
        end
        unless @square.width > 0 && @square.height > 0
          raise InvalidCropError.new("a crop square needs a positive side, got #{@square.width}")
        end
      end

      # Whether the square was cut around a face.
      def from_face? : Bool
        origin.face?
      end

      # The square around the largest of *list_of_faces*, or the center
      # square when the list is empty.
      def self.around_largest_face(list_of_faces : Array(Rect), image_size : Size) : FaceCrop
        largest_face = list_of_faces.max_by?(&.area)
        return center(image_size) unless largest_face
        around(largest_face, image_size)
      end

      # The square around *face*, kept inside the image.
      def self.around(face : Rect, image_size : Size) : FaceCrop
        shortest_side = Math.min(image_size.width, image_size.height)
        side = Math.min(Math.max(face.width, face.height) * FACE_SPAN, shortest_side)
        square_center_y = face.center_y + face.height * FACE_CENTER_DROP
        left_edge = (face.center_x - side / 2.0).clamp(0.0, image_size.width - side)
        top_edge = (square_center_y - side / 2.0).clamp(0.0, image_size.height - side)
        new(image_size, Rect.new(left_edge, top_edge, side, side), Origin::Face)
      end

      # The largest square in the middle of the image: the crop when no face
      # is found, and the only crop on platforms with no face detector.
      def self.center(image_size : Size) : FaceCrop
        side = Math.min(image_size.width, image_size.height)
        left_edge = (image_size.width - side) / 2.0
        top_edge = (image_size.height - side) / 2.0
        new(image_size, Rect.new(left_edge, top_edge, side, side), Origin::Center)
      end

      # The square as fractions of the image (0 to 1), origin at the top
      # left: Core Animation's `contentsRect` once flipped for its bottom-left
      # origin.
      def unit_square : Rect
        Rect.new(square.x / image_size.width, square.y / image_size.height,
          square.width / image_size.width, square.height / image_size.height)
      end

      # The inline style that shows the square inside a square frame on the
      # web: the image is scaled so the square fills the frame, and moved so
      # the square's corner sits at the frame's corner. The frame needs
      # `position: relative; overflow: hidden`.
      def web_image_style : String
        side = square.width
        "position: absolute; max-width: none; height: auto; " \
        "width: #{percent(image_size.width / side)}; left: #{percent(-square.x / side)}; top: #{percent(-square.y / side)}"
      end

      private def percent(fraction : Float64) : String
        value = (fraction * 100.0).round(3)
        value == value.to_i ? "#{value.to_i}%" : "#{value}%"
      end
    end
  end
end
