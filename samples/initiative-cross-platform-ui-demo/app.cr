# Phase 6 — Cascade demo app.
#
# A single Crystal source that compiles to web (HTML), macOS (AppKit
# .app), and iOS (UIKit simulator .app). The build targets live under
# samples/initiative-cross-platform-ui-demo/{web,macos,ios}; each picks
# this file up via `require` and feeds the selected screen into its
# platform renderer.
#
# Slug source (in priority order):
#   1. ENV["DEMO_SLUG"]
#   2. ARGV[0]
#   3. default "demo-sign-in"
#
# Five screens are addressable by stable slugs (Phase 6 brief decision #7):
#   demo-sign-in     -> InitiativeDemo::SignInScreen
#   demo-dashboard   -> InitiativeDemo::DashboardScreen
#   demo-detail      -> InitiativeDemo::DetailScreen
#   demo-settings    -> InitiativeDemo::SettingsScreen
#   demo-tier-three  -> InitiativeDemo::TierThreeScreen
#
# Plus a meta-slug `demo-all` that the quad-comparison harness uses to
# iterate the screens in sequence (each surface captures all 5 in turn).

require "../../src/ui"
require "./brand"
require "./screens/state"
require "./screens/sign_in"
require "./screens/dashboard"
require "./screens/detail"
require "./screens/settings"
require "./screens/tier_three"

module InitiativeDemo
  SLUGS = [
    "demo-sign-in",
    "demo-dashboard",
    "demo-detail",
    "demo-settings",
    "demo-tier-three",
  ]

  # How a platform lays out a screen's root column.
  enum ColumnLayout
    # The browser shrinks the column from its design width down to 320 px.
    Web
    # The window is wider than every column, so the design width is exact.
    Mac
    # The column is as wide as the phone's safe area, up to the design width.
    Phone

    def self.current : ColumnLayout
      {% if flag?(:ios) %}
        Phone
      {% elsif flag?(:macos) %}
        Mac
      {% else %}
        Web
      {% end %}
    end
  end

  # The width a phone leaves for content: its safe area less *margins* (both
  # sides together), up to *design_width*.
  def self.phone_width(design_width : Float64, margins : Float64) : Float64
    (UI::DesignTokens::DeviceMetrics.current.content_width_pt - margins).clamp(0.0, design_width)
  end

  # Sizes a screen's root column and returns the width inside its padding.
  # The native renderers lay a view out at one width, so they get the same
  # minimum and maximum.
  def self.fit_column(root : UI::VStack, design_width : Float64,
                      layout : ColumnLayout = ColumnLayout.current) : Float64
    column = layout.phone? ? phone_width(design_width, margins: 0.0) : design_width
    root.minimum_width = layout.web? ? 320.0 : column
    root.maximum_width = column
    (column - root.padding.leading - root.padding.trailing).clamp(0.0, nil)
  end

  # Lays a wrapping paragraph out in *width*. The web and the phone cap the
  # label. A Mac label wraps at the width of its row, so it gets a row; with a
  # cap of its own it is measured on one line and cut off.
  def self.paragraph(text : UI::Label, width : Float64, layout : ColumnLayout = ColumnLayout.current) : UI::View
    unless layout.mac?
      text.maximum_width = width
      return text
    end
    row = UI::HStack.new(spacing: 0.0)
    row.minimum_width = width
    row.maximum_width = width
    row << text
  end

  # A row for a label, a spacer and a control. On a phone it is as wide as the
  # column, so controls line up at the trailing edge, as in iOS Settings.
  def self.control_row(width : Float64, layout : ColumnLayout = ColumnLayout.current) : UI::HStack
    row = UI::HStack.new(spacing: 12.0)
    if layout.phone?
      row.minimum_width = width
      row.maximum_width = width
    end
    row
  end

  # A row of buttons in a column *width* wide. On a phone every button is as
  # wide as its own label and 44 points tall, and a spacer takes the width the
  # buttons leave. The Mac and the web size their buttons themselves.
  def self.button_row(list_of_buttons : Array(UI::Button), width : Float64,
                      layout : ColumnLayout = ColumnLayout.current) : UI::HStack
    row = control_row(width, layout)
    list_of_buttons.each do |button|
      if layout.phone?
        button.minimum_height = PHONE_BUTTON_HEIGHT
        button.maximum_height = PHONE_BUTTON_HEIGHT
      end
      row << button
    end
    row << UI::Spacer.new if layout.phone?
    row
  end

  # The touch target Apple asks for, in points.
  PHONE_BUTTON_HEIGHT = 44.0

  # Build the requested screen as a UI::View.  Used by the per-platform
  # entry points (web/static_site_generator.cr, macos/host.cr, the iOS
  # bridge) to render any screen by slug.
  def self.build_screen(slug : String, state : InitiativeDemo::State? = nil) : UI::View
    state ||= InitiativeDemo::State.new
    case slug
    when "demo-sign-in"
      SignInScreen.build(state)
    when "demo-dashboard"
      DashboardScreen.build(state)
    when "demo-detail"
      DetailScreen.build(state)
    when "demo-settings"
      SettingsScreen.build(state)
    when "demo-tier-three"
      TierThreeScreen.build(state)
    else
      placeholder = UI::Label.new("Unknown slug: #{slug}")
      placeholder.accessibility_label = "Unknown slug"
      placeholder.as(UI::View)
    end
  end

  # Returns the screen wrapped in a NavigationStack with a title — the
  # canonical surface for native renderers (web ignores the
  # NavigationStack chrome and just renders the root).
  def self.build_navigated(slug : String, state : InitiativeDemo::State? = nil) : UI::View
    inner = build_screen(slug, state)
    title = case slug
            when "demo-sign-in"    then "Welcome"
            when "demo-dashboard"  then "Cascade"
            when "demo-detail"     then "Detail"
            when "demo-settings"   then "Settings"
            when "demo-tier-three" then "Platform widgets"
            else                        "Demo"
            end
    stack = UI::NavigationStack.new(inner, title)
    stack.large_title = (slug == "demo-dashboard")
    stack.accessibility_label = "Navigation: #{title}"
    stack.test_id = "demo-navigation-stack"
    stack.as(UI::View)
  end
end
