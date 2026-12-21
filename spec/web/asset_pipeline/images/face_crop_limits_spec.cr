require "../../spec_helper"
require "../../../../src/asset_pipeline/images/face_crop_manifest"

private alias FaceCrop = AssetPipeline::Images::FaceCrop
private alias FaceCropManifest = AssetPipeline::Images::FaceCropManifest

private def image_size(width : Float64, height : Float64) : FaceCrop::Size
  FaceCrop::Size.new(width, height)
end

private def square(side : Float64) : FaceCrop::Rect
  FaceCrop::Rect.new(0.0, 0.0, side, side)
end

private def face_at(x : Float64, y : Float64, side : Float64) : FaceCrop::Rect
  FaceCrop::Rect.new(x, y, side, side)
end

private def manifest_from(json : String) : FaceCropManifest
  FaceCropManifest.new(Hash(String, FaceCropManifest::Entry).from_json(json))
end

describe AssetPipeline::Images::FaceCrop do
  describe ".new" do
    it "keeps a typical image size, square and origin" do
      crop = FaceCrop.new(image_size(1200.0, 800.0), FaceCrop::Rect.new(200.0, 0.0, 800.0, 800.0), FaceCrop::Origin::Face)
      crop.image_size.should eq(image_size(1200.0, 800.0))
      crop.square.should eq(FaceCrop::Rect.new(200.0, 0.0, 800.0, 800.0))
      crop.from_face?.should be_true
    end

    context "at the boundary: the smallest image size" do
      it "accepts the smallest positive width and height" do
        crop = FaceCrop.new(image_size(Float64::MIN_POSITIVE, Float64::MIN_POSITIVE), square(1.0), FaceCrop::Origin::Center)
        crop.image_size.width.should eq(Float64::MIN_POSITIVE)
        crop.image_size.height.should eq(Float64::MIN_POSITIVE)
      end
    end

    context "just past the boundary: a zero, negative or NaN image size" do
      it "refuses a zero, negative or NaN width" do
        [0.0, -0.0, -Float64::MIN_POSITIVE, Float64::NAN].each do |width|
          expect_raises(FaceCrop::InvalidCropError, /\Aan image to crop needs a positive size, got /) do
            FaceCrop.new(image_size(width, 10.0), square(1.0), FaceCrop::Origin::Center)
          end
        end
      end

      it "refuses a zero, negative or NaN height" do
        [0.0, -0.0, -Float64::MIN_POSITIVE, Float64::NAN].each do |height|
          expect_raises(FaceCrop::InvalidCropError, /\Aan image to crop needs a positive size, got /) do
            FaceCrop.new(image_size(10.0, height), square(1.0), FaceCrop::Origin::Center)
          end
        end
      end

      it "raises an ArgumentError subclass" do
        expect_raises(ArgumentError, /needs a positive size/) do
          FaceCrop.new(image_size(0.0, 0.0), square(1.0), FaceCrop::Origin::Center)
        end
      end
    end

    context "at the boundary: the largest image size (no upper bound: an infinite size is accepted today)" do
      it "accepts the largest finite width and height" do
        crop = FaceCrop.new(image_size(Float64::MAX, Float64::MAX), square(1.0), FaceCrop::Origin::Center)
        crop.image_size.width.should eq(Float64::MAX)
        crop.image_size.height.should eq(Float64::MAX)
      end

      it "has no upper edge: an infinite size is accepted today" do
        crop = FaceCrop.new(image_size(Float64::INFINITY, Float64::INFINITY), square(1.0), FaceCrop::Origin::Center)
        crop.image_size.width.should eq(Float64::INFINITY)
      end
    end

    context "at the boundary: the smallest square side" do
      it "accepts the smallest positive side" do
        crop = FaceCrop.new(image_size(10.0, 10.0), square(Float64::MIN_POSITIVE), FaceCrop::Origin::Face)
        crop.square.width.should eq(Float64::MIN_POSITIVE)
      end
    end

    context "at the boundary: the largest square side (no upper bound: an infinite side is accepted today)" do
      it "accepts the largest finite side" do
        crop = FaceCrop.new(image_size(10.0, 10.0), square(Float64::MAX), FaceCrop::Origin::Face)
        crop.square.width.should eq(Float64::MAX)
        crop.square.height.should eq(Float64::MAX)
      end

      it "has no upper edge: an infinite side is accepted today" do
        crop = FaceCrop.new(image_size(10.0, 10.0), square(Float64::INFINITY), FaceCrop::Origin::Face)
        crop.square.width.should eq(Float64::INFINITY)
      end
    end

    context "just past the boundary: a zero, negative or NaN square side" do
      it "refuses a zero, negative or NaN width or height" do
        [0.0, -Float64::MIN_POSITIVE, Float64::NAN].each do |side|
          expect_raises(FaceCrop::InvalidCropError, /\Aa crop square needs a positive side, got /) do
            FaceCrop.new(image_size(10.0, 10.0), FaceCrop::Rect.new(0.0, 0.0, side, 1.0), FaceCrop::Origin::Face)
          end
          expect_raises(FaceCrop::InvalidCropError, /\Aa crop square needs a positive side, got /) do
            FaceCrop.new(image_size(10.0, 10.0), FaceCrop::Rect.new(0.0, 0.0, 1.0, side), FaceCrop::Origin::Face)
          end
        end
      end
    end
  end

  describe ".around" do
    it "cuts a square FACE_SPAN face widths wide around a face in the middle of the image" do
      crop = FaceCrop.around(face_at(400.0, 400.0, 100.0), image_size(1000.0, 1000.0))
      crop.square.width.should be_close(220.0, 1e-9)
      crop.square.height.should be_close(220.0, 1e-9)
      crop.from_face?.should be_true
    end

    context "at the boundary: the square reaches the shortest side" do
      it "keeps FACE_SPAN face widths when that equals the shortest side" do
        # 2.2 * 250 = 550, the image's shortest side.
        crop = FaceCrop.around(face_at(100.0, 100.0, 250.0), image_size(1000.0, 550.0))
        crop.square.width.should be_close(550.0, 1e-9)
      end
    end

    context "just past the boundary: the square would pass the shortest side" do
      it "clamps the side to the shortest side of the image" do
        crop = FaceCrop.around(face_at(100.0, 100.0, 251.0), image_size(1000.0, 550.0))
        crop.square.width.should_not be_close(2.2 * 251.0, 1e-9)
        crop.square.width.should eq(550.0)
        crop.square.height.should eq(550.0)
      end
    end

    context "at the boundary: the left and top edges of the image" do
      it "clamps a square that would start before the image to 0" do
        crop = FaceCrop.around(face_at(0.0, 0.0, 100.0), image_size(1000.0, 1000.0))
        crop.square.x.should eq(0.0)
        crop.square.y.should eq(0.0)
      end
    end

    context "at the boundary: the right and bottom edges of the image" do
      it "clamps a square that would end past the image to size minus side" do
        crop = FaceCrop.around(face_at(950.0, 950.0, 100.0), image_size(1000.0, 1000.0))
        crop.square.x.should be_close(780.0, 1e-9)
        crop.square.y.should be_close(780.0, 1e-9)
      end
    end
  end

  describe ".around_largest_face" do
    it "cuts around the largest of several faces" do
      crop = FaceCrop.around_largest_face([face_at(100.0, 100.0, 50.0), face_at(500.0, 300.0, 100.0)], image_size(1200.0, 800.0))
      crop.from_face?.should be_true
      crop.square.width.should be_close(220.0, 1e-9)
    end

    context "at the boundary: exactly one face" do
      it "cuts around the face when the list holds exactly one" do
        crop = FaceCrop.around_largest_face([face_at(500.0, 300.0, 100.0)], image_size(1200.0, 800.0))
        crop.from_face?.should be_true
      end
    end

    context "just past the boundary: an empty face list" do
      it "falls back to the center square for an empty list" do
        crop = FaceCrop.around_largest_face([] of FaceCrop::Rect, image_size(1200.0, 800.0))
        crop.from_face?.should be_false
        crop.square.should eq(FaceCrop::Rect.new(200.0, 0.0, 800.0, 800.0))
      end
    end
  end
