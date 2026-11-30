require "spec"

# Seth's catalog review (2026-11-29): the shipped icon set replaces every
# emoji icon, so no demo or catalog page may carry an emoji.
private EMOJI_RANGES = [
  0x1F000..0x1FAFF, # pictographs, emoticons, transport, symbols and extended-A
  0x2600..0x27BF,   # miscellaneous symbols and dingbats
  0x2B00..0x2BFF,   # arrows and stars used as emoji
  0x231A..0x231B,   # watch and hourglass
  0x23E9..0x23FA,   # media controls and clocks
  0x25AA..0x25FE,   # squares and triangles shown as emoji
  0xFE0F..0xFE0F,   # the emoji presentation selector
]

private def emoji_in(text : String) : Array(Char)
  text.each_char.select { |char| EMOJI_RANGES.any?(&.includes?(char.ord)) }.to_a
end

describe "demo and catalog pages" do
  it "carry no emoji" do
    root = File.expand_path("../../../..", __DIR__)
    pages = Dir.glob(File.join(root, "output", "**", "*.html"))
    pages.should_not be_empty
    pages.each do |page|
      found = emoji_in(File.read(page))
      fail "#{page} holds emoji: #{found.uniq.join(" ")}" unless found.empty?
    end
  end
end
