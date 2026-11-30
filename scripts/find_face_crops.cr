# Finds the face crop of each image with Apple Vision and keeps it in a
# face-crop manifest (BUILD_PLAN C5, survey row 45), so the web and Linux
# cut the same square a Mac found.
#
#   make build/native/macos/link_flags
#   MACOSX_DEPLOYMENT_TARGET=26.0 crystal-alpha run scripts/find_face_crops.cr -Dmacos \
#     --link-flags="$(cat build/native/macos/link_flags)" -- MANIFEST.json IMAGE...
#
# Each image is keyed by its file name. Detection runs on a `ui-work`
# worker, as it does in an app.

require "../src/ui"
require "../src/asset_pipeline/images/face_crop_manifest"

{% unless flag?(:macos) %}
  {% raise "find_face_crops.cr runs Apple Vision: build it with -Dmacos" %}
{% end %}

manifest_path = ARGV[0]? || abort "usage: find_face_crops.cr MANIFEST.json IMAGE..."
list_of_image_paths = ARGV[1..]
abort "name at least one image" if list_of_image_paths.empty?

manifest = AssetPipeline::Images::FaceCropManifest.read(manifest_path)
list_of_image_paths.each do |image_path|
  found = Channel(AssetPipeline::Images::FaceCrop?).new
  UI::ActionWorkers.spawn_worker("find-face-crop") do
    cropped_image = UI::Native::AvatarPhoto.crop_off_main_thread(image_path, UI::Avatar::CropMode::FaceAware)
    UI::Native::LibSwiftKitSurfaces.apsk_avatar_release_image(cropped_image) if cropped_image
    found.send(UI::Native::AvatarPhoto.cached_crop(image_path))
  end
  crop = found.receive || abort "#{image_path}: could not be read"
  manifest.record(File.basename(image_path), crop)
  STDOUT.puts "#{File.basename(image_path)}: #{crop.from_face? ? "face" : "center"} square #{crop.square.width.round(1)} px at (#{crop.square.x.round(1)}, #{crop.square.y.round(1)})"
end
manifest.write(manifest_path)
STDOUT.puts "wrote #{manifest_path}"
