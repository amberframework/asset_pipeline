require "spec"
require "../../../../src/ui/icons/generator"
require "../../../../src/ui/icon"

# The 56 symbols drawn on the catalog vision page, plus the four F3 adds.
private VISION_ICON_NAMES = %w[
  add remove close check chevron-down chevron-right arrow-right arrow-down press
  success warning error info question search settings sliders menu upload inbox
  folder folder-open file calendar user hourglass play stop reset refresh desktop
  phone handset globe watch devices components layers sparkle film hand broadcast
  compass palette eye tag edit copy trash block note bell morph accordion gauge link
]
private ADDED_ICON_NAMES = %w[share cursor pin sparkle-filled]

private def shipped_sprite : UI::Icons::Sprite
  UI::Icons::Sprite.shipped
end

private def swift_case_values(swift_text : String) : Array(String)
  swift_text.lines.compact_map do |line|
    stripped = line.strip
    next unless stripped.starts_with?("case ") && stripped.includes?(" = \"")
    stripped.split('"')[1]
  end
end

describe "the shipped icon set" do
  it "holds 60 icons: the 56 from the vision page and the four added ones" do
    names = shipped_sprite.list_of_icon_names
    names.size.should eq(60)
    names.should eq(VISION_ICON_NAMES + ADDED_ICON_NAMES)
    names.uniq.size.should eq(names.size)
  end

  it "gives every element a drawing role and every icon a stroke" do
    shipped_sprite.list_of_symbols.each do |symbol|
      symbol.list_of_elements.should_not be_empty
      symbol.list_of_elements.any?(&.drawing_role.stroked?).should be_true
    end
  end

  it "keeps one accent dot or ring at most per icon" do
    shipped_sprite.list_of_symbols.each do |symbol|
      accents = symbol.list_of_elements.count { |element| element.drawing_role.dot? || element.drawing_role.ring? }
      accents.should be <= 1
    end
  end

  it "names the same 60 icons in the sprite, the Swift file and the Crystal enum" do
    sprite_names = shipped_sprite.list_of_icon_names
    swift_case_values(File.read(UI::Icons::Generator::SWIFT_PATH)).should eq(sprite_names)
    UI::Icon::Glyph.values.map { |glyph| UI::Icon.named(glyph).sprite_name }.should eq(sprite_names)
  end

  it "has committed generated files that match the sprite" do
    sprite = shipped_sprite
    File.read(UI::Icons::Generator::SWIFT_PATH).should eq(UI::Icons::Generator.swift_source(sprite))
    File.read(UI::Icons::Generator::GLYPHS_PATH).should eq(UI::Icons::Generator.glyph_enum_source(sprite))
    File.read(UI::Icons::Generator::CATALOG_PATH).should eq(UI::Icons::Generator.catalog_page(sprite))
  end

  it "shows every icon on the catalog page in light and dark" do
    page = File.read(UI::Icons::Generator::CATALOG_PATH)
    page.should contain(%(class="panel light"))
    page.should contain(%(class="panel dark"))
    shipped_sprite.list_of_icon_names.each do |name|
      page.scan(%(data-icon="#{name}")).size.should eq(2)
    end
  end

  it "keeps per-frame timers out of the native icon code" do
    icons_folder = File.dirname(UI::Icons::Generator::SWIFT_PATH)
    Dir.glob(File.join(icons_folder, "*.swift")).each do |path|
      source = File.read(path)
      {"CADisplayLink", "Timer", "DispatchSourceTimer", "displayLink"}.each do |name|
        source.should_not contain(name)
      end
    end
  end
end

describe UI::Icons::Generator do
  describe ".swift_case_name" do
    it "turns sprite names into Swift case names" do
      UI::Icons::Generator.swift_case_name("chevron-down").should eq("chevronDown")
      UI::Icons::Generator.swift_case_name("add").should eq("add")
    end
  end

  describe ".number_literal" do
    it "writes short literals without exponents" do
      UI::Icons::Generator.number_literal(12.0).should eq("12")
      UI::Icons::Generator.number_literal(3.65359).should eq("3.6536")
      UI::Icons::Generator.number_literal(-0.00001).should eq("0")
      UI::Icons::Generator.number_literal(0.5).should eq("0.5")
    end
  end

  describe ".swift_source" do
    it "writes each role's shapes as Core Graphics calls" do
      sprite = UI::Icons::Sprite.parse(<<-SVG)
        <svg xmlns="http://www.w3.org/2000/svg"><defs>
        <symbol id="ap-icon-sample" viewBox="0 0 24 24"><rect class="ap-i-body" x="4" y="5" width="16" height="14" rx="2.5"/><path class="ap-i-inner" d="M4 10h16"/><circle class="ap-i-dot" cx="15.5" cy="15" r="1.6"/></symbol>
        </defs></svg>
        SVG
      swift = UI::Icons::Generator.swift_source(sprite)
      swift.should contain(%(case sample = "sample"))
      swift.should contain("body.addRoundedRect(in: CGRect(x: 4, y: 5, width: 16, height: 14), cornerWidth: 2.5, cornerHeight: 2.5)")
      swift.should contain("inner.move(to: CGPoint(x: 4, y: 10))")
      swift.should contain("inner.addLine(to: CGPoint(x: 20, y: 10))")
      swift.should contain("dot.addEllipse(in: CGRect(x: 13.9, y: 13.4, width: 3.2, height: 3.2))")
      swift.should contain("line: CGMutablePath()")
    end
  end
end

describe UI::Icons::Sprite do
  describe ".parse" do
    it "raises on an element without a role class" do
      expect_raises(UI::Icons::SpriteError, /no role class/) do
        UI::Icons::Sprite.parse(%(<svg><symbol id="ap-icon-x" viewBox="0 0 24 24"><path d="M1 1h2"/></symbol></svg>))
      end
    end

    it "raises on an unknown role" do
      expect_raises(UI::Icons::SpriteError, /unknown drawing role/) do
        UI::Icons::Sprite.parse(%(<svg><symbol id="ap-icon-x" viewBox="0 0 24 24"><path class="ap-i-glow" d="M1 1h2"/></symbol></svg>))
      end
    end

    it "raises on a symbol off the 24-unit grid" do
      expect_raises(UI::Icons::SpriteError, /viewBox/) do
        UI::Icons::Sprite.parse(%(<svg><symbol id="ap-icon-x" viewBox="0 0 16 16"></symbol></svg>))
      end
    end

    it "raises on an unexpected tag" do
      expect_raises(UI::Icons::SpriteError, /unexpected <text>/) do
        UI::Icons::Sprite.parse(%(<svg><symbol id="ap-icon-x" viewBox="0 0 24 24"><text>x</text></symbol></svg>))
      end
    end
  end
end
