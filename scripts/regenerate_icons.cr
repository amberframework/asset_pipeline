require "../src/ui/icons/generator"

# Regenerates every file built from the icon sprite (public/icons/ap-icons.svg):
# the Swift paths for macOS and iOS, the Crystal glyph enum and the catalog
# page. Run with `crystal run scripts/regenerate_icons.cr`. A spec checks the
# committed files against the sprite, so run this after editing the sprite.

UI::Icons::Generator.write_every_output.each do |path|
  STDOUT.puts "wrote #{Path[path].relative_to(UI::Icons::Generator::REPO_ROOT)}"
end
