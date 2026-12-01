require "../../spec_helper"
require "../../../../src/ui"

# The floating label field (BUILD_PLAN C6c, survey row 11) on the web: the
# HTML of each state (empty, filled, error, disabled, beside the default
# field) and the CSS that floats the label and grows the underline from the
# motion tokens, with its Reduce Motion form. The native half is
# spec/native_macos/floating_label_field_spec.cr and the Swift package's
# FloatingLabelFieldTests.
module FloatingLabelFieldWebSpec
  REPO_ROOT   = File.expand_path("../../../..", __DIR__)
  EFFECTS_CSS = File.read(File.join(REPO_ROOT, "public/css/ap-effects.css"))

  def self.render(view : UI::View) : String
    UI::Web::Renderer.new.render(view)
  end

  def self.field(placeholder : String = "Email", text : String = "") : UI::TextField
    field = UI::TextField.new(placeholder, text: text)
    field.style = UI::TextFieldStyle::FloatingLabel
    field
  end

  # The C6c row 11 part of ap-effects.css.
  def self.section : String
    start = EFFECTS_CSS.index("C6c row 11: floating label field") || raise "ap-effects.css has no C6c row 11 section"
    # The section ends where the next C6c row's block begins.
    stop = nil
    if following = EFFECTS_CSS.index("C6c row ", start + "C6c row 11".size)
      stop = EFFECTS_CSS.rindex("\n/*", following)
    end
    stop ? EFFECTS_CSS[start...stop] : EFFECTS_CSS[start..]
  end

  # The declarations of the first rule in the section whose selector list
  # is exactly *list_of_selectors* (one selector per line).
  def self.rule(*list_of_selectors : String, within css : String = section) : String
    selector_text = list_of_selectors.join(", ")
    pattern = list_of_selectors.map { |selector| Regex.escape(selector) }.join(",\\s*")
    # The list starts a rule: after a closing brace, an opening one (the
    # media block) or a comment's end.
    head = css.index(Regex.new("[}{/]\\s*#{pattern}\\s*\\{")) || raise "no rule for #{selector_text}"
    body_start = css.index("{", head) || raise "no body for #{selector_text}"
    body_end = css.index("}", body_start) || raise "unclosed rule for #{selector_text}"
    css[body_start + 1...body_end]
  end

  # The section's Reduce Motion block.
  def self.reduced_motion_block : String
    start = section.index("@media (prefers-reduced-motion: reduce)") || raise "no C6c row 11 Reduce Motion block"
    section[start..]
  end
end

describe "UI::TextFieldStyle::FloatingLabel on the web" do
  it "is not the default style" do
    UI::TextField.new("Email").style.should eq(UI::TextFieldStyle::Automatic)
  end

  it "renders the empty field: a wrapper, the field box, the input with a one-space placeholder and its label" do
    field = FloatingLabelFieldWebSpec.field
    field.id = "email"
    html = FloatingLabelFieldWebSpec.render(field)
    html.should contain(%(<div data-component="text-field" data-ap-text-field-style="floating-label" id="email">))
    html.should contain(%(<div data-ap-field-box="" style="font-size: 17.0px">))
    html.should contain(%(<input id="email-input" type="text" placeholder=" " data-ap-error-for="email-input-message"))
    html.should contain(%(<label for="email-input">Email</label>))
    html.should contain(%(<p id="email-input-message" class="ap-control-message" role="alert" hidden="hidden"></p>))
    html.should_not contain("aria-invalid")
    html.should_not contain(%(placeholder="Email"))
  end

  it "renders the filled field with its value, so the label stays up" do
    html = FloatingLabelFieldWebSpec.render(FloatingLabelFieldWebSpec.field(text: "seth@example.com"))
    html.should contain(%(value="seth@example.com"))
    html.should contain(%(placeholder=" "))
  end

  it "renders an error: aria-invalid, the message under the field as its aria-describedby, the text untouched" do
    field = FloatingLabelFieldWebSpec.field(text: "seth@")
    field.id = "email"
    field.error_message = "Enter a full email address"
    html = FloatingLabelFieldWebSpec.render(field)
    html.should contain(%(aria-invalid="true" aria-describedby="email-input-message"))
    html.should contain(%(value="seth@"))
    html.should contain(%(<p id="email-input-message" class="ap-control-message" role="alert">Enter a full email address</p>))
    html.index("</div><p id=\"email-input-message\"").should_not be_nil
  end

  it "renders a disabled field" do
    field = FloatingLabelFieldWebSpec.field
    field.disabled = true
    FloatingLabelFieldWebSpec.render(field).should contain(%(disabled="disabled"))
  end

  it "numbers the input ids of fields without an id, and keeps the name, input mode and secure entry" do
    stack = UI::VStack.new
    first = FloatingLabelFieldWebSpec.field("Password")
    first.secure_entry = true
    first.name = "password"
    second = FloatingLabelFieldWebSpec.field("Phone")
    second.keyboard_type = UI::KeyboardType::PhonePad
    stack << first.as(UI::View)
    stack << second.as(UI::View)
    html = FloatingLabelFieldWebSpec.render(stack)
    html.should contain(%(<input id="ap-field-1" type="password" name="password")) # secret-scan-gate:allow
    html.should contain(%(<label for="ap-field-1">Password</label>))
    html.should contain(%(<input id="ap-field-2" type="text" inputmode="tel"))
  end

  it "keeps the default field as one input with its placeholder" do
    html = FloatingLabelFieldWebSpec.render(UI::TextField.new("Email"))
    html.should start_with(%(<input type="text" placeholder="Email"))
    html.should_not contain("data-ap-field-box")
  end
end

