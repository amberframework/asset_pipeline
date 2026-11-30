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

    getter main_thread : MainThreadCost = MainThreadCost.new(0, -1.0, -1.0, -1)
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
          const lane = globalThis.__valueLane = { loaf: 0, transitions: [], drawnAt300: [] };
          new PerformanceObserver((list) => { lane.loaf += list.getEntries().length; }).observe({ type: "long-animation-frame" });
          const started = new Map();
          document.addEventListener("transitionrun", (e) => {
            if (!e.target.closest("[data-ap-checkbox-box] svg")) return;
            started.set(e.target, e.timeStamp);
            // A revert: seek its undraw to 300 ms, read how much of the mark
            // is still drawn, and seek back.
            const box = e.target.closest("[data-ap-checkbox-box]").querySelector("input");
            if (e.propertyName !== "stroke-dashoffset" || box.getAttribute("data-ap-state") !== "error") return;
            const undraw = e.target.getAnimations().find((a) => a.transitionProperty === "stroke-dashoffset");
            if (!undraw) return;
            const now = undraw.currentTime;
            undraw.currentTime = 300;
            lane.drawnAt300.push(1 - parseFloat(getComputedStyle(e.target).strokeDashoffset));
            undraw.currentTime = now;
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
      cost = stop_trace
      long_frames = evaluate_as(Int32, "__valueLane.loaf")
      checks["rapid_steps_show_the_real_value"] = rapid_steps_settle?(plus, minus)

      load_value_motion_page(slug, reduced_motion: true)
      reduced_token = motion_token("durationReducedMotion")
      scroll_into_view(plus)
      reduced = step_and_read(plus, "#stepper-follow")
      checks["reduce_motion_cross_fades_without_moving"] = !reduced.empty? && reduced.all? { |animation| animation.from_transform.empty? && animation.has_opacity && (animation.duration_ms - reduced_token).abs < 0.5 }

      ValueMotionPageResult.new(cost, long_frames, errors.max? || NO_MOTION_MEASURED_MS, checks)
    end

    # Steps up, down, down 60 ms apart (each change lands while the last
    # one's slots are still closing, 10 to 9 to 8 included) and checks the
    # stepper then shows its real value.
    private def rapid_steps_settle?(plus : String, minus : String) : Bool
      [plus, minus, minus, plus, plus, minus].each do |selector|
        tap(selector)
        sleep(60.milliseconds)
      end
      rolls_show_their_text?("#stepper-follow")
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

      tap("#check-share input") # its action fails: the mark undraws over the revert window
      sleep(1400.milliseconds)
      cost = stop_trace
      revert = timed_transitions.select(&.property_name.==("stroke-dashoffset"))
      # The spec's "done" rule: less than 90 % of the way at 300 ms, so the
      # person still sees the mark going.
      drawn_at_300 = evaluate_as(Array(Float64), "__valueLane.drawnAt300")
      checks["the_revert_is_still_moving_at_300_ms"] = drawn_at_300.size == 1 && drawn_at_300.all? { |drawn| drawn > 0.1 }
      checks["a_failure_undraws_the_mark"] = revert.size == 2 && evaluate_bool(%(document.querySelector("#check-share input").getAttribute("data-ap-state") === "error" && !document.querySelector("#check-share input").checked))
      if undraw = revert.last?
        checks["the_revert_takes_at_least_300_ms"] = undraw.elapsed_ms >= 300 - interval
        errors << (undraw.elapsed_ms - slow).abs
      else
        checks["the_revert_takes_at_least_300_ms"] = false
      end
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
      cost = stop_trace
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
