# swiftkit_bridge.cr — Crystal-side typed wrapper around
# AssetPipelineSwiftKit's `@objc` facade classes.
#
# Every Tier 1 / Tier 2 widget that has a SwiftUI counterpart gets a
# matching `fun` here so call sites in `uikit_renderer.cr` /
# `appkit_renderer.cr` stay readable and typecheckable. The actual
# `objc_msgSend` happens inside C trampolines in
# `src/ui/native/swiftkit_bridge.m`.
#
# Module is gated on `flag?(:macos) || flag?(:ios)` — Web and Android
# builds never touch SwiftKit. The spec environment provides a fake
# wrapper at `spec/support/fake_lib_objc_bridge.cr`.
#
# Phase 3 ships the Button facade end-to-end. The widget coverage list
# in implementation.md §6 (35 widgets) is being migrated incrementally:
# the `fun` declarations for unmigrated widgets are scheduled for the
# follow-up commits documented in the handoff message. Phase 5's glass
# material work extends THIS module — it does not introduce a new lib.

{% if flag?(:macos) || flag?(:ios) %}
  @[Link(framework: "Foundation")]
  @[Link(framework: "CoreText")]
  lib LibSwiftKitBridge
    fun apsk_reveal_content(view : Void*, position : UInt32) : Void
    # Switches a plain SwiftUI hosting leaf (a picker or an image, say) whose
    # width and height are both fixed by the app to intrinsic sizing only.
    # Returns the earlier sizing option bits for
    # `apsk_restore_fixed_host_sizing`, or -1 when the view is not a plain
    # hosting leaf or a size is not positive. macOS only; main thread only.
    fun apsk_apply_intrinsic_size_to_fixed_host(view : Void*, width : Float64, height : Float64) : Int64
    # Puts back the option bits the call above returned. False when the view
    # is not a plain hosting leaf or the bits are out of range.
    fun apsk_restore_fixed_host_sizing(view : Void*, options : Int64) : Bool

    # -------------------------------------------------------------------------
    # Runtime initialization. Called once during app startup, after
    # Crystal's `GC.init`, to hand the address of Crystal's
    # `ap_swiftkit_invoke_action` trampoline to the Swift side.
    # -------------------------------------------------------------------------
    fun apsk_runtime_initialize(action_trampoline : Void*)

    # Registers one font file for this process (Core Text). True when the
    # file is registered or already was. `UI::FontRegistry` calls it.
    fun apsk_register_font(path : UInt8*) : Bool
    fun apsk_install_native_theme(payload : UInt8*) : Bool
    fun apsk_ensure_native_theme(payload : UInt8*) : Bool
    fun apsk_apply_canvas(root : Void*) : Void
    fun apsk_patch_reduced : Bool
    fun apsk_patch_frame(root : Void*, view : Void*, bounds : Float64*) : Bool
    fun apsk_patch_transition(root : Void*, view : Void*, kind : UInt8, bounds : Float64*, seconds : Float64,
                              reduced : Bool, token : UInt64, finish : UInt64 -> Void) : Void
    fun apsk_brand_patch(view : Void*, previous : UInt8*, properties : UInt8*) : Bool
    fun apsk_brand_arrange(view : Void*, properties : UInt8*, children : Void**, count : UInt32) : Bool
    fun apsk_brand_control(properties : UInt8*, children : Void**, count : UInt32, token : UInt64, secondary : UInt64) : Void*
    fun apsk_rating_tint : Void*

    # Convenience init for the default case where the renderer just wants
    # the Crystal `ap_swiftkit_invoke_action` symbol installed. The C
    # side resolves the address (avoiding Crystal-level
    # `@convention(c)`-pointer gymnastics that don't survive every
    # optimisation level).
    fun apsk_runtime_install_default_action_trampoline

    # -------------------------------------------------------------------------
    # Brand-tint cascade. Drives "SwiftUI Default Supremacy" (Option B):
    # the active brand identity propagates into every SwiftUI facade via
    # the `.tint()` accent-colour cascade instead of per-widget colour
    # injection. The renderer calls `apsk_runtime_set_brand_tint(...)` on
    # every `render(...)` entry with the active
    # `design_tokens.colors_light.brand_primary` RGBA so a brand swap
    # (`Tokens.default.with_brand(SentinelBrand.new)`) takes effect on
    # the next render. Calling `apsk_runtime_clear_brand_tint` returns
    # the package to SwiftUI's automatic accent-colour default.
    # -------------------------------------------------------------------------
    fun apsk_runtime_set_brand_tint(r : Float64, g : Float64, b : Float64, a : Float64)
    fun apsk_runtime_clear_brand_tint

    # -------------------------------------------------------------------------
    # Overrides constructors. Each returns a +0 retained `APSK*Overrides`
    # instance. The Crystal renderer then sets fields through the
    # `apsk_overrides_set_*` trampolines below before passing the object
    # pointer into the matching `make_*` call.
    # -------------------------------------------------------------------------
    fun apsk_view_overrides_new : Void*
    fun apsk_button_overrides_new : Void*
    fun apsk_label_overrides_new : Void*
    fun apsk_image_overrides_new : Void*
    fun apsk_text_field_overrides_new : Void*
    fun apsk_secure_field_overrides_new : Void*
    fun apsk_search_field_overrides_new : Void*
    fun apsk_text_area_overrides_new : Void*
    fun apsk_text_editor_overrides_new : Void*
    fun apsk_link_button_overrides_new : Void*
    fun apsk_icon_button_overrides_new : Void*
    fun apsk_divider_overrides_new : Void*
    fun apsk_spacer_overrides_new : Void*
    fun apsk_toggle_overrides_new : Void*
    fun apsk_checkbox_overrides_new : Void*
    fun apsk_radio_group_overrides_new : Void*
    fun apsk_slider_overrides_new : Void*
    fun apsk_stepper_overrides_new : Void*
    fun apsk_segmented_control_overrides_new : Void*
    fun apsk_picker_overrides_new : Void*
    fun apsk_date_picker_overrides_new : Void*
    fun apsk_time_picker_overrides_new : Void*
    fun apsk_color_picker_overrides_new : Void*

    # ---- Group 3 overrides allocators (container widgets) -------------
    fun apsk_navigation_stack_overrides_new : Void*
    fun apsk_navigation_link_overrides_new : Void*
    fun apsk_navigation_split_view_overrides_new : Void*
    fun apsk_tab_view_overrides_new : Void*
    fun apsk_sheet_overrides_new : Void*
    fun apsk_popover_overrides_new : Void*
    fun apsk_alert_overrides_new : Void*
    fun apsk_confirmation_dialog_overrides_new : Void*
    fun apsk_toolbar_overrides_new : Void*
    fun apsk_form_overrides_new : Void*
    fun apsk_grid_overrides_new : Void*
    fun apsk_card_overrides_new : Void*
    fun apsk_surface_overrides_new : Void*
    fun apsk_menu_button_overrides_new : Void*
    fun apsk_toggle_button_overrides_new : Void*
    fun apsk_list_view_overrides_new : Void*

    # ---- Glass (P1 — the Phase 3 "headline visual differentiator") -----
    fun apsk_glass_background_overrides_new : Void*

    # -------------------------------------------------------------------------
    # Overrides field setters. Each takes the `APSK*Overrides` pointer,
    # the ObjC setter selector NAME (e.g. "setBackgroundColor:") as a
    # nul-terminated C string, and a typed value. The C trampoline boxes
    # the value (UIColor/NSColor for `_set_color`, NSNumber for the
    # numeric variants, NSString for `_set_string`) and dispatches
    # `objc_msgSend(target, sel_registerName(setter_name), boxed)`.
    #
    # `nil` / NULL inputs are silently no-ops so the Populator can pass
    # `nil` for "leave at SwiftUI default" cases without conditional
    # branching at every call site.
    # -------------------------------------------------------------------------
    fun apsk_overrides_set_color(target : Void*, setter_name : UInt8*,
                                 r : Float64, g : Float64, b : Float64, a : Float64)
    fun apsk_overrides_set_number(target : Void*, setter_name : UInt8*, value : Float64)
    fun apsk_overrides_set_bool(target : Void*, setter_name : UInt8*, value : Int32)
    fun apsk_overrides_set_string(target : Void*, setter_name : UInt8*, value : UInt8*)

    # Group 3 array-field setters. Container widgets often need to set
    # ObjC array properties (e.g. `tabLabels`, `itemTokens`, `rowCellCounts`)
    # whose elements are NSStrings, NSNumbers (Int64), or NSNumber (Bool).
    # The C trampolines box each element into an NSArray and call the
    # named setter.
    #
    # `setter_name` is the ObjC setter selector NAME with trailing colon
    # ("setTabLabels:"). `values_ptr` is a contiguous block of UTF-8
    # `const char *` pointers for strings; an array of Int64 / Float64
    # for numeric variants; an array of Int32 (0 / non-zero) for bools.
    fun apsk_overrides_set_string_array(target : Void*, setter_name : UInt8*,
                                        values_ptr : Void*, count : Int32)
    fun apsk_overrides_set_int_array(target : Void*, setter_name : UInt8*,
                                     values_ptr : Int64*, count : Int32)
    fun apsk_overrides_set_uint64_array(target : Void*, setter_name : UInt8*,
                                        values_ptr : UInt64*, count : Int32)
    fun apsk_overrides_set_bool_array(target : Void*, setter_name : UInt8*,
                                      values_ptr : Int32*, count : Int32)
    # Setter for an `Int`-typed scalar property (used by selectedIndex on
    # TabView / MenuButton facades).
    fun apsk_overrides_set_int(target : Void*, setter_name : UInt8*, value : Int64)

    # -------------------------------------------------------------------------
    # Facade entry points. Each returns a +1 retained platform view
    # (`UIView*` on iOS, `NSView*` on macOS); Crystal wraps the returned
    # pointer in a `NativeHandle` immediately.
    #
    # `action_token` is the `UInt64` produced by
    # `UI::CallbackRegistry.register_action`. `0` means "no callback wired."
    # -------------------------------------------------------------------------
    fun apsk_make_button(label : UInt8*, overrides : Void*, action_token : UInt64) : Void*

    # ---- Group 1 facades (value display + simple input) ---------------
    fun apsk_make_label(text : UInt8*, overrides : Void*) : Void*
    fun apsk_make_image(source : UInt8*, overrides : Void*) : Void*
    fun apsk_make_text_field(placeholder : UInt8*, initial_text : UInt8*,
                             overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_secure_field(placeholder : UInt8*, initial_text : UInt8*,
                               overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_search_field(placeholder : UInt8*, initial_text : UInt8*,
                               overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_text_area(placeholder : UInt8*, initial_text : UInt8*,
                            overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_text_editor(placeholder : UInt8*, initial_text : UInt8*,
                              overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_link_button(label : UInt8*, url : UInt8*,
                              overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_icon_button(icon : UInt8*, overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_divider(overrides : Void*) : Void*
    fun apsk_make_spacer(overrides : Void*) : Void*

    # ---- Group 2 facades (selection + form controls) ------------------
    fun apsk_make_toggle(label : UInt8*, is_on : Int32, overrides : Void*,
                         action_token : UInt64) : Void*
    fun apsk_make_checkbox(label : UInt8*, is_on : Int32, overrides : Void*,
                           action_token : UInt64) : Void*
    fun apsk_make_radio_group(options : Void*, option_count : Int32,
                              selected_index : Int32,
                              overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_slider(value : Float64, minimum : Float64, maximum : Float64,
                         overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_stepper(label : UInt8*, value : Float64,
                          minimum : Float64, maximum : Float64,
                          overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_segmented_control(segments : Void*, segment_count : Int32,
                                    selected_index : Int32,
                                    overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_picker(label : UInt8*, options : Void*, option_count : Int32,
                         selected_index : Int32,
                         overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_date_picker(label : UInt8*, initial_epoch : Float64,
                              overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_time_picker(label : UInt8*, initial_epoch : Float64,
                              overrides : Void*, action_token : UInt64) : Void*
    fun apsk_make_color_picker(label : UInt8*, r : Float64, g : Float64,
                               b : Float64, a : Float64,
                               overrides : Void*, action_token : UInt64) : Void*

    # ---- Group 3 facades (container widgets) -------------------------
    # Each facade takes a `child_views` Void* (NULL when no children)
    # pointing to a contiguous block of `Void*` platform-view pointers
    # the Crystal renderer obtained from `render_detached`. The Swift
    # facade wraps each pointer with `APSKHostedChild` and embeds them
    # in the SwiftUI parent.
    fun apsk_make_navigation_stack(child_views : Void*, child_count : Int32,
                                   overrides : Void*) : Void*
    fun apsk_make_navigation_link(label : UInt8*, child_views : Void*,
                                  child_count : Int32, overrides : Void*) : Void*
    fun apsk_make_navigation_split_view(child_views : Void*, child_count : Int32,
                                        overrides : Void*) : Void*
    fun apsk_make_tab_view(child_views : Void*, child_count : Int32,
                           overrides : Void*) : Void*
    fun apsk_make_sheet(child_views : Void*, child_count : Int32,
                        overrides : Void*, dismiss_token : UInt64) : Void*
    fun apsk_make_popover(child_views : Void*, child_count : Int32,
                          overrides : Void*, dismiss_token : UInt64) : Void*
    fun apsk_make_alert(title : UInt8*, message : UInt8*, overrides : Void*) : Void*
    fun apsk_make_confirmation_dialog(title : UInt8*, message : UInt8*,
                                      overrides : Void*) : Void*
    fun apsk_make_toolbar(child_views : Void*, child_count : Int32,
                          overrides : Void*) : Void*
    fun apsk_make_form(child_views : Void*, child_count : Int32,
                       overrides : Void*) : Void*
    fun apsk_make_grid(child_views : Void*, child_count : Int32,
                       overrides : Void*) : Void*
    fun apsk_make_card(child_views : Void*, child_count : Int32,
                       overrides : Void*) : Void*
    fun apsk_make_surface(child_views : Void*, child_count : Int32,
                          overrides : Void*) : Void*
    fun apsk_make_menu_button(label : UInt8*, overrides : Void*) : Void*
    fun apsk_make_toggle_button(label : UInt8*, overrides : Void*,
                                action_token : UInt64) : Void*
    # `UI::ListView` (§6 #25). The Crystal renderer flattens all section
    # items into a single child-views array and emits `setSectionHeaders` /
    # `setSectionFooters` / `setSectionItemCounts` on the overrides so the
    # facade can slice items back into SwiftUI `Section`s.
    fun apsk_make_list_view(child_views : Void*, child_count : Int32,
                            overrides : Void*) : Void*

    # ---- Glass facade (P1) --------------------------------------------
    # `child_view` is a single platform-view pointer (the content the
    # glass material backs) or NULL for an empty glass card. Unlike the
    # Group-3 container facades (which take a Void* + count), Glass takes
    # a single child because the SwiftUI `.glassEffect()` modifier
    # composes onto a single content view.
    fun apsk_make_glass_background(overrides : Void*, child_view : Void*) : Void*

    # -------------------------------------------------------------------------
    # Phase 3 Remediation 4 — reactive facade entry points.
    #
    # Each `apsk_make_*_reactive` mirrors the matching static `apsk_make_*`
    # constructor but takes an extra `out_state : Void**`. The Swift facade
    # writes a +1 retained pointer to an `ObservableObject` state through
    # that out-parameter; Crystal stores it on `NativeHandle#state_handle`
    # and later calls the mutator helpers below.
    #
    # `out_state` may be NULL; the facade then behaves identically to the
    # legacy static path. Renderers always pass a non-NULL slot today.
    # -------------------------------------------------------------------------
    fun apsk_make_label_reactive(text : UInt8*, overrides : Void*,
                                 out_state : Void**) : Void*
    fun apsk_make_button_reactive(label : UInt8*, overrides : Void*,
                                  action_token : UInt64, out_state : Void**) : Void*
    fun apsk_make_toggle_reactive(label : UInt8*, is_on : Int32, overrides : Void*,
                                  action_token : UInt64, out_state : Void**) : Void*
    fun apsk_make_icon_button_reactive(icon : UInt8*, overrides : Void*,
                                       action_token : UInt64, out_state : Void**) : Void*
    fun apsk_make_slider_reactive(value : Float64, minimum : Float64, maximum : Float64,
                                  overrides : Void*, action_token : UInt64,
                                  out_state : Void**) : Void*

    # Phase 3 Remediation 10 — reactive Sheet facade entry. `out_state`
    # receives a +1 retained `APSKSheetState*` so Crystal-side mutation
    # of `UI::Sheet#is_presented` can flow through
    # `apsk_sheet_set_presented` to flip the SwiftUI `.sheet(isPresented:)`
    # binding without rebuilding the view tree.
    fun apsk_make_sheet_reactive(child_views : Void*, child_count : Int32,
                                 overrides : Void*, dismiss_token : UInt64,
                                 out_state : Void**) : Void*

    # -------------------------------------------------------------------------
    # State mutators. Implemented directly in Swift via `@_cdecl` (see
    # `swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Facades/
    # ReactiveState.swift`). The Crystal-side widget mutators
    # (`UI::Label#text=`, `UI::Button#background=`, etc.) dispatch here.
    # -------------------------------------------------------------------------
    fun apsk_label_set_text(state : Void*, text : UInt8*)
    fun apsk_button_set_background_color(state : Void*,
                                         r : Float64, g : Float64,
                                         b : Float64, a : Float64)
    fun apsk_button_clear_background_color(state : Void*)
    fun apsk_button_set_foreground_color(state : Void*,
                                         r : Float64, g : Float64,
                                         b : Float64, a : Float64)
    fun apsk_button_clear_foreground_color(state : Void*)
    fun apsk_button_set_corner_radius(state : Void*, value : Float64)
    fun apsk_button_clear_corner_radius(state : Void*)
    # Phase 6.11 — reactive disabled mutator (parallel to set_value /
    # set_text). Crystal-side `UI::Button#disabled=` setter calls this
    # when the SwiftKit state handle has been captured.
    fun apsk_button_set_disabled(state : Void*, disabled : Int32)
    # Phase 2 of the view-layer plan: the title of a patched button.
    fun apsk_button_set_label(state : Void*, label : UInt8*)
    fun apsk_toggle_set_value(state : Void*, is_on : Int32)
    fun apsk_slider_set_value(state : Void*, value : Float64)
    # Phase 3 Remediation 10 — Sheet presentation mutator.
    fun apsk_sheet_set_presented(state : Void*, is_presented : Int32)

    # Drop the +1 retain Swift's `Unmanaged.passRetained` placed on the
    # state object inside the matching `apsk_make_*_reactive` call. Safe
    # to call with NULL.
    fun apsk_state_release(state : Void*)

    # Phase 1 of the view-layer plan: the action contract
    # (Facades/ActionPhase.swift). `state` is the handle of a Button,
    # IconButton or Toggle. `enable` turns pending/busy/success/error on for
    # that control and returns 0 when the state carries no action phase;
    # `finish` applies an outcome (`kind` is `UI::ActionOutcome#native_kind`,
    # `message` may be NULL); `phase` reads the current phase (main thread).
    # `retain` keeps a state alive while its action runs; balance it with
    # `apsk_state_release`.
    fun apsk_action_enable(state : Void*) : Int32
    fun apsk_action_finish(state : Void*, kind : Int32, message : UInt8*)
    # Shows *fraction* (0 to 1) of a long action as a progress bar under the
    # control while it is busy.
    # Puts a control rendered while its action runs straight into busy.
    fun apsk_action_resume(state : Void*)
    fun apsk_action_progress(state : Void*, fraction : Float64)
    fun apsk_action_phase(state : Void*) : Int32
    fun apsk_state_retain(state : Void*)
  end

# Wave C6a: the accordion (and standalone disclosure group), the toast,
# the share button and the popover trigger, Swift-owned on both
# platforms (AppKitLeaves/ and UIKitLeaves/ export the same symbols).
# Each `make` returns a +1 retained view. `titles` and `contents` hold
# `count` entries; a NULL content is an empty section; an open index of
# -1 closes every section. The `*_click_header`, `*_present`, `*_leave`
# and `*_show_*` entry points act as the person would, for specs and
# validation captures. Each returns 1 when it acted, 0 when the view is not
# of that kind, and -1 when the call changed nothing (`APSKDriveStatus`).
lib LibSwiftKitOverlays
  fun apsk_make_accordion(titles : UInt8**, contents : Void**, count : Int32, open_index : Int32,
                          open_change_token : UInt64, toggle_token : UInt64) : Void*
  fun apsk_accordion_click_header(view : Void*, index : Int32) : Int32
  fun apsk_accordion_open_index(view : Void*) : Int32
  fun apsk_make_toast(message : UInt8*, action_label : UInt8*, close_label : UInt8*, dismiss_after : Float64,
                      pauses_on_hover : Int32, is_presented : Int32, close_token : UInt64,
                      action_token : UInt64, dismiss_token : UInt64) : Void*
  fun apsk_toast_present(view : Void*) : Int32
  fun apsk_toast_leave(view : Void*, reason : Int32) : Int32
  fun apsk_make_share_button(label : UInt8*, shared_label : UInt8*, url : UInt8*, title : UInt8*, text : UInt8*) : Void*
  fun apsk_share_button_show_shared(view : Void*)
  fun apsk_make_popover_trigger(label : UInt8*, content : Void*, arrow_edge : Int32, width : Float64,
                                height : Float64, dismiss_token : UInt64) : Void*
end

{% if flag?(:macos) %}
  # Phase 3 of the view-layer plan: plain AppKit leaf controls
  # (swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/AppKitLeaves/).
  # Each `make` returns a +1 retained view (an AppKit control, or the
  # SwiftUI facade when the AppKit control cannot draw an override the
  # view sets) and writes a +1 retained state through `out_state`; the
  # state answers the same `apsk_*_set_*` mutators as the SwiftUI one.
  @[Link(framework: "AppKit")]
  lib LibSwiftKitAppKitLeaves
    fun apsk_make_appkit_label(text : UInt8*, overrides : Void*, out_state : Void**) : Void*
    fun apsk_make_appkit_button(label : UInt8*, overrides : Void*, action_token : UInt64, out_state : Void**) : Void*
    fun apsk_make_appkit_toggle(label : UInt8*, is_on : Int32, overrides : Void*, action_token : UInt64, out_state : Void**) : Void*
    # `UI::Checkbox`: the toggle view of the checkbox style (AppKitLeaves/AppKitCheckboxEntry.swift).
    fun apsk_make_appkit_checkbox(label : UInt8*, is_checked : Int32, overrides : Void*, action_token : UInt64, out_state : Void**) : Void*
    # `UI::Slider`: an `NSSlider` (AppKitLeaves/AppKitSlider.swift); its state answers `apsk_slider_set_value`.
    fun apsk_make_appkit_slider(value : Float64, minimum : Float64, maximum : Float64, overrides : Void*, action_token : UInt64, out_state : Void**) : Void*
    # The connected (style 1) and gliding (style 2) segmented controls
    # (AppKitLeaves/AppKitSegmentedControl.swift). *segments* is a C array
    # of UTF-8 strings; the change fires *action_token* with the new index.
    fun apsk_make_appkit_segmented_control(segments : UInt8**, count : Int32, selected : Int32, style : Int32, action_token : UInt64, accessibility_label : UInt8*) : Void*
    # The split button (AppKitLeaves/AppKitSplitButton.swift): one token per
    # menu item (0 for none) and one for the primary half.
    # *item_symbols* holds each item's SF Symbol name (NULL or "" for none);
    # *item_destructive* is 1 for each destructive item. Either may be NULL.
    fun apsk_make_appkit_split_button(label : UInt8*, item_labels : UInt8**, item_count : Int32, item_tokens : UInt64*,
                                      item_symbols : UInt8**, item_destructive : Int32*,
                                      primary_token : UInt64, accessibility_label : UInt8*) : Void*
    # The text field (AppKitLeaves/AppKitTextField.swift): a plain
    # NSTextField, or NSSecureTextField when *is_secure* is 1. Each edit fires
    # *action_token* (0 for none) with the new text; *content_kind* is a
    # `UI::TextContentType` value.
    fun apsk_make_appkit_text_field(placeholder : UInt8*, text : UInt8*, is_secure : Int32, is_disabled : Int32,
                                    action_token : UInt64, accessibility_label : UInt8*, content_kind : Int32) : Void*
    # 1 when *view* is an AppKit leaf control, 0 for a SwiftUI hosting view.
    fun apsk_view_is_appkit_leaf(view : Void*) : Int32
    # A list row laid out by frame (AppKitRowLine.swift): a +1 row line;
    # whether a view is one; a child put at an index of it; a label inside
    # it (a drawn label, or what `apsk_make_appkit_label` builds).
    fun apsk_make_row_line(spacing : Float64, vertical_alignment : Int32, top : Float64, leading : Float64, bottom : Float64, trailing : Float64) : Void*
    fun apsk_view_is_row_line(view : Void*) : Int32
    fun apsk_row_line_insert_child(row : Void*, child : Void*, index : LibC::Long) : Void
    fun apsk_make_row_line_label(text : UInt8*, overrides : Void*, out_state : Void**) : Void*

    # One copy of a marquee's *items* (separated by U+001F) as one view,
    # *gap* points between items, drawn over its whole bounds. A *copy_index*
    # past 0 is a repeat assistive technology skips. Returns a +1 NSView.
    fun apsk_make_appkit_marquee_copy(items : UInt8*, gap : Float64, copy_index : Int32) : Void*
  end

  # Wave C6a, macOS only: the toast X hover look, and the popover frames
  # (popover window then the visible frame of its screen, x/y/width/height
  # each; returns 1 when shown).
  lib LibSwiftKitOverlaysAppKit
    fun apsk_toast_show_close_hover(view : Void*)
    fun apsk_popover_trigger_show(view : Void*)
    fun apsk_popover_trigger_frames(view : Void*, out_frames : Float64*) : Int32
    fun apsk_popover_trigger_close(view : Void*)
  end
{% end %}

{% if flag?(:ios) %}
  lib LibSwiftKitOverlaysUIKit
    # Adds a UIToolTipInteraction with *text* to *view*.
    fun apsk_uikit_add_tooltip(view : Void*, text : UInt8*)
  end
{% end %}
{% end %}
