# The layout utilities every view and text view can carry (BUILD_PLAN wave
# C2): a reserved aspect ratio, hit testing that lets a decorative overlay
# pass taps through, whitespace handling for label text, the load priority of
# an image, and list counter styles such as the Chinese formal numerals.
#
# Each one is a typed value set in Crystal on the view itself. The web
# renderer writes it as CSS or an HTML attribute; the AppKit and UIKit
# renderers apply it to the native view (`UI::Layout::NativeHost`).
# None of them animates, so none has a timing or a Reduce Motion form.

require "./layout/aspect_ratio"
require "./layout/hit_testing"
require "./layout/whitespace"
require "./layout/load_priority"
require "./layout/counter_style"
require "./layout/native_host"
require "./layout/natural_width_row"
