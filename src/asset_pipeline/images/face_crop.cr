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

require "json"

module AssetPipeline
  module Images
    # The face crops found ahead of time, kept in a JSON file next to the
    # images, so a server with no face detector (Linux) cuts the same
    # squares a Mac found. `scripts/find_face_crops.cr` writes it on a Mac
    # with Apple Vision; the web renderer reads it through
    # `UI::Avatar#face_crop`.
    #
    # ```
    # manifest = AssetPipeline::Images::FaceCropManifest.read("public/images/team/face_crops.json")
    # UI::Avatar.new("/images/team/ada.jpg", face_crop: manifest.crop_for("ada.jpg"))
    # ```
    class FaceCropManifest
      # One image's crop, as stored.
      struct Entry
        include JSON::Serializable

        getter image_width : Float64
        getter image_height : Float64
        getter square_x : Float64
        getter square_y : Float64
        getter square_side : Float64
        getter? from_face : Bool

        def initialize(@image_width : Float64, @image_height : Float64, @square_x : Float64, @square_y : Float64,
                       @square_side : Float64, @from_face : Bool)
        end

        def self.from(crop : FaceCrop) : Entry
          square = crop.square
          new(crop.image_size.width, crop.image_size.height, square.x.round(2), square.y.round(2), square.width.round(2), crop.from_face?)
        end

        def to_face_crop : FaceCrop
          FaceCrop.new(FaceCrop::Size.new(image_width, image_height),
            FaceCrop::Rect.new(square_x, square_y, square_side, square_side),
            from_face? ? FaceCrop::Origin::Face : FaceCrop::Origin::Center)
        end
      end

      getter list_of_entries : Hash(String, Entry)

      def initialize(@list_of_entries : Hash(String, Entry) = {} of String => Entry)
      end

      # Reads the manifest at *path*; an empty manifest when there is none.
      def self.read(path : String) : FaceCropManifest
        return new unless File.exists?(path)
        new(Hash(String, Entry).from_json(File.read(path)))
      end

      # The crop kept for *image_name*, if any.
      def crop_for(image_name : String) : FaceCrop?
        list_of_entries[image_name]?.try(&.to_face_crop)
      end

      # Keeps *crop* for *image_name*.
      def record(image_name : String, crop : FaceCrop) : Nil
        list_of_entries[image_name] = Entry.from(crop)
      end

      # Writes the manifest to *path*, sorted by image name.
      def write(path : String) : Nil
        sorted = list_of_entries.to_a.sort_by!(&.first).to_h
        File.write(path, sorted.to_pretty_json + "\n")
      end
    end
  end
end
