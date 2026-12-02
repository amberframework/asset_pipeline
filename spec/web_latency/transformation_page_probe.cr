# The web latency lane's Transformations page (C6c row 79, approved with
# gate): one button closes to a busy pill, pops into a check (or takes the
# error color), and opens back at rest. The lane presses the demo buttons
# with real input events and reads:
#
# - that the button's own box keeps its width while its clip-path closes,
#   and that the closing shape shows mid-flight (a seeked sample sits between
#   the full button and the pill);
# - each transition's duration against its motion token (the shape on
#   spring-snappy, the label out over duration-fast and back over
#   duration-base, the success pop on spring-snappy);
# - the success and error looks (the success or error color, the error
#   message under the button) and the full shape back at rest;
# - main-thread time per frame and long animation frames while it all runs;
# - the Reduce Motion form (nothing longer than the 100 ms fade, no pop).
#
# Required by web_latency_probe.cr; its numbers land in result.json under
# `effects["79-transformations"]`, and thresholds.yml gates them.

module WebLatencyProbe
  TRANSFORMATION_PAGE = "79-transformations"
  # How many succeed-and-rest runs the page makes while traced (each is
  # about 2.8 s: 1.2 s of work, the 1 s success hold and the open).
  TRANSFORMATION_CYCLES = 3

  # C6c row 79: the first-paint times of page 79 (BUILD_PLAN 2.5, web table),
  # in result.json beside the page's other numbers.
  struct EffectPageResult
    # The slowest busy first paint after pointer-up, in ms (-1 unmeasured).
    property busy_first_paint_ms : Float64 = -1.0
    # The slowest success or error first paint after the response arrived,
    # in ms (-1 unmeasured).
    property result_first_paint_ms : Float64 = -1.0
  end

  # Records, for every transformation button on the page, the first frame
  # after busy shows (from pointer-up) and the first frame after success or
  # error shows (from the action response's responseEnd).
  FIRST_PAINT_RECORDER = <<-JS
  (() => {
    const lane = globalThis.__morphLane = { busy: [], result: [] };
    let up = 0;
    for (const el of document.querySelectorAll('[data-ap-effect~="shape-transformation"]')) {
      el.addEventListener("pointerup", (event) => { up = event.timeStamp; });
      el.addEventListener("ap:busy", () => requestAnimationFrame((at) => lane.busy.push(at - up)));
      for (const type of ["success", "error"]) {
        el.addEventListener(`ap:${type}`, () => requestAnimationFrame((at) => {
          const list = performance.getEntriesByType("resource").filter((entry) => entry.name.includes("/actions/"));
          const last = list[list.length - 1];
          if (last) lane.result.push(at - last.responseEnd);
        }));
      }
    }
  })()
  JS

  class Run
    # Waits until *selector* shows *state* (`rest` is no attribute).
    private def wait_for_control_state(selector : String, state : String, timeout : Time::Span = 4.seconds) : Nil
      deadline = Time.instant + timeout
      expected = state == "rest" ? "null" : state.to_json
      until evaluate_bool(%(document.querySelector(#{selector.to_json}).getAttribute("data-ap-state") === #{expected}))
        raise "#{selector} never showed #{state}" if Time.instant > deadline
        sleep(5.milliseconds)
      end
    end

    private def border_box_width(selector : String) : Float64
      evaluate_as(Float64, %(document.querySelector(#{selector.to_json}).getBoundingClientRect().width))
    end

    # Seeks the running clip-path transition on *selector* to 60 ms and to
    # its end, and reports whether the box kept *width* and the 60 ms shape
    # sits between the start and the end (the close shows mid-flight).
    private def closing_keeps_width?(selector : String, width : Float64) : Bool
      evaluate_bool(<<-JS)
        (() => {
          const el = document.querySelector(#{selector.to_json});
          const list = document.getAnimations().filter((a) => a.transitionProperty === "clip-path" && a.effect && a.effect.target === el);
          if (list.length === 0) return false;
          const read = () => getComputedStyle(el).clipPath;
          list.forEach((a) => { a.pause(); a.currentTime = 0; });
          const start = read();
          list.forEach((a) => { a.currentTime = 60; });
          const middle = read();
          const middleWidth = el.getBoundingClientRect().width;
          list.forEach((a) => { a.currentTime = a.effect.getTiming().duration; });
          const end = read();
          list.forEach((a) => a.play());
          return Math.abs(middleWidth - #{width}) < 0.5 && Math.abs(el.offsetWidth - #{width}) < 1 &&
            middle.startsWith("inset(") && middle !== start && middle !== end;
        })()
        JS
    end

    # Whether *selector*'s background is the color *token* resolves to.
    private def shows_token_background?(selector : String, token : String) : Bool
      evaluate_bool(<<-JS)
        (() => {
          const probe = document.createElement("div");
          probe.style.backgroundColor = "var(#{token})";
          document.body.append(probe);
          const want = getComputedStyle(probe).backgroundColor;
          probe.remove();
          return getComputedStyle(document.querySelector(#{selector.to_json})).backgroundColor === want;
        })()
        JS
    end

    # The durations of the running CSS animations named *name* on *selector*.
    private def css_animation_durations(selector : String, name : String) : Array(Float64)
      evaluate_as(Array(Float64), <<-JS)
        document.getAnimations().filter((a) => a.animationName === #{name.to_json} && a.effect && a.effect.target === document.querySelector(#{selector.to_json}))
          .map((a) => Number(a.effect.getTiming().duration))
        JS
    end

    private def measure_transformation_page : Nil
      load_effect_page(TRANSFORMATION_PAGE, reduced_motion: false)
      snappy = motion_token_ms("--ap-motion-spring-snappy-duration")
      fast = motion_token_ms("--ap-motion-duration-fast")
      base = motion_token_ms("--ap-motion-duration-base")
      smooth = motion_token_ms("--ap-motion-spring-smooth-duration")
      evaluate(FIRST_PAINT_RECORDER)
      checks = {} of String => Bool
      errors = [] of Float64
      save = "#morph-save"
      fail_button = "#morph-fail"

      start_trace
      TRANSFORMATION_CYCLES.times do
        width = border_box_width(save)
        tap(save)
        wait_for_control_state(save, "busy")
        sleep(16.milliseconds)
        errors << duration_error(durations_for(save, ["clip-path"]), snappy)
        errors << duration_error(durations_for(save, ["color"]), fast)
        checks["width_holds_while_the_shape_closes"] = checks.fetch("width_holds_while_the_shape_closes", true) && closing_keeps_width?(save, width)
        wait_for_control_state(save, "success")
        sleep(16.milliseconds)
        errors << duration_error(css_animation_durations(save, "ap-shape-transformation-pop"), snappy)
        # The check draws itself in on spring-smooth (the mask's fill sweeps).
        errors << duration_error(durations_for(save, ["background-size"]), smooth)
        sleep(300.milliseconds)
        checks["success_look"] = checks.fetch("success_look", true) && shows_token_background?(save, "--ap-color-success") &&
                                 (border_box_width(save) - width).abs < 0.5
        wait_for_control_state(save, "rest")
        sleep(16.milliseconds)
        errors << duration_error(durations_for(save, ["clip-path"]), snappy)
        errors << duration_error(durations_for(save, ["color"]), base)
        sleep(500.milliseconds)
        checks["rests_on_the_full_shape"] = checks.fetch("rests_on_the_full_shape", true) &&
                                            evaluate_bool(%[getComputedStyle(document.querySelector(#{save.to_json})).clipPath.startsWith("inset(-6px")])
      end
      width = border_box_width(fail_button)
      tap(fail_button)
      wait_for_control_state(fail_button, "error")
      sleep(300.milliseconds)
      message_shows = evaluate_bool(<<-JS)
        (() => { const el = document.querySelector(#{fail_button.to_json});
          return (el.getAttribute("aria-describedby") || "").split(/\\s+/).filter(Boolean)
            .some((id) => (document.getElementById(id)?.textContent || "").includes("Could not publish")); })()
        JS
      checks["error_look_and_message"] = message_shows && shows_token_background?(fail_button, "--ap-color-danger") &&
                                         (border_box_width(fail_button) - width).abs < 0.5
      # Error to rest (the next press): ease-standard over duration-fast for
      # the shape, label and fill, inside the timing table's 200 ms.
      tap(fail_button)
      sleep(16.milliseconds)
      back = durations_for(fail_button, ["clip-path", "color", "background-color"])
      errors << duration_error(back, fast)
      checks["error_returns_within_200_ms"] = !back.empty? && back.all?(&.<=(200.0))
      wait_for_control_state(fail_button, "error")
      sleep(300.milliseconds)
      cost = stop_trace(refresh_interval_ms)
      long_frames = evaluate_as(Int32, "__effectLane.loaf")
      measured = errors.reject(&.<(0))
      checks["every_transition_measured"] = measured.size == errors.size

      # Read before the Reduce Motion pass reloads the page.
      busy_paints = evaluate_as(Array(Float64), "__morphLane.busy")
      result_paints = evaluate_as(Array(Float64), "__morphLane.result")
      reduced_ok = measure_transformation_reduced_motion
      page = EffectPageResult.new(cost, long_frames, [] of String,
        measured.max? || NO_LOOP_MEASURED_MS, reduced_ok, [] of String, checks, -1.0)
      page.busy_first_paint_ms = busy_paints.max? || -1.0
      page.result_first_paint_ms = result_paints.max? || -1.0
      @result.effects[TRANSFORMATION_PAGE] = page
    end

    # Under Reduce Motion: every transition on the button lasts at most the
    # 100 ms fade, and success shows no pop.
    private def measure_transformation_reduced_motion : Bool
      load_effect_page(TRANSFORMATION_PAGE, reduced_motion: true)
      fade = motion_token_ms("--ap-motion-duration-reduced-motion")
      save = "#morph-save"
      tap(save)
      wait_for_control_state(save, "busy")
      sleep(16.milliseconds)
      closing = transitions_on(save)
      busy_ok = !closing.empty? && closing.all? { |transition| transition.duration_ms <= fade + 0.5 }
      wait_for_control_state(save, "success")
      sleep(16.milliseconds)
      no_pop = css_animation_durations(save, "ap-shape-transformation-pop").empty?
      busy_ok && no_pop
    end
  end
end
