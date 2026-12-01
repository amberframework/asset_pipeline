# The web latency lane's control-shape pages (BUILD_PLAN C6b): the split
# button, connected buttons, lit button, expressive switch, gliding indicator
# and press squeeze. These effects are transitions driven by presses and
# selections, not loops, so for each page the lane presses, holds, releases
# and selects with real input events and reads:
#
# - whether the press shows in the first frame after the pointer-down (the
#   pressed look already changed, or a transition toward it already runs);
# - each transition's duration against the motion token for that change
#   (press-in on spring-interactive, release on spring-snappy, and so on);
# - main-thread time per frame and long animation frames while it all runs;
# - the Reduce Motion form (no scale, nothing longer than the 100 ms fade);
# - each page's own end states (the pill under the new selection, the menu
#   fully on screen, the thumb at 24 points).
#
# Required by web_latency_probe.cr; its numbers land in result.json under
# `effects`, and thresholds.yml gates them.

module WebLatencyProbe
  # The C6b pages, measured after the C4 loop pages.
  LIST_OF_CONTROL_SHAPE_PAGES = {
    "16-split-button", "17-connected-buttons", "36-lit-button",
    "47-expressive-switch", "55-gliding-indicator", "56-press-squeeze",
  }

  # How many press-and-release cycles each page runs while traced.
  CONTROL_SHAPE_PRESS_CYCLES = 8

  # One running CSS transition, as `document.getAnimations()` reports it.
  struct PageTransition
    include JSON::Serializable

    getter property : String = ""
    getter duration_ms : Float64 = 0.0
    getter pseudo : String = ""
  end

  class Run
    # The page's running transitions on *selector* (and its pseudo-elements
    # and descendants).
    private def transitions_on(selector : String) : Array(PageTransition)
      evaluate_as(Array(PageTransition), <<-JS)
        (() => {
          const host = document.querySelector(#{selector.to_json});
          return document.getAnimations().filter((a) => a.transitionProperty && a.playState === "running" && a.effect && a.effect.target &&
            (a.effect.target === host || host.contains(a.effect.target))).map((a) => ({
              property: a.transitionProperty, duration_ms: Number(a.effect.getTiming().duration), pseudo: a.effect.pseudoElement || "" }));
        })()
        JS
    end

    # A snapshot of the properties a press may change on *selector*, its
    # `::before` and its first `[data-ap-segment]`/button child.
    private def press_look(selector : String) : String
      evaluate_as(String, <<-JS)
        (() => {
          const el = document.querySelector(#{selector.to_json});
          const keys = ["scale", "translate", "boxShadow", "backgroundColor", "backgroundImage", "borderRadius", "width", "height", "opacity", "color"];
          const read = (style) => keys.map((k) => style[k]).join("|");
          return read(getComputedStyle(el)) + "#" + read(getComputedStyle(el, "::before"));
        })()
        JS
    end

    # Waits until no transition runs on *selector*.
    private def wait_for_still(selector : String) : Nil
      40.times do
        return if transitions_on(selector).empty?
        sleep(25.milliseconds)
      end
    end

    # Presses *selector* down (no release) and reports whether, in the first
    # frame after the input, its look changed or a transition toward the
    # pressed look began.
    private def press_shows_in_first_frame?(selector : String) : Bool
      wait_for_still(selector)
      before = press_look(selector)
      x, y = center_of(selector)
      mouse("mouseMoved", x, y)
      mouse("mousePressed", x, y)
      evaluate_bool(<<-JS)
        new Promise((resolve) => requestAnimationFrame(() => {
          const el = document.querySelector(#{selector.to_json});
          const keys = ["scale", "translate", "boxShadow", "backgroundColor", "backgroundImage", "borderRadius", "width", "height", "opacity", "color"];
          const read = (style) => keys.map((k) => style[k]).join("|");
          const now = read(getComputedStyle(el)) + "#" + read(getComputedStyle(el, "::before"));
          const moving = document.getAnimations().some((a) => a.transitionProperty && a.effect && (a.effect.target === el || el.contains(a.effect.target)));
          resolve(now !== #{before.to_json} || moving);
        }))
        JS
    end

    # Pauses the radius transitions on *selector*, seeks them to 16 ms and to
    # 300 ms, and reports whether the smaller animated corner is between
    # *from_px* and *to_px* at 16 ms (the morph shows) and stays at or above
    # *floor_px* at both samples (no clamped jump to square corners).
    private def radius_morph_visible?(selector : String, from_px : Float64, to_px : Float64, floor_px : Float64) : Bool
      evaluate_bool(<<-JS)
        (() => {
          const el = document.querySelector(#{selector.to_json});
          const list = document.getAnimations().filter((a) => a.transitionProperty && a.effect && a.effect.target === el &&
            a.transitionProperty.endsWith("radius"));
          if (list.length === 0) return false;
          const corner = () => { const s = getComputedStyle(el);
            return Math.min(...["borderTopLeftRadius", "borderTopRightRadius", "borderBottomLeftRadius", "borderBottomRightRadius"]
              .map((k) => parseFloat(s[k]))); };
          list.forEach((a) => { a.pause(); a.currentTime = 16; });
          const early = corner();
          list.forEach((a) => { a.currentTime = 300; });
          const late = corner();
          list.forEach((a) => a.play());
          const low = Math.min(#{from_px}, #{to_px}), high = Math.max(#{from_px}, #{to_px});
          return early > low + 0.25 && early < high - 0.25 && early >= #{floor_px} - 0.25 && late >= #{floor_px} - 0.25;
        })()
        JS
    end

    private def release(selector : String) : Nil
      x, y = center_of(selector)
      mouse("mouseReleased", x, y)
    end

    # The durations of the transitions running on *selector* for *property*
    # (any of a comma-separated list), or an empty list.
    private def durations_for(selector : String, list_of_properties : Array(String)) : Array(Float64)
      transitions_on(selector).select { |transition| list_of_properties.includes?(transition.property) }.map(&.duration_ms)
    end

    # The largest gap between each duration and *expected_ms*; -1 when none ran.
    private def duration_error(list_of_durations : Array(Float64), expected_ms : Float64) : Float64
      list_of_durations.map { |duration| (duration - expected_ms).abs }.max? || -1.0
    end

    private def measure_control_shape_pages : Nil
      LIST_OF_CONTROL_SHAPE_PAGES.each do |slug|
        load_effect_page(slug, reduced_motion: false)
        interactive = motion_token_ms("--ap-motion-spring-interactive-duration")
        snappy = motion_token_ms("--ap-motion-spring-snappy-duration")
        checks = {} of String => Bool
        errors = [] of Float64
        first_frame = [] of Bool

        start_trace
        case slug
        when "56-press-squeeze"
          target = "#squeeze-default"
          CONTROL_SHAPE_PRESS_CYCLES.times do
            first_frame << press_shows_in_first_frame?(target)
            errors << duration_error(durations_for(target, ["scale"]), interactive)
            sleep(260.milliseconds)
            checks["held_at_squeeze_scale"] = evaluate_bool(%(getComputedStyle(document.querySelector("#squeeze-default")).scale === "0.97"))
            release(target)
            sleep(16.milliseconds)
            errors << duration_error(durations_for(target, ["scale"]), snappy)
            sleep(450.milliseconds)
          end
        when "36-lit-button"
          target = "#lit-default"
          CONTROL_SHAPE_PRESS_CYCLES.times do
            first_frame << press_shows_in_first_frame?(target)
            checks["pressed_light_has_no_transition"] = durations_for(target, ["box-shadow"]).empty?
            errors << duration_error(durations_for(target, ["translate"]), interactive)
            sleep(260.milliseconds)
            release(target)
            sleep(16.milliseconds)
            errors << duration_error(durations_for(target, ["box-shadow"]), motion_token_ms("--ap-motion-duration-fast"))
            errors << duration_error(durations_for(target, ["translate"]), snappy)
            sleep(450.milliseconds)
          end
        when "47-expressive-switch"
          target = "#expressive-off input"
          CONTROL_SHAPE_PRESS_CYCLES.times do
            first_frame << press_shows_in_first_frame?(target)
            errors << duration_error(durations_for(target, ["width", "height"]), interactive)
            sleep(260.milliseconds)
            checks["knob_visible_pressed"] = evaluate_bool(<<-JS)
              (() => { const s = getComputedStyle(document.querySelector("#expressive-off input"), "::before");
                return s.width === "28px" && Number(s.opacity) === 1 && s.visibility !== "hidden"; })()
              JS
            release(target)
            sleep(16.milliseconds)
            errors << duration_error(durations_for(target, ["left"]), snappy)
            sleep(450.milliseconds)
          end
          checks["thumb_rests_at_24_when_on"] = evaluate_bool(%((() => { const i = document.querySelector("#expressive-off input"); return i.checked === (getComputedStyle(i, "::before").width === "24px"); })()))
        when "17-connected-buttons"
          CONTROL_SHAPE_PRESS_CYCLES.times do |cycle|
            target = "#connected-range [data-ap-segment]:nth-of-type(#{cycle.even? ? 3 : 1})"
            first_frame << press_shows_in_first_frame?(target)
            errors << duration_error(durations_for(target, ["border-top-right-radius", "border-top-left-radius"]), interactive)
            sleep(200.milliseconds)
            release(target)
            sleep(16.milliseconds)
            errors << duration_error(durations_for(target, ["border-top-right-radius", "border-top-left-radius"]), snappy)
            checks["selection_morph_shows_mid_flight"] = checks.fetch("selection_morph_shows_mid_flight", true) && radius_morph_visible?(target, 4.0, 22.0, 4.0)
            sleep(450.milliseconds)
          end
          checks["selected_segment_is_a_pill"] = evaluate_bool(<<-JS)
            (() => { const l = document.querySelector("#connected-range [data-ap-segment]:has(:checked)");
              const r = getComputedStyle(l); return parseFloat(r.borderTopLeftRadius) >= l.offsetHeight / 2 && parseFloat(r.borderTopRightRadius) >= l.offsetHeight / 2; })()
            JS
        when "55-gliding-indicator"
          CONTROL_SHAPE_PRESS_CYCLES.times do |cycle|
            target = "#gliding-billing [data-ap-segment]:nth-of-type(#{cycle.even? ? 3 : 2})"
            first_frame << press_shows_in_first_frame?(target)
            release(target)
            sleep(16.milliseconds)
            errors << duration_error(durations_for("#gliding-billing [data-ap-segment-indicator]", ["left", "right"]), snappy)
            sleep(500.milliseconds)
            checks["pill_sits_under_the_selection"] = evaluate_bool(<<-JS)
              (() => { const box = document.querySelector("#gliding-billing [data-ap-segment-indicator]").getBoundingClientRect();
                const sel = document.querySelector("#gliding-billing [data-ap-segment]:has(:checked)").getBoundingClientRect();
                return Math.abs(box.left - sel.left) < 1 && Math.abs(box.right - sel.right) < 1; })()
              JS
          end
        when "16-split-button"
          primary = "#split-save [data-ap-split-part=\"primary\"]"
          opener = "#split-save [data-ap-split-part=\"menu\"]"
          CONTROL_SHAPE_PRESS_CYCLES.times do
            first_frame << press_shows_in_first_frame?(primary)
            errors << duration_error(durations_for(primary, ["border-top-right-radius"]), interactive)
            release(primary)
            sleep(450.milliseconds)
            tap(opener)
            sleep(16.milliseconds)
            errors << duration_error(durations_for("#split-save [data-ap-chevron]", ["rotate"]), snappy)
            checks["menu_half_morph_shows_mid_flight"] = radius_morph_visible?(opener, 4.0, 22.0, 4.0)
            sleep(450.milliseconds)
            checks["menu_opens_fully_on_screen_under_the_pill"] = evaluate_bool(<<-JS)
              (() => { const menu = document.querySelector("#split-save-menu"); if (!menu.matches(":popover-open")) return false;
                const m = menu.getBoundingClientRect(); const pill = document.querySelector("#split-save [data-ap-split]").getBoundingClientRect();
                return m.left >= 0 && m.top >= 0 && m.right <= innerWidth && m.bottom <= innerHeight && Math.abs(m.left - pill.left) < 1 && m.top >= pill.bottom; })()
              JS
            checks["menu_half_is_a_circle_and_chevron_turned"] = evaluate_bool(<<-JS)
              (() => { const half = document.querySelector(#{opener.to_json}); const r = getComputedStyle(half);
                return parseFloat(r.borderTopLeftRadius) >= half.offsetHeight / 2 && getComputedStyle(document.querySelector("#split-save [data-ap-chevron]")).rotate === "225deg"; })()
              JS
            evaluate(%(document.querySelector("#split-save-menu").hidePopover()))
            sleep(450.milliseconds)
          end
        end
        cost = stop_trace(refresh_interval_ms)
        long_frames = evaluate_as(Int32, "__effectLane.loaf")
        checks["press_shows_in_first_frame"] = !first_frame.empty? && first_frame.all?
        measured = errors.reject(&.<(0))
        checks["every_transition_measured"] = measured.size == errors.size

        reduced_ok = measure_control_shape_reduced_motion(slug)
        @result.effects[slug] = EffectPageResult.new(cost, long_frames, [] of String,
          measured.max? || NO_LOOP_MEASURED_MS, reduced_ok, [] of String, checks, -1.0)
      end
    end

    # Under Reduce Motion: the squeeze dims instead of scaling, the lit
    # button does not sink, and no transition on the page runs longer than
    # the 100 ms fade (colors keep duration-fast, which is a fade). Chrome
    # reports each longhand, so every `*-color` property counts as a fade.
    private def measure_control_shape_reduced_motion(slug : String) : Bool
      load_effect_page(slug, reduced_motion: true)
      fade = motion_token_ms("--ap-motion-duration-reduced-motion")
      color_fade = motion_token_ms("--ap-motion-duration-fast")
      target = case slug
               when "56-press-squeeze"     then "#squeeze-default"
               when "36-lit-button"        then "#lit-default"
               when "47-expressive-switch" then "#expressive-off input"
               when "17-connected-buttons" then "#connected-range [data-ap-segment]:nth-of-type(3)"
               when "55-gliding-indicator" then "#gliding-billing [data-ap-segment]:nth-of-type(3)"
               else                             "#split-save [data-ap-split-part=\"primary\"]"
               end
      x, y = center_of(target)
      mouse("mouseMoved", x, y)
      mouse("mousePressed", x, y)
      sleep(150.milliseconds)
      held_ok = case slug
                when "56-press-squeeze"
                  evaluate_bool(%((() => { const s = getComputedStyle(document.querySelector("#squeeze-default")); return s.scale === "none" && Math.abs(Number(s.opacity) - 0.85) < 0.01; })()))
                when "36-lit-button"
                  evaluate_bool(%(getComputedStyle(document.querySelector("#lit-default")).translate === "none"))
                else
                  true
                end
      mouse("mouseReleased", x, y)
      sleep(16.milliseconds)
      host = slug.in?("17-connected-buttons", "55-gliding-indicator") ? target.split(" ").first : target
      longest_move = transitions_on(host).reject { |transition| transition.property.ends_with?("color") || transition.property.in?("box-shadow", "opacity") }.max_of?(&.duration_ms) || 0.0
      longest_fade = transitions_on(host).max_of?(&.duration_ms) || 0.0
      held_ok && longest_move <= fade + 0.5 && longest_fade <= color_fade + 0.5
    end

    # A motion token's value in milliseconds, read from the page's CSS.
    private def motion_token_ms(property : String) : Float64
      evaluate_as(Float64, %(parseFloat(getComputedStyle(document.documentElement).getPropertyValue(#{property.to_json}))))
    end
  end
end
