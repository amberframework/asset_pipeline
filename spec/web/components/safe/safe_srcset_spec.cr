require "../../spec_helper"
require "../../../../src/components/safe/safe_srcset"

describe Components::SafeSrcSet do
  describe "valid srcset lists" do
    it "parses a width-descriptor list" do
      Components::SafeSrcSet.parse!("small.jpg 480w, large.jpg 1080w").to_s
        .should eq("small.jpg 480w, large.jpg 1080w")
    end

    it "parses a pixel-density-descriptor list" do
      Components::SafeSrcSet.parse!("photo.jpg 1x, photo-2x.jpg 2x").to_s
        .should eq("photo.jpg 1x, photo-2x.jpg 2x")
    end

    it "parses a single candidate with no descriptor" do
      Components::SafeSrcSet.parse!("photo.jpg").to_s.should eq("photo.jpg")
    end
  end

  describe "adversarial: a URL list, not a single URL" do
    it "rejects the whole value if ANY candidate URL is unsafe (fail closed)" do
      expect_raises(ArgumentError) do
        Components::SafeSrcSet.parse!("safe.jpg 1x, javascript:alert(1) 2x")
      end
    end

    it ".parse returns nil instead of raising when a candidate is unsafe" do
      Components::SafeSrcSet.parse("safe.jpg 1x, javascript:alert(1) 2x").should be_nil
    end

    it "rejects a malformed descriptor" do
      expect_raises(ArgumentError, "invalid descriptor") do
        Components::SafeSrcSet.parse!("photo.jpg not-a-descriptor")
      end
    end

    it "rejects an empty srcset" do
      expect_raises(ArgumentError, "empty srcset") do
        Components::SafeSrcSet.parse!("")
      end
    end
  end
end

describe Components::SafeSrcSet do
  describe ".parse! descriptor grammar" do
    it "keeps a 2x descriptor" do
      Components::SafeSrcSet.parse!("a.jpg 2x").to_s.should eq("a.jpg 2x")
    end

    # HTML Living Standard §4.8.4.2.1 (srcset), §§2.3.4.2–3 (numbers).
    it "preserves the exact byte length of a long width descriptor" do
      input = "photo.jpg #{"9" * 4096}w"
      output = Components::SafeSrcSet.parse!(input).to_s
      output.bytesize.should eq(input.bytesize)
      output.should eq(input)
    end

    context "at the boundary of a positive descriptor" do
      it "keeps positive integer widths and fractional or exponent densities" do
        {"1w", "01w", "99999999999w", "1x", ".5x", "1.5x", "0.01x", "1e-2x", ".5E+1x"}.each do |descriptor|
          candidate = "a.jpg #{descriptor}"
          Components::SafeSrcSet.parse!(candidate).to_s.should eq(candidate)
        end
      end
    end

    context "just past the boundary of a positive descriptor" do
      {"0w", "00w", "1.5w", "1e2w", "0x", "0.0x", ".0x", "0e2x", "1.x", "-1x",
       "+1x", "1X", "1x 2x", "1ex", "x", "w", "١w"}.each do |descriptor|
        it "refuses #{descriptor.inspect} and discards the entire list" do
          candidate = "b.jpg #{descriptor}"
          input = "a.jpg 1x, #{candidate}, c.jpg 3x"
          error = expect_raises(Components::SafeSrcSet::UnsafeSrcSetError) { Components::SafeSrcSet.parse!(input) }
          error.message.should eq(%(SafeSrcSet: invalid descriptor #{descriptor.inspect} on candidate #{candidate.inspect} (expected e.g. "2x" or "480w")))
          Components::SafeSrcSet.parse(input).should be_nil
        end
      end
    end
  end

  describe ".parse! candidate count" do
    it "keeps two candidates" do
      Components::SafeSrcSet.parse!("a.jpg 1x, b.jpg 2x").to_s.should eq("a.jpg 1x, b.jpg 2x")
    end

    context "at the boundary: one candidate" do
      it "accepts one candidate" do
        Components::SafeSrcSet.parse!("a.jpg").to_s.should eq("a.jpg")
      end
    end

    context "just past the boundary: no candidates" do
      it "refuses a value of only separators and an empty value" do
        {" , ,", ""}.each do |value|
          expect_raises(Components::SafeSrcSet::UnsafeSrcSetError, /\ASafeSrcSet: empty srcset\z/) { Components::SafeSrcSet.parse!(value) }
        end
      end
    end
  end
end
