require "../../spec_helper"
require "../../../../src/components/safe/safe_srcset"

private def image_candidate(descriptor : String) : String
  "photo.jpg #{descriptor}"
end

private def expect_invalid_descriptor(descriptor : String, prefix : String = "") : Nil
  candidate = image_candidate(descriptor)
  srcset = "#{prefix}#{candidate}"
  expected = "SafeSrcSet: invalid descriptor #{descriptor.inspect} on candidate #{candidate.inspect} (expected a positive integer with w or a positive finite number with x)"
  expect_raises(Components::SafeSrcSet::UnsafeSrcSetError, /\A#{Regex.escape(expected)}\z/) do
    Components::SafeSrcSet.parse!(srcset)
  end
  Components::SafeSrcSet.parse(srcset).should be_nil
end

describe Components::SafeSrcSet do
  describe ".parse!" do
    context "at the boundary: width descriptors" do
      it "accepts one pixel, including leading zeros" do
        {"1w", "001w"}.each do |descriptor|
          candidate = image_candidate(descriptor)
          Components::SafeSrcSet.parse!(candidate).to_s.should eq(candidate)
        end
      end

      it "keeps widths beyond machine integer limits as decimal text" do
        candidate = image_candidate(%(#{"9" * 4096}w))
        Components::SafeSrcSet.parse!(candidate).to_s.should eq(candidate)
      end

      it "parses a list of widths" do
        srcset = "small.jpg 480w, large.jpg 1080w"
        Components::SafeSrcSet.parse!(srcset).to_s.should eq(srcset)
      end
    end

    context "just past the boundary: width descriptors" do
      {"0w", "000w", "1.5w", "1.0w", ".5w", "-1w", "+1w", "1e2w", "1W", "w", "١w", "NaNw", "Infinityw"}.each do |descriptor|
        it "refuses #{descriptor.inspect} as a width" do
          expect_invalid_descriptor(descriptor)
        end
      end

      it "refuses the entire list when the last width is fractional" do
        expect_invalid_descriptor("1.5w", "small.jpg 1w, ")
      end
    end

    context "at the boundary: density descriptors" do
      it "accepts the smallest and largest positive finite Float64 densities" do
        {"5e-324x", "1.7976931348623157e308x"}.each do |descriptor|
          candidate = image_candidate(descriptor)
          Components::SafeSrcSet.parse!(candidate).to_s.should eq(candidate)
        end
      end

      it "preserves integral, fractional and exponential densities" do
        {"1x", "1.5x", ".5x", "0.01x", "1E+2x", ".75e-1x"}.each do |descriptor|
          candidate = image_candidate(descriptor)
          Components::SafeSrcSet.parse!(candidate).to_s.should eq(candidate)
        end
      end

      it "parses a list of densities" do
        srcset = "photo.jpg 1x, photo-2x.jpg 2x"
        Components::SafeSrcSet.parse!(srcset).to_s.should eq(srcset)
      end
    end

    context "just past the boundary: density descriptors" do
      {"0x", "0.0x", ".0x", "0e4x", "-1x", "+1x", "1.x", "1X", "x", "1e+x", "1e-324x", "1.7976931348623159e308x", "NaNx", "Infinityx", "-Infinityx"}.each do |descriptor|
        it "refuses #{descriptor.inspect} as a density" do
          expect_invalid_descriptor(descriptor)
        end
      end

      it "refuses an overflowing decimal density" do
        expect_invalid_descriptor(%(#{"9" * 4096}x))
      end

      it "refuses the entire list when the last density is zero" do
        expect_invalid_descriptor("0x", "small.jpg 1x, ")
      end
    end

    context "at the boundary: one candidate" do
      it "accepts a URL without a descriptor" do
        Components::SafeSrcSet.parse!("photo.jpg").to_s.should eq("photo.jpg")
      end
    end

    context "just past the boundary: missing or malformed candidates" do
      it "refuses an empty list and separators alone" do
        {"", " ", " , ,"}.each do |srcset|
          expect_raises(Components::SafeSrcSet::UnsafeSrcSetError, /\ASafeSrcSet: empty srcset\z/) do
            Components::SafeSrcSet.parse!(srcset)
          end
          Components::SafeSrcSet.parse(srcset).should be_nil
        end
      end

      it "refuses an unknown descriptor and multiple descriptors on one URL" do
        {"not-a-descriptor", "1x 2x", "1w 2x", "1x\n2x"}.each do |descriptor|
          expect_invalid_descriptor(descriptor)
        end
      end

      it "rejects the whole list when one URL is unsafe" do
        srcset = "safe.jpg 1x, javascript:alert(1) 2x"
        expect_raises(Components::SafeURL::UnsafeURLError, /\ASafeURL: scheme "javascript" is not allowed in "javascript:alert\(1\)" \(allowed: http, https, mailto, tel\); relative URLs need no scheme\z/) do
          Components::SafeSrcSet.parse!(srcset)
        end
        Components::SafeSrcSet.parse(srcset).should be_nil
      end
    end
  end
end
