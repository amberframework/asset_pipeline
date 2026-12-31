# Adds the option "nest" to the sample's row host: a button inside an HStack.
path = ARGV.fetch(0)
text = File.read(path)
text.sub!('      button.font = LARGER_FONT if list_of_options.includes?("size")
      button
', '      button.font = LARGER_FONT if list_of_options.includes?("size")
      if list_of_options.includes?("nest")
        inner = UI::HStack.new(spacing: 4.0)
        inner << button
        inner << UI::Button.new("X", style: UI::ButtonStyle::Bordered)
        return inner
      end
      button
') or abort "no anchor"
File.write(path, text)
