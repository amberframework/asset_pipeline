# Planted fault: the row pulls itself to its content with 949, one step below UIKit's own 950.
path = "src/ui/renderers/uikit_renderer.cr"
text = File.read(path)
pull = "ap_stack_pull_to_content(ptr, UI::Layout::NaturalWidthRow::PULL.to_f32)"
abort "no single line that pulls a row to its content" unless text.scan(pull).size == 1
File.write(path, text.sub(pull, "ap_stack_pull_to_content(ptr, 949_f32)"))
