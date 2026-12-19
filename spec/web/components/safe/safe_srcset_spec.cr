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

    # "0w", "1.5w" and "0x" are accepted by the current descriptor pattern; the HTML Living Standard
    # (4.8.4.2.1) allows only integers above zero for w descriptors and densities above zero for x
    # descriptors. Tracked in #196.
    context "at the boundary: the smallest whole and fractional descriptors of both kinds" do
      it "accepts the smallest whole and fractional descriptors of both kinds" do
        Components::SafeSrcSet.parse!("a.jpg 0w, b.jpg 0x, c.jpg 1.5x, d.jpg 1.5w").to_s.should eq("a.jpg 0w, b.jpg 0x, c.jpg 1.5x, d.jpg 1.5w")
      end
    end

    context "just past the boundary: malformed and doubled descriptors" do
      it "refuses a fraction without a leading digit, a trailing dot, a sign and an uppercase unit" do
        {".5x", "1.x", "-1x", "1X"}.each do |descriptor|
          expect_raises(Components::SafeSrcSet::UnsafeSrcSetError, /invalid descriptor "#{Regex.escape(descriptor)}"/) do
            Components::SafeSrcSet.parse!("a.jpg #{descriptor}")
          end
        end
      end

      it "refuses a second descriptor on one candidate" do
        expect_raises(Components::SafeSrcSet::UnsafeSrcSetError, /invalid descriptor "1x 2x"/) do
          Components::SafeSrcSet.parse!("a.jpg 1x 2x")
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
