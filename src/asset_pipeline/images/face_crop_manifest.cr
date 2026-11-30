# The face crops found ahead of time (BUILD_PLAN C5, survey row 45): a JSON
# file next to the photos, written on a Mac by scripts/find_face_crops.cr
# and read by the web renderer's callers.

require "json"
require "./face_crop"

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
