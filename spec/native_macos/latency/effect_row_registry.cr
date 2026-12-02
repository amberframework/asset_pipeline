# The effect rows of the macOS tap-latency lane (BUILD_PLAN section 2.5):
# one row per effect, `effect_<NN>_<slug>`, each the probe's screen with the
# effect on every row, measured against the row it is built on.
#
# A wave registers its effect with one line in its own rows file
# (`effect_rows.cr` here; the premium shard keeps its own):
#
# ```
# # An effect on a control: every row's control, and the probe's own.
# TapLatencyProbe::EffectRows.add_effect 1, "rotating_glow_border", on: :button, motion: :loop, scenario: :busy { RotatingGlowBorder.new }
# # A view of its own, added to every row.
# TapLatencyProbe::EffectRows.add_view 18, "skeleton", motion: :loop, lists: true { UI::Skeleton.new(shape: :line, width: 80.0, height: 10.0) }
# # A view whose value follows the taps: on scenario: :patch every tap
# # patches it.
# TapLatencyProbe::EffectRows.add_view 78, "stepper_roll", motion: :state, scenario: :patch { UI::Stepper.new(0.0, 99.0, (TapLatencyProbe.tap_count % 100).to_f) }
# # A control style, not a `UI::Effect`: the probe puts its state probe
# # effect on the tapped control, so the state gates still apply.
# TapLatencyProbe::EffectRows.add_style 51, "drawn_check_mark", on: :toggle, motion: :state, scenario: :revert do |view|
#   view.style = UI::ToggleStyle::Checkbox if view.is_a?(UI::Toggle)
# end
# # A view of its own that each tap acts on, as the person would: the first
# # row's mounted view goes to `drive` with the tap number (1, 2, ...), and
# # `drive` returns the SwiftKit entry point's status (`EffectRow::DriveStatus`).
# TapLatencyProbe::EffectRows.add_view 48, "accordion", motion: :state,
#   drive: ->(view : Void*, tap : Int32) { LibSwiftKitOverlays.apsk_accordion_click_header(view, tap % 2) } do
#   accordion
# end
# ```
#
# `run_tap_latency_lane.rb` asks the probe for the registered rows
# (`PROBE_LIST_EFFECT_ROWS=1`) and runs each one, so a row needs no entry in
# thresholds.yml. What each choice means for the row is in `EffectRow`.

require "json"

