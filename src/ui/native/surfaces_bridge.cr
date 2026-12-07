# The native half of the surfaces wave (BUILD_PLAN C5) that is not an
# effect: the app-wide corner shape the SwiftUI facades read, and the avatar
# photo pipeline (load, Apple Vision face detection, crop, show).
#
# The avatar work follows the interaction contract: everything that decodes
# or looks at pixels runs on a `ui-work` worker, and the main thread only
# puts the finished image on the layer.

require "../views/avatar"
require "../main_queue"
require "../action"
require "../native/main_thread"

{% if flag?(:macos) || flag?(:ios) %}
  module UI
    module Native
      # The SwiftKit entry points in `Sources/AssetPipelineSwiftKit/Surfaces/`.
      @[Link(framework: "QuartzCore")]
      @[Link(framework: "Vision")]
      @[Link(framework: "ImageIO")]
      lib LibSwiftKitSurfaces
        # Sets the corner shape the SwiftUI facades draw rounded rectangles
        # with (a `UI::CornerShape` value). Main thread only.
        fun apsk_set_corner_shape(shape : Int32)
        # The corner shape the SwiftUI facades use now.
        fun apsk_corner_shape : Int32

        # A round, layer-backed view of *diameter* points showing *initials*
        # on the RGBA fill (+1 retained). Main thread only.
        fun apsk_avatar_make(diameter : Float64, initials : UInt8*, r : Float64, g : Float64, b : Float64, a : Float64) : Void*
        # Decodes the photo at *path* to at most *max_pixels* on its longest
        # side, upright, and, when *detect_faces* is 1, runs Vision face
        # detection on it. Writes the image size and the largest face
        # (top-left origin, pixels) to *out_numbers* (6 values) and the
        # decoded image (+1 retained) to *out_image*. Returns the number of
        # faces, -1 when the photo cannot be read, or -2 when called on the
        # main thread (it refuses).
        fun apsk_avatar_load(path : UInt8*, max_pixels : Float64, detect_faces : Int32, out_numbers : Float64*, out_image : Void**) : Int32
        # A square cut of *image* (+1 retained); releases *image*. Refuses on
        # the main thread (returns NULL and releases nothing).
        fun apsk_avatar_crop(image : Void*, x : Float64, y : Float64, side : Float64) : Void*
        # Puts *image* (+1, consumed) on the avatar *view*, fading it in over
        # *fade_seconds* on the cubic Bézier, or a *reduced_seconds*
        # cross-fade under Reduce Motion. Main thread only.
        fun apsk_avatar_show(view : Void*, image : Void*, fade_seconds : Float64, x1 : Float64, y1 : Float64,
                             x2 : Float64, y2 : Float64, reduced_seconds : Float64)
        # Releases an image the pipeline handed out and will not show.
        fun apsk_avatar_release_image(image : Void*)
        # How many face detections ran, and how many were asked for on the
        # main thread (and refused). For specs and the lane.
        fun apsk_avatar_detection_count : Int32
        fun apsk_avatar_refused_on_main_count : Int32
        # 1 once *view* shows a photo.
        fun apsk_avatar_shows_photo(view : Void*) : Int32
      end

      # Finds an avatar's crop off the main thread and shows the photo.
      module AvatarPhoto
        Log = ::Log.for(self)

        # The decode size: three times the largest avatar a screen shows at
        # 2x, so a face cut out of a wide photo stays sharp.
        MAX_DECODE_PIXELS = 1536.0

        # How many crops are kept; past it the oldest is dropped (it is
        # detected again if its photo shows again).
        MAX_KEPT_CROPS = 256

        @@crop_lock = Mutex.new
        @@list_of_crops = {} of String => AssetPipeline::Images::FaceCrop

        # The face-aware crop found earlier for *image_source*, if any.
        def self.cached_crop(image_source : String) : AssetPipeline::Images::FaceCrop?
          @@crop_lock.synchronize { @@list_of_crops[image_source]? }
        end

        # Forgets every crop (specs).
        def self.clear_crops : Nil
          @@crop_lock.synchronize { @@list_of_crops.clear }
        end

        # Starts loading *avatar*'s photo into *native_view*, which must stay
        # alive until the photo is shown (the block holds it). Called on the
        # main thread; returns at once.
        def self.load(native_view : UI::NativeView, avatar : UI::Avatar, motion : UI::Motion = UI::Motion.default) : Nil
          return unless avatar.has_image?
          image_source = avatar.image_source
          crop_mode = avatar.crop_mode
          UI::ActionWorkers.spawn_worker("ui-avatar-photo") do
            if cropped_image = crop_off_main_thread(image_source, crop_mode)
              UI::MainQueue.post { show(native_view, cropped_image, motion) }
            end
          end
        rescue UI::ActionWorkers::NoActionWorkersError
          # A build with no worker contexts keeps the initials: the photo is
          # never decoded on the main thread.
          Log.warn { "avatar photo #{image_source} not loaded: this build has no ui-work execution context" }
        end

        # Decodes, detects (once per image) and crops. Runs on a worker. Only
        # face-aware crops are kept: a center crop needs no detection, and
        # keeping it would hide the face from a face-aware avatar of the same
        # photo.
        def self.crop_off_main_thread(image_source : String, crop_mode : UI::Avatar::CropMode) : Void*?
          known_crop = crop_mode.face_aware? ? cached_crop(image_source) : nil
          detect_faces = crop_mode.face_aware? && known_crop.nil?
          numbers = StaticArray(Float64, 6).new(0.0)
          decoded_image = Pointer(Void).null
          face_count = LibSwiftKitSurfaces.apsk_avatar_load(image_source, MAX_DECODE_PIXELS, detect_faces ? 1 : 0,
            numbers.to_unsafe, pointerof(decoded_image))
          if face_count < 0 || decoded_image.null?
            Log.warn { "avatar photo #{image_source} was not loaded (#{face_count == -2 ? "asked on the main thread" : "unreadable"})" }
            return nil
          end
          image_size = AssetPipeline::Images::FaceCrop::Size.new(numbers[0], numbers[1])
          crop = known_crop || crop_for(face_count, numbers, image_size, crop_mode)
          remember(image_source, crop) if detect_faces
          square = crop.square
          LibSwiftKitSurfaces.apsk_avatar_crop(decoded_image, square.x, square.y, square.width)
        end

        private def self.crop_for(face_count : Int32, numbers : StaticArray(Float64, 6), image_size : AssetPipeline::Images::FaceCrop::Size,
                                  crop_mode : UI::Avatar::CropMode) : AssetPipeline::Images::FaceCrop
          if crop_mode.face_aware? && face_count > 0
            face = AssetPipeline::Images::FaceCrop::Rect.new(numbers[2], numbers[3], numbers[4], numbers[5])
            AssetPipeline::Images::FaceCrop.around(face, image_size)
          else
            AssetPipeline::Images::FaceCrop.center(image_size)
          end
        end

        private def self.remember(image_source : String, crop : AssetPipeline::Images::FaceCrop) : Nil
          @@crop_lock.synchronize do
            @@list_of_crops.delete(image_source)
            @@list_of_crops.shift if @@list_of_crops.size >= MAX_KEPT_CROPS
            @@list_of_crops[image_source] = crop
          end
        end

        private def self.show(native_view : UI::NativeView, cropped_image : Void*, motion : UI::Motion) : Nil
          unless native_view.handle.valid?
            LibSwiftKitSurfaces.apsk_avatar_release_image(cropped_image)
            return
          end
          x1, y1, x2, y2 = motion.ease_out.control_points
          LibSwiftKitSurfaces.apsk_avatar_show(native_view.handle.ptr!, cropped_image, motion.duration_fast.total_seconds,
            x1, y1, x2, y2, motion.duration_reduced_motion.total_seconds)
        end
      end
    end
  end
{% end %}
