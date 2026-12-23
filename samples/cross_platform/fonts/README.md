# Amber on Apple platforms

Bundle both variable fonts with their two SIL Open Font License files. These unmodified resources and the color values in UI::DesignTokens::Amber come from [the website at d2b383b](https://github.com/amberframework/amberframework.org/tree/d2b383b52de72dd4509ddcedc8a9b3a059a773c6/app/assets). Register the files once before mounting the first window. The directory below is the app's resource directory.

```crystal
%w(Manrope Fraunces).each do |name|
  path = File.join(directory, "#{name}-Variable.woff2")
  raise "Missing #{name}" unless UI::FontRegistry.register_bundled_font_file(path)
end
renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
heading = UI::Label.new("Pet Tracker")
heading.display_font = true
```

The one renderer assignment opts into Paper and Ember. The device appearance picks the palette. Body labels use Manrope. Display labels use Fraunces. Set the renderer back to `UI::DesignTokens::Tokens.default` before mounting a new tree to restore system surfaces. Existing tint-only brands keep their system chrome. A custom brand can also opt in with `copy_with(native_surfaces: true)`. The bridge resolves spacing, corners, type and shadows at 16 points per rem. The smallest website amber used for regular text on the light background is amber 700.
