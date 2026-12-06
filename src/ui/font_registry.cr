require "./native/swiftkit_bridge"

module UI
  # Registers font files an app ships, so `UI::Font` can name their families.
  module FontRegistry
    # Registers one .ttf or .otf file for this process. Call it before
    # building views that use the font. Returns false when the file cannot be
    # registered, and on platforms other than macOS.
    def self.register_bundled_font_file(path : String) : Bool
      {% if flag?(:macos) %}
        LibSwiftKitBridge.apsk_register_font(path.to_unsafe)
      {% else %}
        false
      {% end %}
    end
  end
end
