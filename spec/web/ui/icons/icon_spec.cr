require "spec"
require "../../../../src/ui/icon"
require "../../support/phase04_compile_check"

describe UI::Icon do
  describe ".named" do
    it "takes a symbol that autocasts to a glyph" do
      icon = UI::Icon.named(:chevron_down)
      icon.glyph.should eq(UI::Icon::Glyph::ChevronDown)
      icon.filled?.should be_false
    end

    it "makes the filled variant" do
      UI::Icon.named(:bell, filled: true).filled?.should be_true
      UI::Icon.named(:bell).as_filled.should eq(UI::Icon.named(:bell, filled: true))
    end

    it "fails the build on a misspelled icon name" do
      status, output = Phase04CompileCheck.run(<<-CR)
        require "../../src/ui/icon"
        UI::Icon.named(:chevron_dwn)
        CR
      status.success?.should be_false
      output.should contain("chevron_dwn")
    end
  end

  describe "#sprite_id" do
    it "names the sprite symbol" do
      UI::Icon.named(:sparkle_filled).sprite_id.should eq("ap-icon-sparkle-filled")
      UI::Icon.named(:add).sprite_id.should eq("ap-icon-add")
    end
  end

  describe "#sprite_href" do
    it "points into the sprite at the default URL or a given one" do
      UI::Icon.named(:folder_open).sprite_href.should eq("/assets/ap-icons.svg#ap-icon-folder-open")
      UI::Icon.named(:pin).sprite_href("/static/ap-icons.svg").should eq("/static/ap-icons.svg#ap-icon-pin")
    end
  end
end
