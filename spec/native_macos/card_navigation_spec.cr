require "spec"
require "../../src/ui"

{% if flag?(:macos) %}
  describe UI::NavigationLink do
    describe "#source_card" do
      it "mounts the destination first and the matching card second" do
        link = UI::NavigationLink.new("Details", UI::Label.new("Job"))
        renderer = UI::AppKit::Renderer.new
        link.source_card.should be_nil
        renderer.full_remount(link).children.size.should eq(1)
        link.source_card = UI::Card.new(UI::Label.new("Job details"))
        renderer.full_remount(link).children.size.should eq(2)
        link.source_card = nil
        renderer.full_remount(link).children.size.should eq(1)
      end

      context "at the boundary" do
        it "keeps an empty label when a card provides the source" do
          link = UI::NavigationLink.new("", UI::Label.new("Job"))
          link.source_card = UI::Card.new(UI::Label.new("Job details"))
          UI::AppKit::Renderer.new.full_remount(link).children.size.should eq(2)
        end
      end

      context "just past the boundary" do
        it "does not reuse a missing card" do
          link = UI::NavigationLink.new("", UI::Label.new("Job"))
          UI::AppKit::Renderer.new.full_remount(link).children.size.should_not eq(2)
        end
      end
    end
  end
{% end %}
