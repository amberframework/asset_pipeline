require "./native/swiftkit_bridge"

module UI
  # Registers font files an app ships, so `UI::Font` can name their families.
  module FontRegistry
    # Registers one .ttf or .otf file for this process. Call it before
    # building the first view that names the family; registration is global
    # to the process and safe from any thread (Core Text). Returns false when
    # the file cannot be registered, and on platforms other than macOS and iOS.
    def self.register_bundled_font_file(path : String) : Bool
      {% if flag?(:macos) || flag?(:ios) %}
        LibSwiftKitBridge.apsk_register_font(path.to_unsafe)
      {% else %}
        false
      {% end %}
    end
  end
end