module TapLatencyProbe
  # A `drive:` proc reached a mounted view of another kind than it acts on:
  # the lane would measure nothing while staying green, so the probe stops.
  class WrongViewDrivenError < Exception
  end

  # One registered effect row.
  struct EffectRow
    # What a `drive:` proc returns: the status of the SwiftKit entry point it
    # calls (`APSKDriveStatus`).
    enum DriveStatus
      # The view was another kind; nothing happened.
      WrongView = 0
      # The view's state changed.
      Drove = 1
      # The view was the right kind, but the call changed nothing.
      Unchanged = -1
    end

    # How the effect moves; sets how long the row runs.
    enum Motion
      # Drawn once (a layout utility): 40 taps, which prove no regression.
      Static
      # Moves when the control's state changes: 100 taps.
      State
      # Moves all the time (shimmer, pulse, orb): 100 taps every 300 ms,
      # 30 s of motion with taps through it.
      Loop
    end

    # Which states the row drives on the control the probe taps. Each
    # scenario is built on an existing row of thresholds.yml, which is the
    # row the effect row is measured against (`baseline_row`).
    enum Scenario
      # Hover, press and release; the tap does nothing (`press`).
      Press
      # A 90 ms action: busy shows, then holds for `hold-busy-min` (`quick`).
      Quick
      # A 1 s action: pending, busy, success (`slow`).
      Busy
      # The same action fails: busy, then error (`slow_failure`).
      Failure
      # A switch whose action fails slides back: error and revert
      # (`toggle_failure`). Only an effect on a toggle sees it.
      Revert
      # Every tap patches every row (`rerender`): effects on controls that
      # patch.
      Patch
    end

    # Which control of each row carries the effect.
    enum Target
      Button
      Toggle
      Label
      # A view the row adds (`add_view`).
      AddedView
    end

    # The row each scenario is built on.
    BASE_ROW_NAMES = {
      Scenario::Press   => "press",
      Scenario::Quick   => "quick",
      Scenario::Busy    => "slow",
      Scenario::Failure => "slow_failure",
      Scenario::Revert  => "toggle_failure",
      Scenario::Patch   => "rerender",
    }

    # The probe scenario each scenario runs (tap_latency_probe_app.cr).
    PROBE_SCENARIOS = {
      Scenario::Press   => "press",
      Scenario::Quick   => "quick",
      Scenario::Busy    => "slow",
      Scenario::Failure => "slow_failure",
      Scenario::Revert  => "toggle_failure",
      Scenario::Patch   => "rerender",
    }

    SLUG_PATTERN = /\A[a-z][a-z0-9]*(?:_[a-z0-9]+)*\z/
    # Survey rows are 1 to 77; the catalog items with no survey row take 78
    # (stepper roll), 79 (transformations), 80 (toast close) and 81 (icon
    # set), in the build plan's order; 0 is the lane's own state probe.
    NUMBER_RANGE = 0..99

    getter number : Int32
    getter slug : String
    getter target : Target
    getter motion : Motion
    getter scenario : Scenario
    # True for an effect used in lists: the row also runs on the 120-row
    # screen.
    getter? used_in_lists : Bool
    # True for an effect that changes on hover: the row moves the pointer
    # onto the control before each tap and gates the first change.
    getter? reacts_to_hover : Bool
    # True for an added view the probe taps itself (a drawn control): it
    # takes the place of the probe's button, so every tap presses it.
    getter? taps_added_view : Bool
    # Where the taps land across the tapped control, as fractions of its
    # width: odd taps at the first, even taps at the second (a segmented
    # control alternates between two segments, so every tap selects).
    getter click_fractions : Tuple(Float64, Float64)
    # A switch style the row gives every toggle, the tapped one included
    # (`add_switch_style`).
    getter toggle_style : UI::ToggleStyle?
    # C6c row 79: true for an effect whose busy look closes the control's
    # shape (the transformation's round pill). The lane then also reads busy
    # when the drawn surface shrinks under 60 % of rest
    # (`probe_watch_busy_coverage`); every other row reads busy from the
    # label ink alone.
    getter? busy_closes_shape : Bool

    def initialize(@number : Int32, @slug : String, @target : Target, @motion : Motion, @scenario : Scenario,
                   @used_in_lists : Bool, @reacts_to_hover : Bool,
                   @effect_builder : Proc(UI::Effect)? = nil, @view_builder : Proc(UI::View)? = nil,
                   @style_builder : Proc(UI::View, Nil)? = nil,
                   @taps_added_view : Bool = false, @click_fractions : Tuple(Float64, Float64) = {0.5, 0.5},
                   @toggle_style : UI::ToggleStyle? = nil,
                   @view_driver : Proc(Void*, Int32, Int32)? = nil,
                   @tap_interval_ms : Int32? = nil, @busy_closes_shape : Bool = false,
                   @reverting_view_builder : Proc(UI::View)? = nil)
      unless NUMBER_RANGE.includes?(@number)
        raise ArgumentError.new("effect row number must be in #{NUMBER_RANGE}, got #{@number}")
      end
      unless SLUG_PATTERN.matches?(@slug)
        raise ArgumentError.new("effect row slug must be snake_case, for example \"rotating_glow_border\", got #{@slug.inspect}")
      end
      # C6c row 62: a reverting view (`add_reverting_view`) is the tapped
      # control of the revert scenario in place of the switch.
      if @scenario.revert? && !@target.toggle? && @reverting_view_builder.nil?
        raise ArgumentError.new("#{row_name}: the revert scenario taps a switch, so the effect goes on: :toggle")
      end
      if @reacts_to_hover && !on_tapped_control?
        raise ArgumentError.new("#{row_name}: hover is measured on the control the probe taps (a button, or the switch in the revert scenario); register the effect on: #{@scenario.revert? ? ":toggle" : ":button"}")
      end
      unless @click_fractions.all? { |fraction| (0.0..1.0).includes?(fraction) }
        raise ArgumentError.new("#{row_name}: click fractions are fractions of the control's width, from 0.0 to 1.0, got #{@click_fractions}")
      end
      if @taps_added_view && @view_builder.nil?
        raise ArgumentError.new("#{row_name}: only an added view can be the tapped control")
      end
      if @used_in_lists && !(@scenario.press? || @scenario.patch?)
        raise ArgumentError.new("#{row_name}: the 120-row screen exists for the press and patch scenarios only")
      end
      # A reverting view (`add_reverting_view`, C6c row 62) is the revert
      # scenario's tapped control, so it is the one added view on :revert.
      if @target.added_view? && @reverting_view_builder.nil? && !(@scenario.press? || @scenario.patch?)
        raise ArgumentError.new("#{row_name}: an added view runs on the press or patch scenario only")
      end
    end

    # True for a row that styles its control and adds no `UI::Effect` (an
    # `add_style` row). The probe then puts its state probe effect on the
    # tapped control, so the lane still reads the states the style gets.
    def styles_without_an_effect? : Bool
      !@style_builder.nil? && @effect_builder.nil?
    end

    # True when the probe's own tapped control carries the effect: a button,
    # or the switch in the revert scenario. The lane then reads the states
    # its effects receive. A switch style carries no effect, so its row
    # reads none.
    def on_tapped_control? : Bool
      # C6c row 62: a reverting view carries no effect.
      return false if @reverting_view_builder
      return false if toggle_style && @effect_builder.nil?
      scenario.revert? ? target.toggle? : target.button?
    end

    # The row's name in the lane: `effect_<NN>_<slug>`.
    def row_name : String
      "effect_%02d_%s" % {number, slug}
    end

    def base_row_name : String
      BASE_ROW_NAMES[scenario]
    end

    # Adds the effect to *view* when this row's effect goes on views of that
    # kind; adds nothing otherwise.
    def apply_effect(view : UI::View) : Nil
      if (style = toggle_style) && view.is_a?(UI::Toggle)
        view.style = style
      end
      matches = case view
                when UI::Button then target.button?
                when UI::Toggle then target.toggle?
                when UI::Label  then target.label?
                else                 false
                end
      return unless matches
      if style_builder = @style_builder
        style_builder.call(view)
      end
      if builder = @effect_builder
        view.with_effect(builder.call)
      end
    end

    # The view this row adds to each row of the screen, or nil.
    def added_view : UI::View?
      if builder = @view_builder
        builder.call
      end
    end

    # C6c row 62: true when the row taps a view of its own in place of the
    # failing switch (`add_reverting_view`); the helper then watches that
    # view as the reverting control.
    def reverts_a_view_of_its_own? : Bool
      !@reverting_view_builder.nil?
    end

    # C6c row 62: the control the revert scenario taps in place of the
    # failing switch (`add_reverting_view`), or nil.
    def reverting_view : UI::View?
      if builder = @reverting_view_builder
        builder.call
      end
    end

    # True when each tap also acts on the first row's added view (`drive:`).
    def drives_added_view? : Bool
      !@view_driver.nil?
    end

    # Acts on the first row's mounted added view (*native_view*) for tap
    # number *tap_number*, inside the tap's main-thread turn, so the row
    # measures the main-thread time the action adds. Returns true when the
    # view's state changed; false when the call changed nothing, or for a
    # row registered without `drive:`. Raises `WrongViewDrivenError` when
    # the view is not the kind the driver acts on.
    def drive_added_view(native_view : Void*, tap_number : Int32) : Bool
      driver = @view_driver
      return false unless driver
      status = DriveStatus.from_value?(driver.call(native_view, tap_number))
      if status.nil? || status.wrong_view?
        raise WrongViewDrivenError.new("#{row_name}: tap #{tap_number} reached a mounted view of another kind than its drive: acts on")
      end
      status.drove?
    end

    # C6c row 62: a row whose taps must come further apart than the lane's
    # 300 ms (each tap starts an action that fails and reverts), or nil for
    # the lane's own interval.
    getter tap_interval_ms : Int32?

    # What the lane runner reads for this row.
    def to_listing : Listing
      Listing.new(row_name, slug, target.to_s.underscore, motion.to_s.underscore, PROBE_SCENARIOS[scenario],
        base_row_name, used_in_lists?, reacts_to_hover?, on_tapped_control?, taps_added_view?, drives_added_view?,
        tap_interval_ms)
    end

    # One row as `PROBE_LIST_EFFECT_ROWS=1` prints it.
    struct Listing
      include JSON::Serializable

      getter row_name : String
      getter slug : String
      getter target : String
      getter motion : String
      getter scenario : String
      getter base_row_name : String
      getter used_in_lists : Bool
      getter reacts_to_hover : Bool
      getter on_tapped_control : Bool
      getter taps_added_view : Bool
      getter drives_added_view : Bool
      # C6c row 62: the row's own tap interval, or nil.
      getter tap_interval_ms : Int32?

      def initialize(@row_name, @slug, @target, @motion, @scenario, @base_row_name, @used_in_lists, @reacts_to_hover,
                     @on_tapped_control, @taps_added_view, @drives_added_view, @tap_interval_ms = nil)
      end
    end
  end

  # The registered effect rows. Rows files register at program start (top
  # level, before `TapLatencyProbe.run`), on the main thread; the probe only
  # reads the list after that.
  module EffectRows
    @@list_of_rows = [] of EffectRow
    @@tap_handler : Proc(Nil)? = nil

    # The probe's tap handler, which a tapped added view's own callback
    # reaches through `record_tap` (the lane counts a tap when it runs).
    def self.on_tap(&handler : -> Nil) : Nil
      @@tap_handler = handler
    end

    # Called from a tapped added view's callback (its selection, flip or
    # action): runs the probe's tap handler, when the probe set one.
    def self.record_tap : Nil
      if handler = @@tap_handler
        handler.call
      end
    end

    # Registers an effect that goes on a control: every row's *on* control,
    # and the probe's own tapped control when it is of that kind.
    def self.add_effect(number : Int32, slug : String, *, on target : EffectRow::Target, motion : EffectRow::Motion,
                        scenario : EffectRow::Scenario = :press, lists : Bool = false, hover : Bool = false,
                        busy_closes_shape : Bool = false, &builder : -> UI::Effect) : EffectRow
      if target.added_view?
        raise ArgumentError.new("add_effect puts an effect on a control; use add_view for a view of its own")
      end
      register(EffectRow.new(number, slug, target, motion, scenario, lists, hover, effect_builder: builder,
        busy_closes_shape: busy_closes_shape))
    end

    # Registers an effect that is a control style rather than a `UI::Effect`
    # (the drawn check mark of `ToggleStyle::Checkbox`): *style* sets it on
    # every row's *on* control, and on the probe's own tapped control when it
    # is of that kind.
    #
    # ```
    # TapLatencyProbe::EffectRows.add_style 51, "drawn_check_mark", on: :toggle, motion: :state, scenario: :revert do |view|
    #   view.style = UI::ToggleStyle::Checkbox if view.is_a?(UI::Toggle)
    # end
    # ```
    def self.add_style(number : Int32, slug : String, *, on target : EffectRow::Target, motion : EffectRow::Motion,
                       scenario : EffectRow::Scenario = :press, lists : Bool = false, hover : Bool = false,
                       &style : UI::View -> Nil) : EffectRow
      if target.added_view?
        raise ArgumentError.new("add_style styles a control; use add_view for a view of its own")
      end
      register(EffectRow.new(number, slug, target, motion, scenario, lists, hover, style_builder: style))
    end

    # Registers an effect that is a view of its own, added to every row of
    # the screen. On *scenario* `:press` (the default) the tap changes
    # nothing; on `:patch` every tap builds the screen again and patches
    # each added view, so a builder that reads `TapLatencyProbe.tap_count`
    # gets a new value on every tap. With `taps: true` the view is also the
    # control the probe taps, at *click_at* (fractions of its width, odd and
    # even taps). With *drive*, each tap also acts on the first row's mounted
    # view: *drive* gets the native view and the tap number and returns the
    # status of the entry point it calls (`EffectRow::DriveStatus`).
    # *interval_ms* (C6c row 62) spaces the taps further apart than the
    # lane's 300 ms, for a drive that starts an action each tap must wait out.
    #
    # ```
    # TapLatencyProbe::EffectRows.add_view 78, "stepper_roll", motion: :state, scenario: :patch do
    #   UI::Stepper.new(0.0, 99.0, (TapLatencyProbe.tap_count % 100).to_f)
    # end
    # ```
    def self.add_view(number : Int32, slug : String, *, motion : EffectRow::Motion,
                      scenario : EffectRow::Scenario = :press, lists : Bool = false,
                      taps : Bool = false, click_at : Tuple(Float64, Float64) = {0.5, 0.5},
                      drive : Proc(Void*, Int32, Int32)? = nil, interval_ms : Int32? = nil,
                      &builder : -> UI::View) : EffectRow
      register(EffectRow.new(number, slug, :added_view, motion, scenario, lists, false, view_builder: builder,
        taps_added_view: taps, click_fractions: click_at, view_driver: drive, tap_interval_ms: interval_ms))
    end

    # Registers a switch style: every toggle of the screen takes *style*,
    # the tapped one included, in *scenario* (`:revert` runs the failing
    # switch of `toggle_failure`).
    def self.add_switch_style(number : Int32, slug : String, style : UI::ToggleStyle, *,
                              scenario : EffectRow::Scenario = :revert) : EffectRow
      register(EffectRow.new(number, slug, :toggle, :state, scenario, false, false, toggle_style: style))
    end

    # C6c row 62: registers a value control whose action fails, tapped in
    # place of the failing switch of `toggle_failure`, so the row runs that
    # row's revert gates on it (the error mark, the revert's first move, its
    # settling, its minimum motion, the missing taps). The view's action
    # must fail and mark its work (`TapLatencyProbe::SaveAfterDelay`), and
    # the probe's helper must find it as it finds a switch.
    def self.add_reverting_view(number : Int32, slug : String, &builder : -> UI::View) : EffectRow
      register(EffectRow.new(number, slug, :added_view, :state, :revert, false, false,
        reverting_view_builder: builder))
    end

    def self.list_of_rows : Array(EffectRow)
      @@list_of_rows.dup
    end

    # The row named *row_name*, or nil.
    def self.find(row_name : String) : EffectRow?
      @@list_of_rows.find { |row| row.row_name == row_name }
    end

    # Every row as JSON, for the lane runner.
    def self.to_json : String
      @@list_of_rows.map(&.to_listing).to_json
    end

    private def self.register(row : EffectRow) : EffectRow
      if @@list_of_rows.any? { |existing| existing.row_name == row.row_name }
        raise ArgumentError.new("effect row #{row.row_name} is registered twice")
      end
      @@list_of_rows << row
      row
    end
  end
end
