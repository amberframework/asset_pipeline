# Planted fault: a nested row pulls itself to its content with 949, one step below UIKit's own 950.
path = "src/ui/renderers/uikit_renderer.cr"
text = File.read(path)
pull = "UI::Layout::NaturalWidthRow::PULL.to_f32, "
abort "no single line that hands the pull over" unless text.scan(pull).size == 1
File.write(path, text.sub(pull, "949_f32, "))
