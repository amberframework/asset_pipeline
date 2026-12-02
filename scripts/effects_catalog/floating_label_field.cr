# The C6c row 11 catalog page (BUILD_PLAN C6c): the floating label field.
# Each demo is rendered by `UI::Web::Renderer` from the same views a native
# app builds.

module EffectsCatalog
  def self.floating_label_field(label : String, text : String = "", element_id : String? = nil) : UI::TextField
    field = UI::TextField.new(label, text: text)
    field.style = UI::TextFieldStyle::FloatingLabel
    field.id = element_id
    field
  end

  def self.list_of_floating_label_field_entries : Array(Entry)
    empty = floating_label_field("Email", element_id: "floating-empty")
    filled = floating_label_field("Full name", "Ada Lovelace", "floating-filled")
    in_error = floating_label_field("Email", "ada@", "floating-error")
    in_error.error_message = "Enter a full email address, like ada@example.com"
    disabled = floating_label_field("Account number", "4417 1234", "floating-disabled")
    disabled.disabled = true
    side_by_side = UI::VStack.new(spacing: 16.0, alignment: UI::Alignment::Leading)
    side_by_side << UI::TextField.new("Email (default field)").as(UI::View)
    side_by_side << floating_label_field("Email (floating label)").as(UI::View)

    [
      Entry.new(
        slug: "11-floating-label-field", survey_row: "11", title: "Floating label field",
        lede: "A text field whose placeholder is its label: it rests inside the field, and on focus it floats up and shrinks while an accent underline grows out from the center. It is an extra style, text field style FloatingLabel; the default field keeps the platform's own look.",
        list_of_demos: [
          Demo.new("Empty", "Click into the field: the label floats up to 75 % and the underline grows from the center. Click away: both return.", render(empty)),
          Demo.new("Filled", "The label stays up while the field holds text, focused or not.", render(filled)),
          Demo.new("Error", "The underline and the label take the error color, and the message sits under the field as its description. What was typed is never changed.", render(in_error)),
          Demo.new("Disabled", "Half opacity; the field takes no input.", render(disabled)),
          Demo.new("Beside the default field", "The default style is one input with its placeholder inside it.", render(side_by_side)),
        ],
        list_of_timing_rows: [
          TimingRow.new("Focus in: label floats, underline grows", "duration-fast, ease-out", "#{ms(motion.duration_fast)}, ease-out"),
          TimingRow.new("Focus out: label and its color return, underline shrinks", "duration-instant, ease-standard", "#{ms(motion.duration_instant)}, ease-standard"),
          TimingRow.new("Error: underline and label take the error color", "duration-fast, ease-out", "#{ms(motion.duration_fast)}, ease-out"),
          TimingRow.new("Disabled change: cross-fade to 0.5", "duration-fast, ease-standard", "#{ms(motion.duration_fast)}, ease-standard"),
          TimingRow.new("Reduce Motion: label and underline", "duration-reduced-motion", "#{ms(motion.duration_reduced_motion)} cross-fade"),
        ],
        states: "Rest (label inside at body size, no underline), focus (label up at 75 % in the accent color, 2-point underline at full width), filled and unfocused (label stays up, no underline), error (underline and label in the error color, the message under the field as its aria-describedby or accessibility help; the text is never rewritten), disabled (0.5 opacity, no input).",
        reduced_motion: "Web: the label and the underline reach their places through a 100 ms opacity fade, with no slide or scale. macOS: the label and the underline take their end state with a 100 ms cross-fade. Colors keep their duration-fast fade.",
        native: "macOS: APSKFloatingLabelField, an NSView holding a borderless, background-free NSTextField for the text, a label CATextLayer, a tonal fill layer, a 1-point rule and a 2-point underline CALayer. The focus change (the text field becoming first responder, or its editing ending) runs once on the main thread and adds CABasicAnimations: the label's transform (translate plus scale, never a font-size change) and the underline's transform.scale.x from 0 to 1, with the curves and durations Crystal passes from the motion tokens. iOS and the SwiftUI facade keep the system text field.",
        where_it_runs: "macOS: Core Animation on the render server; the main thread only handles the focus change. Web: the label's translate and scale and the underline's scale run on the compositor; the label and underline colors take one paint per frame for 150 ms; the web lane measures that time on this page.",
        effect: nil,
        web_only: "The empty-or-filled test uses :placeholder-shown inside :has(); native code reads whether the field holds text directly.",
        modern_replacement: "A premium skin can use an outlined or inset field with a focus ring from the tokens; the mechanics stay the same.",
        view_linux_fallback: UI::Effect::LinuxFallback.new(
          static_look: "a GtkEntry with its label above it",
          gtk_technique: "a GtkOverlay holding a GtkLabel and a GtkEntry, with GTK CSS transitions on the label's transform and color under :focus-within, and a child widget for the underline with a transitioned transform: scaleX()")),
    ]
  end
end
