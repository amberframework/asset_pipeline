require "spec"
require "../../../samples/initiative-cross-platform-ui-demo/app"

private def with_phone_width(points : Float64, & : -> Nil) : Nil
  UI::DesignTokens::Device.install_provider do
    UI::DesignTokens::DeviceMetrics.new(
      screen_width_pt: points, screen_height_pt: 874.0,
      safe_area_top_pt: 0.0, safe_area_bottom_pt: 0.0,
      safe_area_leading_pt: 0.0, safe_area_trailing_pt: 0.0,
      horizontal_size_class: UI::DesignTokens::SizeClass::Compact,
      vertical_size_class: UI::DesignTokens::SizeClass::Regular,
    )
  end
  yield
ensure
  UI::DesignTokens::Device.reset_provider
end

private def column : UI::VStack
  root = UI::VStack.new
  root.padding = UI::EdgeInsets.new(top: 0.0, trailing: 24.0, bottom: 0.0, leading: 24.0)
  root
end

describe "InitiativeDemo.fit_column" do
  it "lets the web column shrink from its design width to 320" do
    root = column
    InitiativeDemo.fit_column(root, 600.0, :web).should eq(552.0)
    {root.minimum_width, root.maximum_width}.should eq({320.0, 600.0})
  end

  it "gives the Mac one exact width, whatever the device metrics say" do
    with_phone_width(402.0) do
      root = column
      InitiativeDemo.fit_column(root, 600.0, :mac).should eq(552.0)
      {root.minimum_width, root.maximum_width}.should eq({600.0, 600.0})
    end
  end

  # One point below, at, and above the design width, and the phones we ship to.
  {0.0 => {0.0, 0.0}, 47.0 => {47.0, 0.0}, 48.0 => {48.0, 0.0}, 49.0 => {49.0, 1.0},
   320.0 => {320.0, 272.0}, 402.0 => {402.0, 354.0},
   599.0 => {599.0, 551.0}, 600.0 => {600.0, 552.0}, 601.0 => {600.0, 552.0}}.each do |screen, (width, inner)|
    it "gives a #{screen} pt phone a #{width} pt column" do
      with_phone_width(screen) do
        root = column
        InitiativeDemo.fit_column(root, 600.0, :phone).should eq(inner)
        {root.minimum_width, root.maximum_width}.should eq({width, width})
      end
    end
  end

  it "keeps the web columns of all three screens" do
    {"demo-detail" => 720.0, "demo-settings" => 600.0, "demo-tier-three" => 640.0}.each do |slug, width|
      root = InitiativeDemo.build_screen(slug)
      {root.minimum_width, root.maximum_width}.should eq({320.0, width})
    end
  end
end

describe "InitiativeDemo.paragraph" do
  {InitiativeDemo::ColumnLayout::Web, InitiativeDemo::ColumnLayout::Phone}.each do |layout|
    it "caps the label itself on #{layout}" do
      text = UI::Label.new("Best in late spring")
      InitiativeDemo.paragraph(text, 354.0, layout).should be(text)
      text.maximum_width.should eq(354.0)
    end
  end

  it "gives a Mac label a row of the exact width and no cap of its own" do
    text = UI::Label.new("Best in late spring")
    row = InitiativeDemo.paragraph(text, 640.0, :mac).as(UI::HStack)
    row.children.should eq([text])
    {row.minimum_width, row.maximum_width, text.maximum_width}.should eq({640.0, 640.0, nil})
  end
end

describe "InitiativeDemo.control_row" do
  it "is as wide as the column on the phone only" do
    {InitiativeDemo::ColumnLayout::Phone => 354.0, InitiativeDemo::ColumnLayout::Mac => nil,
     InitiativeDemo::ColumnLayout::Web => nil}.each do |layout, width|
      row = InitiativeDemo.control_row(354.0, layout)
      {row.minimum_width, row.maximum_width}.should eq({width, width})
    end
  end
end

describe "InitiativeDemo.button_row" do
  it "gives the phone 44 point buttons and a spacer after them" do
    save, cancel = UI::Button.new("Save changes"), UI::Button.new("Cancel")
    row = InitiativeDemo.button_row([save, cancel], 354.0, :phone)
    {row.minimum_width, row.maximum_width, row.spacing}.should eq({354.0, 354.0, 12.0})
    row.children[0, 2].should eq([save, cancel])
    row.children.map(&.class).should eq([UI::Button, UI::Button, UI::Spacer])
    [save, cancel].each { |button| {button.minimum_height, button.maximum_height}.should eq({44.0, 44.0}) }
  end

  {InitiativeDemo::ColumnLayout::Mac, InitiativeDemo::ColumnLayout::Web}.each do |layout|
    it "leaves the buttons alone on #{layout}" do
      save, cancel = UI::Button.new("Save changes"), UI::Button.new("Cancel")
      row = InitiativeDemo.button_row([save, cancel], 552.0, layout)
      row.children.should eq([save, cancel])
      {row.minimum_width, row.maximum_width, row.spacing}.should eq({nil, nil, 12.0})
      [save, cancel].each { |button| {button.minimum_height, button.maximum_height}.should eq({nil, nil}) }
    end
  end
end
