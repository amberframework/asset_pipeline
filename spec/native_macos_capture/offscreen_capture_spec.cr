require "spec"
require "../../src/ui/native/main_thread"

{% if flag?(:macos) %}
  @[Link(framework: "AppKit")]
  @[Link(framework: "CoreGraphics")]
  @[Link(framework: "ImageIO")]
  @[Link(framework: "QuartzCore")]
  lib LibOffscreenCapture
    fun objc_capture_view_offscreen(pair : Void*, path : UInt8*, width : Float64, height : Float64) : LibC::Int
    fun ap_probe_capture(path : UInt8*, width : Float64, height : Float64, accessed : Bool*) : LibC::Int
    fun ap_capture_with_cache(path : UInt8*, width : Float64, height : Float64,
                              cached_width : UInt16, cached_height : UInt16, replaced : Bool*) : LibC::Int
  end

  private MAX_CAPTURE_POINTS = 2048.0

  private def expect_capture_rejection(width : Float64, height : Float64) : Nil
    path = File.tempname("offscreen", ".png")
    LibOffscreenCapture.ap_probe_capture(path, width, height, out accessed).should eq(0)
    accessed.should be_false
    File.exists?(path).should be_false
  end

  private def expect_capture_png(scale : String?, width : Float64, height : Float64,
                                 cached : Tuple(UInt16, UInt16), expected : Tuple(UInt16, UInt16)) : Nil
    previous_scale = ENV["HIG_CAPTURE_2X"]?
    path = File.tempname("offscreen", ".png")
    begin
      ENV["HIG_CAPTURE_2X"] = scale
      LibOffscreenCapture.ap_capture_with_cache(path, width, height, cached[0], cached[1], out replaced).should eq(1)
      replaced.should eq(cached != expected)
      File.open(path) do |png|
        # PNG's IHDR stores both pixel counts as unsigned big-endian 32-bit integers.
        png.read_string(16).should eq("\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR")
        png.read_bytes(UInt32, IO::ByteFormat::BigEndian).should eq(expected[0])
        png.read_bytes(UInt32, IO::ByteFormat::BigEndian).should eq(expected[1])
      end
    ensure
      ENV["HIG_CAPTURE_2X"] = previous_scale
      File.delete?(path)
    end
  end

  describe "objc_capture_view_offscreen" do
    it "rejects a null window pair" do
      LibOffscreenCapture.objc_capture_view_offscreen(nil, File.tempname, 1.0, 1.0).should eq(0)
    end

    it "rejects a null output path before accessing the view" do
      LibOffscreenCapture.ap_probe_capture(nil, 1.0, 1.0, out accessed).should eq(0)
      accessed.should be_false
    end

    {0.0, -1.0, 0.25, 0.5, 0.99, Float64::NAN, Float64::INFINITY, -Float64::INFINITY, MAX_CAPTURE_POINTS + 1.0}.each do |points|
      it "rejects width #{points} before accessing the view" do
        expect_capture_rejection(points, 1.0)
      end

      it "rejects height #{points} before accessing the view" do
        expect_capture_rejection(1.0, points)
      end
    end

    {nil, "0"}.each do |scale|
      it "keeps a 1×1 bitmap with HIG_CAPTURE_2X=#{scale.inspect}" do
        expect_capture_png(scale, 1.0, 1.0, {1_u16, 1_u16}, {1_u16, 1_u16})
      end
    end

    context "with HIG_CAPTURE_2X=1" do
      it "doubles a 1×1 bitmap at the minimum" do
        expect_capture_png("1", 1.0, 1.0, {1_u16, 1_u16}, {2_u16, 2_u16})
      end

      it "reuses an exact 2×2 bitmap at the minimum" do
        expect_capture_png("1", 1.0, 1.0, {2_u16, 2_u16}, {2_u16, 2_u16})
      end

      it "doubles fractional points before truncating to pixels" do
        expect_capture_png("1", 1.75, 2.5, {2_u16, 4_u16}, {3_u16, 5_u16})
      end

      it "allocates and writes a 4096×4096 PNG at the maximum" do
        expect_capture_png("1", MAX_CAPTURE_POINTS, MAX_CAPTURE_POINTS, {2048_u16, 2048_u16}, {4096_u16, 4096_u16})
      end

      {7_u16, 9_u16}.each do |width|
        it "replaces a bitmap with only the width wrong (#{width}×6)" do
          expect_capture_png("1", 4.0, 3.0, {width, 6_u16}, {8_u16, 6_u16})
        end
      end

      {5_u16, 7_u16}.each do |height|
        it "replaces a bitmap with only the height wrong (8×#{height})" do
          expect_capture_png("1", 4.0, 3.0, {8_u16, height}, {8_u16, 6_u16})
        end
      end
    end
  end
{% end %}
