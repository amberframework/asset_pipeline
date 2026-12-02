# The web latency lane's expressive slider page (C6c row 62). The slider is
# a value control driven by real pointer input, so the lane presses, drags
# and releases it and reads:
#
# - whether the press narrow shows in the first frame after the
#   pointer-down (the handle already narrower, or its width transition
#   already running);
# - that the handle sits under the pointer at every drag step (one to one,
#   no transition on its place while held);
# - the press narrow on spring-interactive and the release on duration-fast;
# - on the slider whose save fails: after the failure the handle springs
#   back on spring-smooth over duration-slow to its old place, the active
#   track takes the error color and the message shows underneath;
# - main-thread time per frame and long animation frames while it all runs;
# - the Reduce Motion form (no move longer than the 100 ms fade).
#
# Required by web_latency_probe.cr; its numbers land in result.json under
# `effects`, and thresholds.yml gates them, as for the C6b pages.

module WebLatencyProbe
  EXPRESSIVE_SLIDER_PAGE = "62-expressive-slider"
  # How many press, drag and release cycles the page runs while traced.
  EXPRESSIVE_SLIDER_CYCLES = 6

  class Run
    private def measure_expressive_slider_page : Nil
      slug = EXPRESSIVE_SLIDER_PAGE
      load_effect_page(slug, reduced_motion: false)
      interactive = motion_token_ms("--ap-motion-spring-interactive-duration")
      fast = motion_token_ms("--ap-motion-duration-fast")
      slow = motion_token_ms("--ap-motion-duration-slow")
      checks = {} of String => Bool
      errors = [] of Float64
      first_frame = [] of Bool
      handle = "#slider-60 [data-ap-slider-handle]"

      start_trace
      EXPRESSIVE_SLIDER_CYCLES.times do |cycle|
        left, top, width, height = slider_box("#slider-60 [data-ap-slider-style]")
        y = top + height / 2
        start_x = left + width * (cycle.even? ? 0.3 : 0.7)
        first_frame << slider_press_shows_in_first_frame?(handle, start_x, y)
        errors << duration_error(durations_for(handle, ["width"]), interactive)
        follows = true
        {0.2, 0.45, 0.8, 0.55}.each do |fraction|
          x = left + width * fraction
          drag_mouse(x, y)
          follows &&= handle_is_under?(handle, x)
        end
        checks["handle_follows_the_pointer_one_to_one"] = checks.fetch("handle_follows_the_pointer_one_to_one", true) && follows
        sleep(260.milliseconds)
        checks["handle_narrows_to_2px_while_held"] = evaluate_bool(%(getComputedStyle(document.querySelector(#{handle.to_json})).width === "2px"))
        mouse("mouseReleased", left + width * 0.55, y)
        sleep(16.milliseconds)
        errors << duration_error(durations_for(handle, ["width"]), fast)
        sleep(300.milliseconds)
        checks["handle_back_to_4px_after_release"] = evaluate_bool(%(getComputedStyle(document.querySelector(#{handle.to_json})).width === "4px"))
      end
      2.times { errors.concat(measure_slider_revert(slow)) }
      checks.merge!(@slider_revert_checks)
      cost = stop_trace(refresh_interval_ms)
      long_frames = evaluate_as(Int32, "__effectLane.loaf")
      checks["press_shows_in_first_frame"] = !first_frame.empty? && first_frame.all?
      measured = errors.reject(&.<(0))
      checks["every_transition_measured"] = measured.size == errors.size

      reduced_ok = measure_expressive_slider_reduced_motion
      @result.effects[slug] = EffectPageResult.new(cost, long_frames, [] of String,
        measured.max? || NO_LOOP_MEASURED_MS, reduced_ok, [] of String, checks, -1.0)
    end

    @slider_revert_checks = {} of String => Bool

    # Moves the failing slider to 20 % and lets go; its save fails after
    # 600 ms. Returns the revert's duration errors and records its checks.
    private def measure_slider_revert(slow : Float64) : Array(Float64)
      handle = "#slider-failing [data-ap-slider-handle]"
      left, top, width, height = slider_box("#slider-failing [data-ap-slider-style]")
      y = top + height / 2
      old_center = element_center_x(handle)
      mouse("mouseMoved", left + width * 0.2, y)
      mouse("mousePressed", left + width * 0.2, y)
      mouse("mouseReleased", left + width * 0.2, y)
      moved_away = (element_center_x(handle) - old_center).abs > 20
      errors = [] of Float64
      saw_error = false
      150.times do
        if evaluate_bool(%q{document.querySelector("#slider-failing input").getAttribute("data-ap-state") === "error"})
          saw_error = true
          break
        end
        sleep(10.milliseconds)
      end
      errors << duration_error(durations_for(handle, ["left"]), slow)
      mid_flight = element_center_x(handle)
      sleep(500.milliseconds)
      back = (element_center_x(handle) - old_center).abs < 1
      error_color = evaluate_bool(<<-JS)
        (() => { const track = document.querySelector('#slider-failing [data-ap-slider-track="active"]');
          const probe = document.createElement("span"); probe.style.color = "var(--ap-color-danger)"; document.body.append(probe);
          const danger = getComputedStyle(probe).color; probe.remove();
          return getComputedStyle(track).backgroundColor === danger; })()
        JS
      message = evaluate_bool(%((() => { const m = document.querySelector("#slider-failing .ap-control-message"); return !!m && !m.hidden && m.textContent.length > 0; })()))
      @slider_revert_checks["revert_moves_back_to_the_old_value"] = @slider_revert_checks.fetch("revert_moves_back_to_the_old_value", true) && moved_away && saw_error && back
      @slider_revert_checks["revert_is_in_flight_after_the_error"] = @slider_revert_checks.fetch("revert_is_in_flight_after_the_error", true) && (mid_flight - old_center).abs > 1
      @slider_revert_checks["active_track_takes_the_error_color"] = @slider_revert_checks.fetch("active_track_takes_the_error_color", true) && error_color
      @slider_revert_checks["message_shows_under_the_slider"] = @slider_revert_checks.fetch("message_shows_under_the_slider", true) && message
      errors
    end

    # Under Reduce Motion: no move on the slider runs longer than the 100 ms
    # fade (colors keep duration-fast, which is a fade).
    private def measure_expressive_slider_reduced_motion : Bool
      load_effect_page(EXPRESSIVE_SLIDER_PAGE, reduced_motion: true)
      fade = motion_token_ms("--ap-motion-duration-reduced-motion")
      color_fade = motion_token_ms("--ap-motion-duration-fast")
      host = "#slider-steps [data-ap-slider-style]"
      left, top, width, height = slider_box(host)
      y = top + height / 2
      mouse("mouseMoved", left + width * 0.25, y)
      mouse("mousePressed", left + width * 0.25, y)
      sleep(16.milliseconds)
      press_move = transitions_on(host).reject { |transition| transition.property.ends_with?("color") }.max_of?(&.duration_ms) || 0.0
      mouse("mouseReleased", left + width * 0.25, y)
      evaluate(%((() => { const i = document.querySelector("#slider-steps input"); i.focus(); })()))
      @devtools.call("Input.dispatchKeyEvent", {type: "rawKeyDown", key: "ArrowRight", code: "ArrowRight", windowsVirtualKeyCode: 39}.to_json)
      @devtools.call("Input.dispatchKeyEvent", {type: "keyUp", key: "ArrowRight", code: "ArrowRight", windowsVirtualKeyCode: 39}.to_json)
      sleep(16.milliseconds)
      snap_move = transitions_on(host).reject { |transition| transition.property.ends_with?("color") }.max_of?(&.duration_ms) || 0.0
      longest_fade = transitions_on(host).max_of?(&.duration_ms) || 0.0
      press_move <= fade + 0.5 && snap_move <= fade + 0.5 && longest_fade <= color_fade + 0.5 &&
        reduced_motion_revert_cross_fades?(fade)
    end

    # Under Reduce Motion the failing slider's revert does not slide: once the
    # error shows, the handle is back at its old place with no `left`
    # transition, and the rail cross-fades in at most the 100 ms fade.
    private def reduced_motion_revert_cross_fades?(fade : Float64) : Bool
      handle = "#slider-failing [data-ap-slider-handle]"
      left, top, width, height = slider_box("#slider-failing [data-ap-slider-style]")
      y = top + height / 2
      old_center = element_center_x(handle)
      mouse("mouseMoved", left + width * 0.2, y)
      mouse("mousePressed", left + width * 0.2, y)
      mouse("mouseReleased", left + width * 0.2, y)
      saw_error = false
      150.times do
        if evaluate_bool(%q{document.querySelector("#slider-failing input").getAttribute("data-ap-state") === "error"})
          saw_error = true
          break
        end
        sleep(10.milliseconds)
      end
      slid = !durations_for(handle, ["left"]).empty?
      fade_ms = evaluate_as(Float64, <<-JS)
        (() => { const rail = document.querySelector("#slider-failing [data-ap-slider-rail]");
          const list = document.getAnimations().filter((a) => a.animationName === "ap-slider-revert-fade" && a.effect && a.effect.target === rail);
          return list.length === 0 ? 0 : Math.max(...list.map((a) => Number(a.effect.getTiming().duration))); })()
        JS
      back = (element_center_x(handle) - old_center).abs < 1
      saw_error && !slid && back && fade_ms <= fade + 0.5
    end

    # The left, top, width and height of *selector*'s box.
    private def slider_box(selector : String) : Tuple(Float64, Float64, Float64, Float64)
      box = evaluate_as(Array(Float64)?, %((() => { const e = document.querySelector(#{selector.to_json}); if (!e) return null; const r = e.getBoundingClientRect(); return [r.left, r.top, r.width, r.height]; })()))
      raise "no element #{selector}" unless box && box.size == 4
      {box[0], box[1], box[2], box[3]}
    end

    private def element_center_x(selector : String) : Float64
      evaluate_as(Float64, %((() => { const r = document.querySelector(#{selector.to_json}).getBoundingClientRect(); return r.left + r.width / 2; })()))
    end

    # A pointer move with the left button held (a drag step).
    private def drag_mouse(x : Float64, y : Float64) : Nil
      @devtools.call("Input.dispatchMouseEvent", {type: "mouseMoved", x: x, y: y, button: "left", buttons: 1}.to_json)
    end

    # Whether the handle's center is within 1.5 px of *x* in the next frame,
    # with no transition moving it.
    private def handle_is_under?(selector : String, x : Float64) : Bool
      evaluate_bool(<<-JS)
        new Promise((resolve) => requestAnimationFrame(() => {
          const el = document.querySelector(#{selector.to_json});
          const r = el.getBoundingClientRect();
          const moving = document.getAnimations().some((a) => a.transitionProperty === "left" && a.effect && a.effect.target === el && a.playState === "running");
          resolve(Math.abs(r.left + r.width / 2 - #{x}) <= 1.5 && !moving);
        }))
        JS
    end

    # Presses at (*x*, *y*) and reports whether, in the first frame after
    # the input, the handle is narrower or its width transition began.
    private def slider_press_shows_in_first_frame?(selector : String, x : Float64, y : Float64) : Bool
      wait_for_still(selector)
      mouse("mouseMoved", x, y)
      mouse("mousePressed", x, y)
      evaluate_bool(<<-JS)
        new Promise((resolve) => requestAnimationFrame(() => {
          const el = document.querySelector(#{selector.to_json});
          const narrower = parseFloat(getComputedStyle(el).width) < 4;
          const moving = document.getAnimations().some((a) => a.transitionProperty === "width" && a.effect && a.effect.target === el);
          resolve(narrower || moving);
        }))
        JS
    end
  end
end
