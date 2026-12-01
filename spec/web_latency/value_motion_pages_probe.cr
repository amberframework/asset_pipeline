# The web latency lane's value motion pages (BUILD_PLAN C3): the stepper's
# value roll, the drawn check mark (row 51) and the rolling price (rows 09
# and 32). For each page: the per-frame main-thread cost while its values
# roll or its marks draw, long animation frames, each motion's length
# against its token, the direction of each roll, and the Reduce Motion form.
# Required by web_latency_probe.cr; the numbers land in result.json under
# `value_motion`, and thresholds.yml gates them.

module WebLatencyProbe
  VALUE_MOTION_PAGES_PATH = "/docs/web-design-system/catalog/effects"

  # The motion error a page reports when it measured no motion: above every
  # gate, so it fails.
  NO_MOTION_MEASURED_MS = 1_000_000.0

  # What the lane measured on one value motion page.
  struct ValueMotionPageResult
    include JSON::Serializable

    getter main_thread : MainThreadCost = MainThreadCost.unmeasured
    getter long_animation_frames : Int32 = -1
    # Largest gap between a motion's length and its token.
    getter motion_duration_error_ms : Float64 = -1.0
    # Page-specific checks (each must be true).
    getter checks : Hash(String, Bool) = {} of String => Bool

    def initialize(@main_thread, @long_animation_frames, @motion_duration_error_ms, @checks)
    end
  end

  class LaneResult
    property value_motion : Hash(String, ValueMotionPageResult) = {} of String => ValueMotionPageResult
    # The raw revert readings, so a crossed gate shows what it measured.
    property value_motion_readings : Hash(String, PageValues::RevertReading) = {} of String => PageValues::RevertReading
  end

  module PageValues
    # One glyph animation of a digit roll, as the page reads it after a step.
    struct RollAnimation
      include JSON::Serializable

      # "enter" for the arriving glyph, "exit" for the leaving one.
      getter role : String = ""
      getter duration_ms : Float64 = 0.0
      # The first keyframe's transform, or "" when it moves nothing.
      getter from_transform : String = ""
      getter to_transform : String = ""
      getter has_opacity : Bool = false
    end

    # The drawn check mark's revert, read while it runs: its length, and
    # how far it has gone 300 ms in (the page seeks the animation there and
    # back).
    struct RevertReading
      include JSON::Serializable

      @[JSON::Field(key: "is_running")]
      getter? running : Bool = false
      getter duration_ms : Float64 = -1.0
      # How far the undraw has gone 300 ms in, from 0 (where it started) to
      # 1 (gone).
      getter travel_at_300 : Float64 = -1.0
    end

    # A transition the page timed from transitionrun to transitionend.
    struct TimedTransition
      include JSON::Serializable

      getter property_name : String = ""
      getter elapsed_ms : Float64 = -1.0
    end
  end

  class Run
    # The roll animations under *selector*, read in the frame after a step.
    private def roll_animations(selector : String) : Array(PageValues::RollAnimation)
      evaluate_as(Array(PageValues::RollAnimation), <<-JS)
        (() => {
          const host = document.querySelector(#{selector.to_json});
          return host.getAnimations({ subtree: true }).filter((a) => a.effect.target.parentElement?.hasAttribute("data-ap-roll-slot")).map((a) => {
            const frames = a.effect.getKeyframes();
            const first = frames[0] || {}, last = frames[frames.length - 1] || {};
            return { role: a.effect.target.hasAttribute("data-ap-roll-leaving") || a.effect.target.parentElement.hasAttribute("data-ap-roll-closing") ? "exit" : "enter",
              duration_ms: Number(a.effect.getTiming().duration), from_transform: first.transform || "", to_transform: last.transform || "",
              has_opacity: "opacity" in first };
          });
        })()
        JS
    end

    private def load_value_motion_page(slug : String, reduced_motion : Bool) : Nil
      @devtools.set_emulated_media([{name: "prefers-reduced-motion", value: reduced_motion ? "reduce" : "no-preference"}])
      @devtools.call("Page.navigate", {url: "#{@base_url}#{VALUE_MOTION_PAGES_PATH}/#{slug}.html"}.to_json)
      200.times do
        break if evaluate_bool("document.readyState === 'complete' && typeof globalThis.APControls === 'object'")
        sleep(50.milliseconds)
      end
      raise "the value motion page #{slug} never loaded ap-controls.js" unless evaluate_bool("typeof globalThis.APControls === 'object'")
      evaluate(<<-JS)
        (() => {
          const lane = globalThis.__valueLane = { loaf: 0, transitions: [] };
          new PerformanceObserver((list) => { lane.loaf += list.getEntries().length; }).observe({ type: "long-animation-frame" });
          const started = new Map();
          document.addEventListener("transitionrun", (e) => {
            if (!e.target.closest("[data-ap-checkbox-box] svg")) return;
            started.set(e.target, e.timeStamp);
          }, true);
          document.addEventListener("transitionend", (e) => {
            if (!started.has(e.target)) return;
            lane.transitions.push({ property_name: e.propertyName, elapsed_ms: e.timeStamp - started.get(e.target) });
            started.delete(e.target);
          }, true);
        })()
        JS
      sleep(300.milliseconds)
    end

    # Taps *selector* and returns the roll animations under *host* in the
    # next frame.
    private def step_and_read(selector : String, host : String) : Array(PageValues::RollAnimation)
      tap(selector)
      sleep(32.milliseconds)
      roll_animations(host)
    end

    private def roll_errors(animations : Array(PageValues::RollAnimation), token : Float64) : Array(Float64)
      animations.map { |animation| (animation.duration_ms - token).abs }
    end

    # The vertical offset of a roll keyframe: "+" from below, "-" from
    # above, "" when it does not move.
    private def roll_side(transform : String) : String
      match = /translate\(([-0-9.]+)em,\s*([-0-9.]+)%\)/.match(transform)
      return "" unless match
      match[2].to_f > 0 ? "below" : "above"
    end

    private def lean(transform : String) : Float64
      match = /translate\(([-0-9.]+)em/.match(transform)
      match ? match[1].to_f : 0.0
    end

    # True when every roll under *selector* shows its real text once its
    # glyphs settle: the open slots spell what screen readers read.
    private def rolls_show_their_text?(selector : String) : Bool
      sleep(700.milliseconds)
      evaluate_bool(<<-JS)
        Array.from(document.querySelectorAll(#{selector.to_json})).every((host) => {
          const line = host.querySelector("[data-ap-roll-line]");
          const shown = Array.from(line.children).filter((slot) => !slot.hasAttribute("data-ap-roll-closing")).map((slot) => slot.lastElementChild ? slot.lastElementChild.textContent : "").join("");
          return shown === host.querySelector("[data-ap-roll-text]").textContent && line.textContent === shown;
        })
        JS
    end

    private def measure_stepper_page : ValueMotionPageResult
      slug = "stepper-roll"
      load_value_motion_page(slug, reduced_motion: false)
      snappy = motion_token("springSnappyDuration")
      checks = {} of String => Bool
      errors = [] of Float64
      plus = %(#stepper-follow [data-ap-step="1"])
      minus = %(#stepper-follow [data-ap-step="-1"])
      scroll_into_view(plus)

      up = step_and_read(plus, "#stepper-follow")
      entering = up.select(&.role.==("enter"))
      errors.concat(roll_errors(up, snappy))
      checks["plus_rolls_9_to_10_in_two_places"] = entering.size == 2
      checks["plus_arrives_from_below"] = entering.all? { |animation| roll_side(animation.from_transform) == "below" }
      checks["plus_leans_in_from_the_plus_side"] = entering.all? { |animation| lean(animation.from_transform) > 0 }
      checks["value_text_is_read_by_screen_readers"] = evaluate_bool(%(document.querySelector("#stepper-follow [data-ap-roll-text]").textContent === "10"))
      sleep(500.milliseconds)

      down = step_and_read(minus, "#stepper-follow")
      errors.concat(roll_errors(down, snappy))
      checks["minus_arrives_from_above"] = down.select(&.role.==("enter")).all? { |animation| roll_side(animation.from_transform) == "above" } && !down.empty?
      checks["minus_leans_in_from_the_minus_side"] = down.select(&.role.==("enter")).all? { |animation| lean(animation.from_transform) < 0 }
      sleep(500.milliseconds)

      held = step_and_read(%(#stepper-down [data-ap-step="1"]), "#stepper-down")
      checks["a_held_roll_goes_down_on_plus"] = !held.empty? && held.select(&.role.==("enter")).all? { |animation| roll_side(animation.from_transform) == "above" }
      checks["two_places_roll_from_9_to_10"] = held.count(&.role.==("enter")) == 2
      sleep(500.milliseconds)

      checks["the_minimum_disables_minus"] = evaluate_bool(<<-JS)
        (() => {
          const stepper = document.querySelector("#stepper-half");
          for (let i = 0; i < 6; i += 1) stepper.querySelector('[data-ap-step="-1"]').click();
          return stepper.querySelector('[data-ap-step="-1"]').disabled && stepper.querySelector("[data-ap-roll-text]").textContent === "0.0";
        })()
        JS

      start_trace
      10.times do
        tap(plus)
        sleep(120.milliseconds)
      end
      10.times do
        tap(minus)
        sleep(120.milliseconds)
      end
      sleep(500.milliseconds)
      cost = stop_trace(refresh_interval_ms)
      long_frames = evaluate_as(Int32, "__valueLane.loaf")
      checks["rapid_steps_show_the_real_value"] = rapid_steps_settle?(plus, minus)

      load_value_motion_page(slug, reduced_motion: true)
      reduced_token = motion_token("durationReducedMotion")
      scroll_into_view(plus)
      reduced = step_and_read(plus, "#stepper-follow")
      checks["reduce_motion_cross_fades_without_moving"] = !reduced.empty? && reduced.all? { |animation| animation.from_transform.empty? && animation.has_opacity && (animation.duration_ms - reduced_token).abs < 0.5 }

      ValueMotionPageResult.new(cost, long_frames, errors.max? || NO_MOTION_MEASURED_MS, checks)
    end

    # Steps up, down, down 60 ms apart from 9 (each change lands while the
    # last one's slots are still closing) and checks the stepper then shows
    # 8 and nothing else.
    private def rapid_steps_settle?(plus : String, minus : String) : Bool
      # 9 to 10, back to 9, then 8: the 8 lands while the 10's leading slot
      # is still closing, which is where a roll can lose a digit.
      [plus, minus, minus].each do |selector|
        tap(selector)
        sleep(60.milliseconds)
      end
      rolls_show_their_text?("#stepper-follow") &&
        evaluate_bool(%(document.querySelector("#stepper-follow [data-ap-roll-text]").textContent === "8"))
    end

    # The revert animation on *input*'s mark, if one is running.
    private def revert_reading(input : String) : PageValues::RevertReading
      evaluate_as(PageValues::RevertReading, <<-JS)
        (() => {
          const path = document.querySelector(#{input.to_json}).parentElement.querySelector("svg path");
          const undraw = path.getAnimations().find((a) => a.id === "ap-checkbox-revert" && a.playState === "running");
          if (!undraw) return { is_running: false };
          const now = undraw.currentTime;
          undraw.currentTime = 300;
          const at300 = parseFloat(getComputedStyle(path).strokeDashoffset);
          undraw.currentTime = now;
          const frames = undraw.effect.getKeyframes();
          const from = parseFloat(frames[0].strokeDashoffset), to = parseFloat(frames[frames.length - 1].strokeDashoffset);
          const travel = to === from ? 1 : (at300 - from) / (to - from);
          return { is_running: true, duration_ms: Number(undraw.effect.getTiming().duration), travel_at_300: travel };
        })()
        JS
    end

    private def timed_transitions : Array(PageValues::TimedTransition)
      evaluate_as(Array(PageValues::TimedTransition), "__valueLane.transitions.splice(0)")
    end

    private def measure_check_mark_page : ValueMotionPageResult
      slug = "51-drawn-check-mark"
      load_value_motion_page(slug, reduced_motion: false)
      base = motion_token("durationBase")
      slow = motion_token("durationSlow")
      interval = @result.frame_interval_ms > 0 ? @result.frame_interval_ms : 1000.0 / 60
      checks = {} of String => Bool
      errors = [] of Float64
      email = "#check-email input"
      scroll_into_view(email)

      start_trace
      tap(email) # clear: the mark undraws
      sleep(450.milliseconds)
      tap(email) # check: the mark draws in
      sleep(450.milliseconds)
      clear_and_draw = timed_transitions.select(&.property_name.==("stroke-dashoffset"))
      checks["clearing_and_checking_draw_the_mark"] = clear_and_draw.size == 2
      clear_and_draw.each { |transition| errors << (transition.elapsed_ms - base).abs }

      share = "#check-share input"
      # Its action fails at 700 ms, after the mark drew in: the mark undraws
      # over the revert window.
      tap(share)
      sleep(760.milliseconds)
      late = revert_reading(share)
      sleep(800.milliseconds)
      cost = stop_trace(refresh_interval_ms)
      checks["a_failure_undraws_the_mark"] = late.running? && evaluate_bool(%(document.querySelector(#{share.to_json}).getAttribute("data-ap-state") === "error" && !document.querySelector(#{share.to_json}).checked))
      errors << (late.duration_ms - slow).abs
      # The spec's "done" rule: less than 90 % of the way at 300 ms, so the
      # person still sees the mark going.
      checks["the_revert_is_still_moving_at_300_ms"] = late.running? && late.travel_at_300 < 0.9

      # The same action failing 40 ms in, while the mark is still drawing
      # in (an offline request): the revert still takes the whole window.
      evaluate(%(document.querySelector(#{share.to_json}).dataset.failAfter = "40"))
      tap(share)
      sleep(100.milliseconds)
      early = revert_reading(share)
      errors << (early.duration_ms - slow).abs
      checks["an_early_failure_still_reverts_over_the_window"] = early.running? && early.travel_at_300 < 0.9
      # The person taps again while that revert plays (its action now slow):
      # the revert stops and the mark draws in from where it is (on
      # spring-smooth over duration-base), rather than finishing the undraw
      # and jumping.
      evaluate(%(document.querySelector(#{share.to_json}).dataset.failAfter = "5000"))
      tap(share)
      sleep(50.milliseconds)
      base_ms = motion_token("durationBase")
      redraw_starts_mid_way = evaluate_bool(<<-JS)
        (() => {
          const input = document.querySelector(#{share.to_json});
          const path = input.parentElement.querySelector("svg path");
          const animations = path.getAnimations();
          const redraw = animations.find((a) => a.id === "ap-checkbox-redraw" && a.playState === "running");
          if (!input.checked || !redraw || animations.some((a) => a.id === "ap-checkbox-revert")) return false;
          const start = parseFloat(redraw.effect.getKeyframes()[0].strokeDashoffset);
          return start > 0.02 && start < 0.98 && Math.abs(redraw.effect.getTiming().duration - #{base_ms}) < 0.5;
        })()
        JS
      sleep(base_ms.milliseconds + 200.milliseconds)
      redraw_ends_clean = evaluate_bool(<<-JS)
        (() => {
          const path = document.querySelector(#{share.to_json}).parentElement.querySelector("svg path");
          return path.getAnimations().length === 0 && path.style.transition === "" &&
            parseFloat(getComputedStyle(path).strokeDashoffset) < 0.001;
        })()
        JS
      checks["tapping_during_a_revert_draws_from_where_the_mark_is"] = redraw_starts_mid_way && redraw_ends_clean
      # A second failure while that redraw plays (an offline retry): the new
      # revert starts from where the redraw reached, with no jump, and the box
      # draws normally again afterward.
      tap(share) # clear the box (no action runs for a clear)
      sleep(base_ms.milliseconds + 100.milliseconds)
      evaluate(%(document.querySelector(#{share.to_json}).dataset.failAfter = "40"))
      tap(share)
      sleep(100.milliseconds)
      evaluate(%(document.querySelector(#{share.to_json}).dataset.failAfter = "60"))
      tap(share) # the re-tap starts a redraw; its action fails 60 ms in
      sleep(100.milliseconds)
      second_revert_from_mid_way = evaluate_bool(<<-JS)
        (() => {
          const input = document.querySelector(#{share.to_json});
          const path = input.parentElement.querySelector("svg path");
          const revert = path.getAnimations().find((a) => a.id === "ap-checkbox-revert" && a.playState === "running");
          if (input.checked || !revert) return false;
          const start = parseFloat(revert.effect.getKeyframes()[0].strokeDashoffset);
          return start > 0.02 && start < 0.98;
        })()
        JS
      sleep(slow.milliseconds + 100.milliseconds)
      ends_clean = evaluate_bool(<<-JS)
        (() => {
          const path = document.querySelector(#{share.to_json}).parentElement.querySelector("svg path");
          return path.getAnimations().length === 0 && path.style.transition === "" &&
            parseFloat(getComputedStyle(path).strokeDashoffset) > 0.999;
        })()
        JS
      checks["a_failure_during_a_redraw_reverts_from_where_the_mark_is"] = second_revert_from_mid_way && ends_clean
      @result.value_motion_readings["late_revert"] = late
      @result.value_motion_readings["early_revert"] = early
      long_frames = evaluate_as(Int32, "__valueLane.loaf")

      load_value_motion_page(slug, reduced_motion: true)
      reduced_token = motion_token("durationReducedMotion")
      scroll_into_view(email)
      tap(email)
      sleep(300.milliseconds)
      reduced = timed_transitions
      # One sample: transitionrun and transitionend each land on a frame
      # boundary, so allow two frames.
      checks["reduce_motion_cross_fades_the_mark"] = reduced.any?(&.property_name.==("opacity")) &&
                                                     reduced.none?(&.property_name.==("stroke-dashoffset")) &&
                                                     reduced.select(&.property_name.==("opacity")).all? { |transition| (transition.elapsed_ms - reduced_token).abs <= interval * 2.05 }

      # Transition events land on frame boundaries: allow one frame.
      error = errors.max? || NO_MOTION_MEASURED_MS
      ValueMotionPageResult.new(cost, long_frames, Math.max(error - interval, 0.0).round(2), checks)
    end

    private def measure_price_page : ValueMotionPageResult
      slug = "09-32-rolling-price"
      load_value_motion_page(slug, reduced_motion: false)
      snappy = motion_token("springSnappyDuration")
      checks = {} of String => Bool
      errors = [] of Float64
      yearly = %([data-period="yearly"])
      monthly = %([data-period="monthly"])
      scroll_into_view(yearly)

      tap(yearly)
      sleep(32.milliseconds)
      starter = roll_animations("#price-starter")
      team = roll_animations("#price-team")
      errors.concat(roll_errors(starter + team, snappy))
      checks["both_starter_digits_roll"] = starter.count(&.role.==("enter")) == 2
      checks["a_lower_price_rolls_down"] = !starter.empty? && starter.select(&.role.==("enter")).all? { |animation| roll_side(animation.from_transform) == "above" }
      checks["team_is_matched_from_the_right"] = team.count(&.role.==("enter")) == 2 && team.count(&.role.==("exit")) == 3
      checks["the_real_price_is_read"] = evaluate_bool(%(document.querySelector("#price-starter [data-ap-roll-text]").textContent === "$36" && document.querySelector("#price-starter [data-ap-roll-line]").getAttribute("aria-hidden") === "true"))
      sleep(600.milliseconds)
      checks["the_rolled_text_is_the_new_price"] = evaluate_bool(%(document.querySelector("#price-team [data-ap-roll-line]").textContent === "$99"))

      tap(monthly)
      sleep(32.milliseconds)
      back = roll_animations("#price-starter")
      checks["a_higher_price_rolls_up"] = !back.empty? && back.select(&.role.==("enter")).all? { |animation| roll_side(animation.from_transform) == "below" }
      sleep(600.milliseconds)

      2.times do
        tap(%([data-count="1"]))
        sleep(80.milliseconds)
      end
      sleep(600.milliseconds)
      checks["the_counter_reaches_2000_with_its_comma"] = evaluate_bool(%(document.querySelector("#counter [data-ap-roll-line]").textContent === "2,000"))

      start_trace
      8.times do
        tap(yearly)
        sleep(150.milliseconds)
        tap(monthly)
        sleep(150.milliseconds)
      end
      sleep(500.milliseconds)
      cost = stop_trace(refresh_interval_ms)
      long_frames = evaluate_as(Int32, "__valueLane.loaf")
      checks["rapid_toggles_show_the_real_prices"] = rolls_show_their_text?("[data-ap-effect=digit-roll]")

      load_value_motion_page(slug, reduced_motion: true)
      reduced_token = motion_token("durationReducedMotion")
      scroll_into_view(yearly)
      tap(yearly)
      sleep(32.milliseconds)
      reduced = roll_animations("#price-starter")
      checks["reduce_motion_cross_fades_without_moving"] = !reduced.empty? && reduced.all? { |animation| animation.from_transform.empty? && (animation.duration_ms - reduced_token).abs < 0.5 }

      ValueMotionPageResult.new(cost, long_frames, errors.max? || NO_MOTION_MEASURED_MS, checks)
    end

    private def measure_value_motion_pages : Nil
      @result.value_motion["stepper-roll"] = measure_stepper_page
      @result.value_motion["51-drawn-check-mark"] = measure_check_mark_page
      @result.value_motion["09-32-rolling-price"] = measure_price_page
    end
  end
end
