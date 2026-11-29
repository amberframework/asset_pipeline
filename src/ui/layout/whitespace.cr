module UI
  # How a label treats runs of spaces and line breaks in its text, after
  # CSS `white-space-collapse`.
  #
  # The transform runs in Crystal (`#apply`), so every platform draws the
  # same characters: native text views keep whitespace as given, and the
  # web additionally gets the matching `white-space-collapse` value.
  #
  # ```
  # UI::Label.new("Name:    Ada\nRole:    Admin").tap { |label| label.whitespace = UI::Whitespace::Preserve }
  # ```
  #
  # A label with no `whitespace` set keeps each platform's own default.
  #
  # - Linux (GTK 4, documented): `GtkLabel` keeps whitespace as given, so the
  #   same Crystal transform applies.
  enum Whitespace
    # Every run of spaces, tabs and line breaks becomes one space, and the
    # text is trimmed of them (CSS `collapse`, the browser default).
    Collapse
    # Spaces, tabs and line breaks are kept as written (CSS `preserve`).
    Preserve
    # Line breaks are kept; runs of spaces and tabs become one space, and
    # each line is trimmed (CSS `preserve-breaks`).
    PreserveBreaks
    # Spaces and tabs are kept; each line break becomes a space
    # (CSS `preserve-spaces`).
    PreserveSpaces

    # The CSS `white-space-collapse` keyword, for example `"preserve-breaks"`.
    def css_value : String
      to_s.underscore.tr("_", "-")
    end

    # The CSS `white-space` value that draws text already passed through
    # `#apply` the same way in a browser without `white-space-collapse`.
    def legacy_css_value : String
      collapse? ? "normal" : "pre-wrap"
    end

    # *text* with this rule applied. Only CSS document white space collapses:
    # spaces, tabs and line breaks. A no-break space (U+00A0), an ideographic
    # space (U+3000) and the other Unicode spaces stay as written. A Windows
    # line ending counts as one break, and a lone carriage return counts as a
    # space, as CSS treats it.
    def apply(text : String) : String
      normalized = text.gsub("\r\n", "\n").tr("\r", " ")
      case self
      in .collapse?
        normalized.gsub(/[ \t\n]+/, " ").strip(' ')
      in .preserve?
        normalized
      in .preserve_breaks?
        normalized.split('\n').join('\n') { |line| line.gsub(/[ \t]+/, " ").strip(" ") }
      in .preserve_spaces?
        normalized.tr("\n", " ")
      end
    end
  end
end
