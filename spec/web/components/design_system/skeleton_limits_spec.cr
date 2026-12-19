require "../../spec_helper"
require "../../../../src/asset_pipeline/design_system"

private def render_skeleton(count : String?, shape : String = "text") : String
  skeleton = if count
               Components::DesignSystem::Skeleton.new(count: count, shape: shape)
             else
               Components::DesignSystem::Skeleton.new(shape: shape)
             end
  skeleton.render.to_s
end

private def rendered_placeholder_count(count : String?) : Int32
  render_skeleton(count).scan(%(<span class="am-skeleton__item)).size
end

describe Components::DesignSystem::Skeleton do
  describe "#render_content" do
    context "at the boundary: count" do
      it "renders one full line for 1" do
        rendered_placeholder_count("1").should eq(1)
        render_skeleton("1").should contain(%(<span class="am-skeleton__item" aria-hidden="true"></span></div>))
      end

      it "renders all 20 lines at the cap" do
        Components::DesignSystem::Skeleton::MAX_COUNT.should eq(20_u8)
        rendered_placeholder_count("20").should eq(20)
      end

      it "keeps the requested count immediately below the cap" do
        rendered_placeholder_count("19").should eq(19)
      end

      it "uses three lines when count is absent" do
        rendered_placeholder_count(nil).should eq(3)
      end
    end

    context "just past the boundary: count" do
      it "clamps zero and negative counts to one line" do
        {"0", "-1", "-2147483648"}.each do |count|
          rendered_placeholder_count(count).should eq(1)
        end
      end

      it "clamps 21 to 20 lines" do
        rendered_placeholder_count("21").should eq(20)
      end

      it "bounds the largest parsed count before rendering" do
        # Check a small overrun first so a missing clamp fails before the large request.
        rendered_placeholder_count("21").should eq(20)
        rendered_placeholder_count(Int32::MAX.to_s).should eq(20)
      end

      it "shortens only the final line after clamping" do
        html = render_skeleton("21")
        html.scan("am-skeleton__item--short").size.should eq(1)
        html.should contain(%(<span class="am-skeleton__item am-skeleton__item--short" aria-hidden="true"></span></div>))
      end

      it "limits the block shape to the same number of hidden placeholders" do
        html = render_skeleton("21", "block")
        html.scan(%(<span class="am-skeleton__item am-skeleton__item--block" aria-hidden="true"></span>)).size.should eq(20)
      end

      it "uses three lines for empty, malformed and non-finite counts" do
        {"", "many", "1.5", "NaN", "Infinity", "-Infinity"}.each do |count|
          rendered_placeholder_count(count).should eq(3)
        end
      end

      it "keeps the three-line fallback outside the Int32 parser's range" do
        {"-2147483649", "2147483648", "9" * 4096}.each do |count|
          rendered_placeholder_count(count).should eq(3)
        end
      end
    end
  end
end
