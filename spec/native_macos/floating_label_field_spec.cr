require "spec"
require "../../src/ui"

# The floating label field on AppKit (BUILD_PLAN C6c, survey row 11): a
# `UI::TextField` with `style: FloatingLabel` renders through the real
# renderer into the layer-drawn field, takes the motion tokens' timings, and
# answers the read-back the lane uses. The motion itself (durations, curves,
# Reduce Motion) is covered by the Swift package's FloatingLabelFieldTests.
{% if flag?(:macos) %}
  module FloatingLabelFieldSpec
    alias Field = UI::Native::LibSwiftKitFloatingLabelField

    # Label floated, underline x scale, focused, in error, label scale.
    def self.state(native : UI::NativeView) : Array(Float64)
      values = Array(Float64).new(Field::STATE_VALUE_COUNT, -1.0)
      Field.apsk_floating_label_field_state(native.handle.ptr!, values.to_unsafe).should eq(1)
      values
    end

    def self.floating_field(placeholder : String, text : String = "") : UI::TextField
      field = UI::TextField.new(placeholder, text: text)
      field.style = UI::TextFieldStyle::FloatingLabel
      field
    end
  end

  describe "the floating label field on AppKit" do
    it "rests with the label inside the field and no underline" do
      native = UI::AppKit::Renderer.new.full_remount(FloatingLabelFieldSpec.floating_field("Email"))
      FloatingLabelFieldSpec.state(native).should eq([0.0, 0.0, 0.0, 0.0, 1.0])
    end

    it "keeps the label up for a field that holds text" do
      native = UI::AppKit::Renderer.new.full_remount(FloatingLabelFieldSpec.floating_field("Email", "seth@example.com"))
      state = FloatingLabelFieldSpec.state(native)
      state[0].should eq(1.0)
      state[1].should eq(0.0)
      state[4].should be_close(0.75, 0.0001)
    end

    it "floats the label and grows the underline when the focus moves in, and back when it leaves" do
      native = UI::AppKit::Renderer.new.full_remount(FloatingLabelFieldSpec.floating_field("Email"))
      pointer = native.handle.ptr!
      UI::Native::LibSwiftKitFloatingLabelField.apsk_floating_label_field_drive_focus(pointer, 1).should eq(1)
      FloatingLabelFieldSpec.state(native)[0..2].should eq([1.0, 1.0, 1.0])
      UI::Native::LibSwiftKitFloatingLabelField.apsk_floating_label_field_drive_focus(pointer, 1).should eq(-1)
      UI::Native::LibSwiftKitFloatingLabelField.apsk_floating_label_field_drive_focus(pointer, 0).should eq(1)
      FloatingLabelFieldSpec.state(native)[0..2].should eq([0.0, 0.0, 0.0])
    end

    it "declares what the field holds to AppKit, so the AutoFill heuristic never runs on its focus" do
      # The specs build with MACOSX_DEPLOYMENT_TARGET 26.0, so they run where
      # AppKit has these content types (macOS 14 and later).
      {
        UI::KeyboardType::Default      => UI::TextContentType::Plain,
        UI::KeyboardType::EmailAddress => UI::TextContentType::EmailAddress,
        UI::KeyboardType::URL          => UI::TextContentType::URL,
        UI::KeyboardType::PhonePad     => UI::TextContentType::TelephoneNumber,
        UI::KeyboardType::NumberPad    => UI::TextContentType::Plain,
      }.each do |keyboard_type, kind|
        field = FloatingLabelFieldSpec.floating_field("Email")
        field.keyboard_type = keyboard_type
        native = UI::AppKit::Renderer.new.full_remount(field)
        UI::Native::LibSwiftKitFloatingLabelField.apsk_floating_label_field_content_kind(native.handle.ptr!).should eq(kind.value)
      end
    end

    it "keeps the content type the app sets, and a secure field is plain text until the app asks for a password" do
      field = FloatingLabelFieldSpec.floating_field("Code")
      field.text_content_type = UI::TextContentType::OneTimeCode
      native = UI::AppKit::Renderer.new.full_remount(field)
      UI::Native::LibSwiftKitFloatingLabelField.apsk_floating_label_field_content_kind(native.handle.ptr!).should eq(UI::TextContentType::OneTimeCode.value)

      secure = FloatingLabelFieldSpec.floating_field("Password")
      secure.secure_entry = true
      native = UI::AppKit::Renderer.new.full_remount(secure)
      UI::Native::LibSwiftKitFloatingLabelField.apsk_floating_label_field_content_kind(native.handle.ptr!).should eq(UI::TextContentType::Plain.value)

      secure.text_content_type = UI::TextContentType::NewPassword
      native = UI::AppKit::Renderer.new.full_remount(secure)
      UI::Native::LibSwiftKitFloatingLabelField.apsk_floating_label_field_content_kind(native.handle.ptr!).should eq(UI::TextContentType::NewPassword.value)
    end

    it "passes the motion tokens' timings to the native field" do
      native = UI::AppKit::Renderer.new.full_remount(FloatingLabelFieldSpec.floating_field("Email"))
      values = Array(Float64).new(UI::Native::LibSwiftKitFloatingLabelField::TIMING_VALUE_COUNT, -1.0)
      UI::Native::LibSwiftKitFloatingLabelField.apsk_floating_label_field_timing(native.handle.ptr!, values.to_unsafe).should eq(1)
      motion = UI::Motion.default
      fast_out = motion.ease_out
      standard = motion.ease_standard
      values.should eq([
        motion.duration_fast.total_seconds, fast_out.x1, fast_out.y1, fast_out.x2, fast_out.y2,
        motion.duration_instant.total_seconds, standard.x1, standard.y1, standard.x2, standard.y2,
        motion.duration_fast.total_seconds, fast_out.x1, fast_out.y1, fast_out.x2, fast_out.y2,
        motion.duration_fast.total_seconds, standard.x1, standard.y1, standard.x2, standard.y2,
        motion.duration_reduced_motion.total_seconds,
      ])
    end

    it "shows an error message from the view, and a new one in place on a mounted screen" do
      field = FloatingLabelFieldSpec.floating_field("Email", "seth@")
      field.error_message = "Enter a full email address"
      native = UI::AppKit::Renderer.new.full_remount(field)
      FloatingLabelFieldSpec.state(native)[3].should eq(1.0)
      UI::Native::LibSwiftKitFloatingLabelField.apsk_floating_label_field_set_error(native.handle.ptr!, Pointer(UInt8).null).should eq(1)
      FloatingLabelFieldSpec.state(native)[3].should eq(0.0)
    end

    it "shows a new error message in place on a mounted screen, keeping the field" do
      build = ->(message : String?) do
        screen = UI::VStack.new
        field = FloatingLabelFieldSpec.floating_field("Email", "seth@")
        field.error_message = message
        screen << field.as(UI::View)
        screen.as(UI::View)
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call(nil))
      field_before = mounted.native_view.children[0]
      summary = mounted.update(build.call("Enter a full email address"))
      summary.mounted_view_count.should eq(0)
      mounted.native_view.children[0].should be(field_before)
      FloatingLabelFieldSpec.state(field_before)[3].should eq(1.0)
      mounted.update(build.call(nil))
      FloatingLabelFieldSpec.state(field_before)[3].should eq(0.0)
    end

    it "keeps the default text field for the automatic style" do
      native = UI::AppKit::Renderer.new.full_remount(UI::TextField.new("Email"))
      values = Array(Float64).new(UI::Native::LibSwiftKitFloatingLabelField::STATE_VALUE_COUNT, -1.0)
      UI::Native::LibSwiftKitFloatingLabelField.apsk_floating_label_field_state(native.handle.ptr!, values.to_unsafe).should eq(0)
      UI::Native::LibSwiftKitFloatingLabelField.apsk_floating_label_field_drive_focus(native.handle.ptr!, 1).should eq(0)
    end
  end
{% end %}
