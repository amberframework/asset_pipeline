# The web latency lane's floating label field page (BUILD_PLAN C6c, survey
# row 11). The field's motion is transitions driven by the focus, so the
# lane clicks into the empty field and away from it with real input events
# and reads:
#
# - that the focus floats the label (translate and scale 0.75) and grows the
#   underline to full width, and that leaving puts both back;
# - each transition's duration against its motion token (focus in on
#   duration-fast, focus out on duration-instant);
# - main-thread time per frame and long animation frames while it runs;
# - the other states on the page (the filled label stays up, the error
#   colors, the disabled opacity);
# - the Reduce Motion form (no slide or scale; the label and the underline
#   fade in over the 100 ms cross-fade).
#
# Required by web_latency_probe.cr; its numbers land in result.json under
# `effects`, and thresholds.yml gates them.

module WebLatencyProbe
  FLOATING_LABEL_FIELD_PAGE = "11-floating-label-field"

  # How many focus-in and focus-out cycles the page runs while traced.
  FLOATING_LABEL_FOCUS_CYCLES = 8

  class Run
    # The empty demo field's input and its field box.
    private FLOATING_INPUT = "#floating-empty-input"
    private FLOATING_BOX   = "#floating-empty [data-ap-field-box]"

    # Whether the empty field's label is floated (true) or resting (false),
    # with the underline at full width (true) or at zero (false).
    private def floating_label_shows?(floated : Bool) : Bool
      evaluate_bool(<<-JS)
        (() => {
          const box = document.querySelector(#{FLOATING_BOX.to_json});
          const label = getComputedStyle(box.querySelector("label"));
          const line = getComputedStyle(box, "::after");
          const up = label.scale === "0.75" && label.translate === "0px -11px";
          const rest = label.scale === "none" && label.translate === "none";
          const grown = parseFloat(line.scale) === 1 && Number(line.opacity) === 1;
          const hidden = parseFloat(line.scale) === 0 || Number(line.opacity) === 0;
          return #{floated} ? (up && grown) : (rest && hidden);
        })()
        JS
    end

    private def measure_floating_label_field_page : Nil
      slug = FLOATING_LABEL_FIELD_PAGE
      load_effect_page(slug, reduced_motion: false)
      fast = motion_token_ms("--ap-motion-duration-fast")
      instant = motion_token_ms("--ap-motion-duration-instant")
      checks = {
        "label_floats_and_underline_grows_on_focus"   => true,
        "label_returns_and_underline_shrinks_on_blur" => true,
      }
      errors = [] of Float64

      start_trace
      FLOATING_LABEL_FOCUS_CYCLES.times do
        tap(FLOATING_INPUT)
        sleep(16.milliseconds)
        errors << duration_error(durations_for(FLOATING_BOX, ["translate", "scale"]), fast)
        sleep(250.milliseconds)
        checks["label_floats_and_underline_grows_on_focus"] &&= floating_label_shows?(true)
        tap("h1")
        sleep(16.milliseconds)
        errors << duration_error(durations_for(FLOATING_BOX, ["translate", "scale"]), instant)
        sleep(250.milliseconds)
        checks["label_returns_and_underline_shrinks_on_blur"] &&= floating_label_shows?(false)
      end
      cost = stop_trace(refresh_interval_ms)
      long_frames = evaluate_as(Int32, "__effectLane.loaf")

      checks["filled_label_stays_up_unfocused"] = evaluate_bool(<<-JS)
        (() => { const s = getComputedStyle(document.querySelector("#floating-filled label"));
          return s.scale === "0.75" && document.activeElement !== document.querySelector("#floating-filled-input"); })()
        JS
      checks["error_takes_the_error_color_with_its_message"] = evaluate_bool(<<-JS)
        (() => {
          const danger = (() => { const probe = document.createElement("span"); probe.style.color = "var(--ap-color-danger)";
            document.body.append(probe); const c = getComputedStyle(probe).color; probe.remove(); return c; })();
          const box = document.querySelector("#floating-error [data-ap-field-box]");
          const input = document.querySelector("#floating-error-input");
          const message = document.getElementById(input.getAttribute("aria-describedby"));
          return getComputedStyle(box.querySelector("label")).color === danger && getComputedStyle(box, "::after").backgroundColor === danger &&
            parseFloat(getComputedStyle(box, "::after").scale) === 1 && message && !message.hidden && input.value === "ada@";
        })()
        JS
      checks["disabled_at_half_opacity"] = evaluate_bool(%(Number(getComputedStyle(document.querySelector("#floating-disabled")).opacity) === 0.5))

      measured = errors.reject(&.<(0))
      checks["every_transition_measured"] = measured.size == errors.size
      reduced_ok = measure_floating_label_reduced_motion
      @result.effects[slug] = EffectPageResult.new(cost, long_frames, [] of String,
        measured.max? || NO_LOOP_MEASURED_MS, reduced_ok, [] of String, checks, -1.0)
    end

    # Under Reduce Motion the focus starts no translate or scale transition;
    # the label fades in (its 100 ms animation) and the underline's opacity
    # fades over the 100 ms cross-fade; both reach their end states.
    private def measure_floating_label_reduced_motion : Bool
      load_effect_page(FLOATING_LABEL_FIELD_PAGE, reduced_motion: true)
      fade = motion_token_ms("--ap-motion-duration-reduced-motion")
      color_fade = motion_token_ms("--ap-motion-duration-fast")
      tap(FLOATING_INPUT)
      sleep(16.milliseconds)
      list_of_transitions = transitions_on(FLOATING_BOX)
      no_move = list_of_transitions.none? { |transition| transition.property.in?("translate", "scale") }
      fades_ok = list_of_transitions.all? do |transition|
        limit = transition.property.ends_with?("color") ? color_fade : fade
        transition.duration_ms <= limit + 0.5
      end
      label_fades = evaluate_bool(<<-JS)
        document.getAnimations().some((a) => a.animationName === "ap-floating-label-up" &&
          Number(a.effect.getTiming().duration) <= #{fade} + 0.5 && document.querySelector(#{FLOATING_BOX.to_json}).contains(a.effect.target))
        JS
      sleep(250.milliseconds)
      no_move && fades_ok && label_fades && floating_label_shows?(true)
    end
  end
end