describe "the floating label field CSS" do
  it "draws the inset box: tonal fill, rounded top corners and a 1px bottom rule" do
    box = FloatingLabelFieldWebSpec.rule(%([data-ap-text-field-style="floating-label"] > [data-ap-field-box]))
    box.should contain("border-radius: 4px 4px 0 0")
    box.should contain("background: color-mix(in srgb, var(--ap-color-text-primary) 6%, transparent)")
    box.should contain("box-shadow: inset 0 -1px 0 var(--ap-color-text-secondary)")
  end

  it "rests the label inside the field and returns it, color included, on ease-standard over duration-instant (focus out)" do
    label = FloatingLabelFieldWebSpec.rule("[data-ap-field-box] > label")
    label.should contain("transform-origin: left top")
    label.should contain("--ap-floating-label-move: var(--ap-motion-duration-instant) var(--ap-motion-ease-standard)")
    label.should contain("--ap-floating-label-color: var(--ap-motion-duration-instant) var(--ap-motion-ease-standard)")
    label.should contain("translate var(--ap-floating-label-move)")
    label.should contain("scale var(--ap-floating-label-move)")
    label.should contain("color var(--ap-floating-label-color)")
  end

  it "grows a 2px underline from the center, at scale 0 while unfocused" do
    underline = FloatingLabelFieldWebSpec.rule("[data-ap-field-box]::after")
    underline.should contain("height: 2px")
    underline.should contain("scale: 0 1")
    underline.should contain("transform-origin: center")
    underline.should contain("scale var(--ap-motion-duration-instant) var(--ap-motion-ease-standard)")
  end

  it "floats the label on focus and while the field holds text, by translate and scale only" do
    floated = FloatingLabelFieldWebSpec.rule("[data-ap-field-box]:focus-within > label",
      "[data-ap-field-box]:has(> input:not(:placeholder-shown)) > label")
    floated.should contain("translate: 0 -11px")
    floated.should contain("scale: 0.75")
    floated.should_not contain("font-size")
  end

  it "focuses in on ease-out over duration-fast: the label in the accent color, the underline to full width" do
    label = FloatingLabelFieldWebSpec.rule("[data-ap-field-box]:focus-within > label")
    label.should contain("color: var(--ap-color-brand-primary)")
    label.should contain("--ap-floating-label-move: var(--ap-motion-duration-fast) var(--ap-motion-ease-out)")
    label.should contain("--ap-floating-label-color: var(--ap-motion-duration-fast) var(--ap-motion-ease-out)")
    label.should_not contain("transition")
    underline = FloatingLabelFieldWebSpec.rule("[data-ap-field-box]:focus-within::after")
    underline.should contain("scale: 1 1")
    underline.should contain("scale var(--ap-motion-duration-fast) var(--ap-motion-ease-out)")
  end

  it "takes the error color on the label and the underline on ease-out over duration-fast" do
    label = FloatingLabelFieldWebSpec.rule(%([data-ap-field-box]:has(> input[aria-invalid="true"]) > label))
    label.should contain("color: var(--ap-color-danger)")
    label.should contain("--ap-floating-label-color: var(--ap-motion-duration-fast) var(--ap-motion-ease-out)")
    label.should_not contain("transition")
    underline = FloatingLabelFieldWebSpec.rule(%([data-ap-field-box]:has(> input[aria-invalid="true"])::after))
    underline.should contain("background: var(--ap-color-danger)")
    underline.should contain("scale: 1 1")
    underline.should contain("background-color var(--ap-motion-duration-fast) var(--ap-motion-ease-out)")
  end

  it "keeps the message line's height when it is empty, so an error never moves the layout" do
    FloatingLabelFieldWebSpec.rule(%([data-ap-text-field-style="floating-label"] > .ap-control-message)).should contain("min-height: 1lh")
    FloatingLabelFieldWebSpec.rule(%([data-ap-text-field-style="floating-label"] > .ap-control-message[hidden])).should contain("visibility: hidden")
  end

  it "draws a disabled field at half opacity, cross-fading on ease-standard over duration-fast" do
    FloatingLabelFieldWebSpec.rule(%([data-ap-text-field-style="floating-label"]:has(input:disabled))).should contain("opacity: 0.5")
    FloatingLabelFieldWebSpec.rule(%([data-ap-text-field-style="floating-label"]))
      .should contain("transition: opacity var(--ap-motion-duration-fast) var(--ap-motion-ease-standard)")
  end

  it "under Reduce Motion fades the label and the underline over the 100 ms cross-fade, with no slide or scale" do
    block = FloatingLabelFieldWebSpec.reduced_motion_block
    label = FloatingLabelFieldWebSpec.rule("[data-ap-field-box] > label", "[data-ap-field-box]:focus-within > label", within: block)
    label.should contain("transition: color var(--ap-floating-label-color)")
    label.should contain("animation: ap-floating-label-rest var(--ap-motion-duration-reduced-motion) linear")
    FloatingLabelFieldWebSpec.rule("[data-ap-field-box]:focus-within > label",
      "[data-ap-field-box]:has(> input:not(:placeholder-shown)) > label", within: block).should contain("animation-name: ap-floating-label-up")
    underline = FloatingLabelFieldWebSpec.rule("[data-ap-field-box]::after", "[data-ap-field-box]:focus-within::after",
      %([data-ap-field-box]:has(> input[aria-invalid="true"])::after), within: block)
    underline.should contain("opacity: 0")
    underline.should contain("opacity var(--ap-motion-duration-reduced-motion) linear")
    underline.should_not contain("scale var(")
    FloatingLabelFieldWebSpec.section.should contain("@keyframes ap-floating-label-rest {\n  from { opacity: 0; }")
    FloatingLabelFieldWebSpec.section.should contain("@keyframes ap-floating-label-up {\n  from { opacity: 0; }")
  end
end