end

describe AssetPipeline::Images::FaceCropManifest do
  describe ".read" do
    it "reads back a manifest that #write wrote" do
      path = File.join(Dir.tempdir, "face_crop_limits_round_trip_#{Random::Secure.hex(6)}.json")
      begin
        written = FaceCropManifest.new
        written.record("ada.jpg", FaceCrop.new(image_size(1200.0, 800.0), FaceCrop::Rect.new(200.0, 0.0, 800.0, 800.0), FaceCrop::Origin::Face))
        written.write(path)
        crop = FaceCropManifest.read(path).crop_for("ada.jpg").should_not be_nil
        crop.square.should eq(FaceCrop::Rect.new(200.0, 0.0, 800.0, 800.0))
      ensure
        File.delete?(path)
      end
    end

    context "at the boundary: an existing manifest file" do
      it "reads the entries the file holds" do
        path = File.join(Dir.tempdir, "face_crop_limits_present_#{Random::Secure.hex(6)}.json")
        begin
          File.write(path, %({"ada.jpg":{"image_width":1200.0,"image_height":800.0,"square_x":200.0,"square_y":0.0,"square_side":800.0,"from_face":true}}))
          manifest = FaceCropManifest.read(path)
          manifest.list_of_entries.keys.should eq(["ada.jpg"])
          crop = manifest.crop_for("ada.jpg").should_not be_nil
          crop.square.should eq(FaceCrop::Rect.new(200.0, 0.0, 800.0, 800.0))
          crop.from_face?.should be_true
        ensure
          File.delete?(path)
        end
      end
    end

    context "just past the boundary: no manifest file" do
      it "falls back to an empty manifest when the file is missing" do
        path = File.join(Dir.tempdir, "face_crop_limits_missing_#{Random::Secure.hex(6)}.json")
        manifest = FaceCropManifest.read(path)
        manifest.list_of_entries.should be_empty
        manifest.crop_for("ada.jpg").should be_nil
      end
    end
  end

  describe "#crop_for" do
    it "returns the stored crop for a typical entry and nil for an image it does not hold" do
      manifest = manifest_from(%({"ada.jpg":{"image_width":1200.0,"image_height":800.0,"square_x":200.0,"square_y":0.0,"square_side":800.0,"from_face":true}}))
      crop = manifest.crop_for("ada.jpg").should_not be_nil
      crop.square.should eq(FaceCrop::Rect.new(200.0, 0.0, 800.0, 800.0))
      manifest.crop_for("grace.jpg").should be_nil
    end

    context "at the boundary: the smallest positive stored sizes" do
      it "returns the crop for an entry whose sizes are all Float64::MIN_POSITIVE" do
        min = Float64::MIN_POSITIVE
        manifest = manifest_from(%({"ada.jpg":{"image_width":#{min},"image_height":#{min},"square_x":0.0,"square_y":0.0,"square_side":#{min},"from_face":false}}))
        crop = manifest.crop_for("ada.jpg").should_not be_nil
        crop.image_size.should eq(image_size(min, min))
        crop.square.width.should eq(min)
      end
    end

    context "just past the boundary: a stored zero size" do
      it "refuses a stored entry with a zero image width with the crop's error" do
        manifest = manifest_from(%({"ada.jpg":{"image_width":0.0,"image_height":10.0,"square_x":0.0,"square_y":0.0,"square_side":1.0,"from_face":true}}))
        expect_raises(FaceCrop::InvalidCropError, /\Aan image to crop needs a positive size, got /) { manifest.crop_for("ada.jpg") }
      end

      it "refuses a stored entry with a zero image height with the crop's error" do
        manifest = manifest_from(%({"ada.jpg":{"image_width":10.0,"image_height":0.0,"square_x":0.0,"square_y":0.0,"square_side":1.0,"from_face":true}}))
        expect_raises(FaceCrop::InvalidCropError, /\Aan image to crop needs a positive size, got /) { manifest.crop_for("ada.jpg") }
      end

      it "refuses a stored entry with a zero square side with the crop's error" do
        manifest = manifest_from(%({"ada.jpg":{"image_width":10.0,"image_height":10.0,"square_x":0.0,"square_y":0.0,"square_side":0.0,"from_face":true}}))
        expect_raises(FaceCrop::InvalidCropError, /\Aa crop square needs a positive side, got /) { manifest.crop_for("ada.jpg") }
      end
    end
  end
end
