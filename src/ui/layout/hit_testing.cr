module UI
  # Whether a view takes taps and clicks, or lets them pass through to the
  # view beneath it. A decorative overlay (a ribbon, a glow, a badge drawn
  # over a button) passes them through, so the control under it still gets
  # its rest, hover and press states.
  #
  # ```
  # ribbon = UI::Label.new("Special offer").pass_hits_through
  # ```
  #
  # Pass-through covers the view and everything inside it, as on every
  # platform below.
  #
  # - Web: `pointer-events: none`.
  # - iOS: `isUserInteractionEnabled = false`.
  # - macOS: AppKit has no per-view switch, so a `UI::ZStack` (the only
  #   container whose children overlap) skips a pass-through child when it
  #   finds the view under the pointer.
  # - Linux (GTK 4, documented): `gtk_widget_set_can_target(widget, FALSE)`.
  enum HitTesting
    # The view takes taps and clicks (the default).
    Interactive
    # Taps and clicks go to whatever is beneath the view.
    PassThrough
  end
end
