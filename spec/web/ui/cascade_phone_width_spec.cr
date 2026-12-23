require "spec"
require "../../../samples/initiative-cross-platform-ui-demo/app"

private def phone_width(screen : Float64, design_width : Float64, margins : Float64) : Float64
  UI::DesignTokens::Device.install_provider do
    UI::DesignTokens::DeviceMetrics.new(
      screen_width_pt: screen, screen_height_pt: 874.0,
      safe_area_top_pt: 62.0, safe_area_bottom_pt: 34.0,
      safe_area_leading_pt: 0.0, safe_area_trailing_pt: 0.0,
      horizontal_size_class: UI::DesignTokens::SizeClass::Compact,
      vertical_size_class: UI::DesignTokens::SizeClass::Regular,
    )
  end
  InitiativeDemo.phone_width(design_width, margins)
ensure
  UI::DesignTokens::Device.reset_provider
end

describe "InitiativeDemo.phone_width" do
  # The 340 pt sign-in form with a 16 pt gutter on each side.
  {
      0.0 => 0.0,
     32.0 => 0.0,
     33.0 => 1.0,
    320.0 => 288.0,
    371.0 => 339.0,
    372.0 => 340.0,
    373.0 => 340.0,
    402.0 => 340.0,
  }.each do |screen, expected|
    it "fits the sign-in form in #{expected} pt on a #{screen} pt phone" do
      phone_width(screen, 340.0, 32.0).should eq(expected)
    end
  end

  # The dashboard's row: two 160 pt cards, 12 pt apart, in 20 pt of padding.
  {
     40.0 => 0.0,
     41.0 => 1.0,
    320.0 => 280.0,
    371.0 => 331.0,
    372.0 => 332.0,
    373.0 => 332.0,
  }.each do |screen, expected|
    it "fits the dashboard's row of cards in #{expected} pt on a #{screen} pt phone" do
      phone_width(screen, 332.0, 40.0).should eq(expected)
    end
  end

  it "uses the whole safe area when there are no margins" do
    phone_width(402.0, 720.0, 0.0).should eq(402.0)
  end

  it "takes the 390 pt fallback before a renderer reports its device" do
    InitiativeDemo.phone_width(720.0, 0.0).should eq(390.0)
  end
end
