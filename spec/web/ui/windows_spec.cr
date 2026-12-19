require "spec"
require "../../../src/ui"

describe UI::WindowConfiguration do
  it "keeps window identity and chrome intent together" do
    configuration = UI::WindowConfiguration.new(
      "Asset Pipeline",
      subtitle: "Preview shell",
      preferred_size: UI::WindowSize.new(1280.0, 860.0),
      minimum_size: UI::WindowSize.new(960.0, 720.0),
      maximum_size: UI::WindowSize.new(1600.0, 1000.0),
      titlebar_style: UI::WindowTitlebarStyle::UnifiedCompact,
      shows_titlebar: true,
      shows_toolbar: false,
      allows_full_screen: false,
      resizable: true
    )

    configuration.title.should eq("Asset Pipeline")
    configuration.subtitle.should eq("Preview shell")
    configuration.display_title.should eq("Asset Pipeline — Preview shell")
    configuration.preferred_width.should eq(1280.0)
    configuration.preferred_height.should eq(860.0)
    configuration.normalized_preferred_size.should eq(UI::WindowSize.new(1280.0, 860.0))
    configuration.titlebar_style.should eq(UI::WindowTitlebarStyle::UnifiedCompact)
    configuration.shows_titlebar.should be_true
    configuration.shows_toolbar.should be_false
    configuration.allows_full_screen.should be_false
    configuration.resizable.should be_true
  end

  it "clamps a preferred size to the configured bounds" do
    configuration = UI::WindowConfiguration.new(
      "Editor",
      preferred_size: UI::WindowSize.new(2048.0, 1200.0),
      minimum_size: UI::WindowSize.new(960.0, 720.0),
      maximum_size: UI::WindowSize.new(1440.0, 900.0)
    )

    configuration.normalized_preferred_size.should eq(UI::WindowSize.new(1440.0, 900.0))
    configuration.size_summary.should eq("1440.0 x 900.0")
  end
end

describe UI::Windows do
  it "builds a configuration from plain window intent" do
    configuration = UI::Windows.configure(
      title: "Library",
      subtitle: "Inspection",
      preferred_width: 1180.0,
      preferred_height: 820.0,
      minimum_width: 960.0,
      minimum_height: 720.0,
      titlebar_style: UI::WindowTitlebarStyle::Standard,
      shows_toolbar: true,
      allows_full_screen: true,
      resizable: false
    )

    configuration.title.should eq("Library")
    configuration.subtitle.should eq("Inspection")
    configuration.preferred_size.should eq(UI::WindowSize.new(1180.0, 820.0))
    configuration.minimum_size.should eq(UI::WindowSize.new(960.0, 720.0))
    configuration.maximum_size.should be_nil
    configuration.titlebar_style.should eq(UI::WindowTitlebarStyle::Standard)
    configuration.resizable.should be_false
  end

  it "rejects half-specified sizes" do
    expect_raises(ArgumentError, "window width and height must be provided together") do
      UI::Windows.configure(
        title: "Broken",
        preferred_width: 1024.0
      )
    end
  end
end

describe UI::WindowSize do
  describe "#clamp" do
    minimum = UI::WindowSize.new(400.0, 300.0)
    maximum = UI::WindowSize.new(1600.0, 1000.0)

    it "keeps a size between the bounds" do
      UI::WindowSize.new(800.0, 600.0).clamp(minimum, maximum).should eq(UI::WindowSize.new(800.0, 600.0))
    end

    context "at the boundary: the minimum and the maximum" do
      it "keeps a size at the minimum and at the maximum" do
        minimum.clamp(minimum, maximum).should eq(minimum)
        maximum.clamp(minimum, maximum).should eq(maximum)
      end

      it "leaves a side with no bound as it is" do
        UI::WindowSize.new(-1.0, 1.0e9).clamp.should eq(UI::WindowSize.new(-1.0, 1.0e9))
      end
    end

    context "just past the boundary: one float step outside either bound, and crossed bounds" do
      it "raises a size one float step under the minimum to it and lowers one over the maximum to it" do
        UI::WindowSize.new(400.0.prev_float, 300.0.prev_float).clamp(minimum, maximum).should_not eq(UI::WindowSize.new(400.0.prev_float, 300.0.prev_float))
        UI::WindowSize.new(400.0.prev_float, 300.0.prev_float).clamp(minimum, maximum).should eq(minimum)
        UI::WindowSize.new(1600.0.next_float, 1000.0.next_float).clamp(minimum, maximum).should eq(maximum)
      end

      it "lets the maximum win when the bounds cross" do
        UI::WindowSize.new(700.0, 700.0).clamp(UI::WindowSize.new(1000.0, 1000.0), UI::WindowSize.new(500.0, 500.0)).should eq(UI::WindowSize.new(500.0, 500.0))
      end
    end
  end
end

describe UI::Windows do
  describe "#configure" do
    it "keeps a preferred size" do
      UI::Windows.configure(title: "Main", preferred_width: 800.0, preferred_height: 600.0).preferred_size.should eq(UI::WindowSize.new(800.0, 600.0))
    end

    context "at the boundary: a width and height together, or neither" do
      it "takes both or neither" do
        UI::Windows.configure(title: "Both", minimum_width: 1.0, minimum_height: 1.0).minimum_size.should eq(UI::WindowSize.new(1.0, 1.0))
        UI::Windows.configure(title: "Neither").minimum_size.should be_nil
      end
    end

    context "just past the boundary: a width or a height alone" do
      it "refuses either one alone with ArgumentError" do
        expect_raises(ArgumentError, /window width and height must be provided together/) do
          UI::Windows.configure(title: "Width only", preferred_width: 640.0)
        end
        expect_raises(ArgumentError, /window width and height must be provided together/) do
          UI::Windows.configure(title: "Height only", maximum_height: 480.0)
        end
      end
    end
  end
end
