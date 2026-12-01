# The web latency lane's effect pages (BUILD_PLAN C4 onward): for each page
# under docs/web-design-system/catalog/effects/, the per-frame main-thread
# cost while its effects run, long animation frames, each loop's duration
# against its motion token, the Reduce Motion form, and, on the shimmer page,
# a busy-trigger loop that runs only while busy and at least hold-busy-min.
# Required by web_latency_probe.cr; its numbers land in result.json under
# `effects`, and thresholds.yml gates them.

module WebLatencyProbe
  EFFECT_PAGES_PATH = "/docs/web-design-system/catalog/effects"

  # The pages the lane measures, and the CSS animation of each loop on them
  # that must stop under Reduce Motion (the dot ring keeps turning).
  LIST_OF_EFFECT_PAGES = {
    "05-scrolling-marquee"    => {"ap-marquee-scroll"},
    "18-skeleton-shimmer"     => {"ap-sweeping-shimmer"},
    "30-pulsating-dot"        => {"ap-pulse-ring"},
    "49-stagger-and-dot-ring" => {"ap-staggered-entrance"},
    "66-thinking-bar"         => {"ap-flowing-gradient", "ap-sweeping-shimmer"},
  }

  # The loops each page must be running (not under Reduce Motion), so a
  # page whose animation was removed fails rather than measuring nothing.
  LIST_OF_RUNNING_LOOPS = {
    "05-scrolling-marquee"    => {"ap-marquee-scroll"},
    "18-skeleton-shimmer"     => {"ap-sweeping-shimmer"},
    "30-pulsating-dot"        => {"ap-pulse-ring"},
    "49-stagger-and-dot-ring" => {"ap-dot-ring"},
    "66-thinking-bar"         => {"ap-flowing-gradient"},
  }

  # The motion-duration error a page reports when no loop with a known
  # length ran: above every gate, so it fails.
  NO_LOOP_MEASURED_MS = 1_000_000.0

  # How long the main thread is traced while a page's effects run.
  EFFECT_TRACE_WINDOW = 3.seconds

  # One running CSS animation, as `document.getAnimations()` reports it.
  struct PageAnimation
    include JSON::Serializable

    getter name : String = ""
    getter duration_ms : Float64 = 0.0
    getter delay_ms : Float64 = 0.0
    # The duration its motion token (and, for the marquee, the strip's width)
    # calls for; -1 when the page does not know it.
    getter expected_ms : Float64 = -1.0
    getter target_id : String = ""
    getter child_index : Int32 = -1
  end

  # What the lane measured on one effect page.
  struct EffectPageResult
    include JSON::Serializable

    getter main_thread : MainThreadCost = MainThreadCost.unmeasured
    getter long_animation_frames : Int32 = -1
    getter list_of_animation_names : Array(String) = [] of String
    # Largest gap between a loop's duration and its token.
    getter motion_duration_error_ms : Float64 = -1.0
    # Under Reduce Motion: no loop that should stop still runs.
    getter reduced_motion_loops_stopped : Bool = false
    getter list_of_reduced_motion_animations : Array(String) = [] of String
    # Page-specific checks (each must be true).
    getter checks : Hash(String, Bool) = {} of String => Bool
    getter busy_loop_hold_ms : Float64 = -1.0

    def initialize(@main_thread, @long_animation_frames, @list_of_animation_names, @motion_duration_error_ms,
                   @reduced_motion_loops_stopped, @list_of_reduced_motion_animations, @checks, @busy_loop_hold_ms)
    end
  end

  class LaneResult
    property effects : Hash(String, EffectPageResult) = {} of String => EffectPageResult
  end

  class Run
    # Every running `ap-*` CSS animation on the page, with the duration its
    # token calls for.
    LIST_ANIMATIONS = <<-JS
      (() => {
        const m = APControls.motion();
        const tokens = { "ap-sweeping-shimmer": m.loopShimmer, "ap-flowing-gradient": m.loopFlow, "ap-pulse-ring": m.loopPulse,
          "ap-dot-ring": m.loopSpin, "ap-staggered-entrance": m.durationBase, "ap-staggered-fade": m.durationReducedMotion };
        return document.getAnimations().filter((a) => a.animationName && a.animationName.startsWith("ap-") && a.playState === "running").map((a) => {
          const el = a.effect.target;
          const timing = a.effect.getTiming();
          let expected = tokens[a.animationName] ?? -1;
          if (a.animationName === "ap-marquee-scroll") expected = (el.scrollWidth / 2) / 100 * m.marqueePace;
          const host = el.closest("[id]");
          return { name: a.animationName, duration_ms: Number(timing.duration), delay_ms: Number(timing.delay),
            expected_ms: expected, target_id: host ? host.id : "", child_index: el.parentElement ? Array.from(el.parentElement.children).indexOf(el) : -1 };
        });
      })()
      JS

    private def load_effect_page(slug : String, reduced_motion : Bool) : Nil
      @devtools.set_emulated_media([{name: "prefers-reduced-motion", value: reduced_motion ? "reduce" : "no-preference"}])
      @devtools.call("Page.navigate", {url: "#{@base_url}#{EFFECT_PAGES_PATH}/#{slug}.html"}.to_json)
      200.times do
        break if evaluate_bool("document.readyState === 'complete' && typeof globalThis.APControls === 'object'")
        sleep(50.milliseconds)
      end
      raise "the effect page #{slug} never loaded ap-controls.js" unless evaluate_bool("typeof globalThis.APControls === 'object'")
      evaluate(<<-JS)
        (() => {
          const lane = globalThis.__effectLane = { loaf: 0, apEvents: [] };
          new PerformanceObserver((list) => { lane.loaf += list.getEntries().length; }).observe({ type: "long-animation-frame" });
          for (const type of ["pending", "busy", "success", "error", "rest"]) {
            document.addEventListener(`ap:${type}`, (event) => {
              // detail.at is the moment ap-controls.js changed the state, not
              // the frame the check below lands on.
              const id = event.target.id;
              requestAnimationFrame(() => {
                const running = document.getAnimations().filter((a) => a.animationName === "ap-sweeping-shimmer" && a.effect.target === event.target).length;
                lane.apEvents.push({ type, id, at: event.detail?.at ?? event.timeStamp, shimmer_running: running });
              });
            });
          }
        })()
        JS
      sleep(400.milliseconds)
    end

    private def page_animations : Array(PageAnimation)
      evaluate_as(Array(PageAnimation), LIST_ANIMATIONS)
    end

    private def measure_effect_pages : Nil
      LIST_OF_EFFECT_PAGES.each do |slug, list_of_stopping_loops|
        load_effect_page(slug, reduced_motion: false)
        checks = {} of String => Bool
        busy_hold = -1.0
        if slug == "49-stagger-and-dot-ring"
          evaluate(%(document.querySelector('[data-replay="staggered-list"]').click()))
          sleep(16.milliseconds)
          checks["stagger_step_matches_token"] = stagger_steps_match_token?
        end
        start_trace
        sleep(EFFECT_TRACE_WINDOW)
        cost = stop_trace(refresh_interval_ms)
        animations = page_animations
        long_frames = evaluate_as(Int32, "__effectLane.loaf")
        errors = animations.select { |animation| animation.expected_ms >= 0 }.map { |animation| (animation.duration_ms - animation.expected_ms).abs }
        if slug == "18-skeleton-shimmer"
          busy_hold, busy_checks = measure_busy_loop("shimmer-busy-button")
          checks.merge!(busy_checks)
        end
        if slug == "49-stagger-and-dot-ring"
          checks["dot_rings_turn"] = animations.count(&.name.==("ap-dot-ring")) == 8 + 8 + 12
        end
        running_names = animations.map(&.name)
        LIST_OF_RUNNING_LOOPS[slug].each { |name| checks["#{name}_runs"] = running_names.includes?(name) }
        if slug == "05-scrolling-marquee"
          checks["marquee_strip_moves"] = marquee_strip_moves?
        end
        if slug == "30-pulsating-dot"
          checks["pulse_ring_shows_past_the_dot"] = pulse_ring_shows_past_host?
        end

        load_effect_page(slug, reduced_motion: true)
        if slug == "49-stagger-and-dot-ring"
          evaluate(%(document.querySelector('[data-replay="staggered-list"]').click()))
          sleep(16.milliseconds)
        end
        reduced = page_animations
        reduced_names = reduced.map(&.name).uniq
        stopped = list_of_stopping_loops.none? { |name| reduced_names.includes?(name) }
        if slug == "49-stagger-and-dot-ring"
          checks["spinner_turns_under_reduce_motion"] = reduced.count(&.name.==("ap-dot-ring")) == 8 + 8 + 12
          fades = reduced.select(&.name.==("ap-staggered-fade"))
          checks["entrance_is_one_cross_fade_under_reduce_motion"] = fades.size == 5 && fades.all? { |fade| fade.delay_ms == 0.0 && (fade.duration_ms - fade.expected_ms).abs < 0.5 }
        end

        @result.effects[slug] = EffectPageResult.new(cost, long_frames, animations.map(&.name).uniq.sort,
          errors.max? || NO_LOOP_MEASURED_MS, stopped, reduced_names.sort, checks, busy_hold)
      end
    end

    # Over one pulse loop, the first pulse ring on the page grows past its
    # dot while still visible, and no ancestor clips the ring at full size.
    private def pulse_ring_shows_past_host? : Bool
      unclipped = evaluate_bool(<<-JS)
        (() => {
          // The ring at full size: the dot scaled by --ap-pulse-scale about its center.
          const dot = document.querySelector('[data-ap-effect~="pulse-ring"]');
          const box = dot.getBoundingClientRect();
          const scale = parseFloat(getComputedStyle(dot).getPropertyValue("--ap-pulse-scale")) || 2.4;
          const halfWidth = box.width * scale / 2, halfHeight = box.height * scale / 2;
          const centerX = box.left + box.width / 2, centerY = box.top + box.height / 2;
          const ring = { left: centerX - halfWidth, right: centerX + halfWidth, top: centerY - halfHeight, bottom: centerY + halfHeight };
          for (let el = dot; el && el !== document.documentElement; el = el.parentElement) {
            const style = getComputedStyle(el);
            if (style.maskImage !== "none") return false;
            if (el !== dot && style.overflow !== "visible") {
              const clip = el.getBoundingClientRect();
              if (ring.left < clip.left || ring.right > clip.right || ring.top < clip.top || ring.bottom > clip.bottom) return false;
            } else if (el === dot && style.overflow !== "visible") {
              return false;
            }
          }
          return true;
        })()
        JS
      grew = false
      12.times do
        grew ||= evaluate_bool(<<-JS)
          (() => {
            const ring = getComputedStyle(document.querySelector('[data-ap-effect~="pulse-ring"]'), "::before");
            return ring.transform !== "none" && new DOMMatrix(ring.transform).a > 1.2 && Number(ring.opacity) > 0.05;
          })()
          JS
        sleep(150.milliseconds)
      end
      unclipped && grew
    end

    # The first marquee strip on the page has moved between two frames.
    private def marquee_strip_moves? : Bool
      first = evaluate_as(Float64, %(new DOMMatrix(getComputedStyle(document.querySelector('.ap-marquee__track')).transform).m41))
      sleep(200.milliseconds)
      second = evaluate_as(Float64, %(new DOMMatrix(getComputedStyle(document.querySelector('.ap-marquee__track')).transform).m41))
      (second - first).abs > 1.0
    end

    # The staggered list's children start one stagger-step apart.
    private def stagger_steps_match_token? : Bool
      step = motion_token("staggerStep")
      entering = page_animations.select { |animation| animation.name == "ap-staggered-entrance" && animation.target_id == "staggered-list" }
      return false unless entering.size == 5
      entering.all? { |animation| (animation.delay_ms - animation.child_index * step).abs < 0.5 }
    end

    # Taps a control whose shimmer runs only while busy (the work takes
    # 200 ms: past the 80 ms busy delay, under the 300 ms hold) and reads,
    # from the `ap:*` events and the running animations, how long busy held and whether the shimmer ran only while busy.
    private def measure_busy_loop(element_id : String) : Tuple(Float64, Hash(String, Bool))
      selector = "##{element_id}"
      before = evaluate_as(Int32, %(document.getAnimations().filter((a) => a.animationName === "ap-sweeping-shimmer" && a.effect.target.id === #{element_id.to_json}).length))
      scroll_into_view(selector)
      evaluate("__effectLane.apEvents.length = 0")
      tap(selector)
      wait_for_rest(selector)
      sleep(100.milliseconds)
      events = evaluate_as(Array(PageValues::BusyLoopEvent), %(__effectLane.apEvents.filter((e) => e.id === #{element_id.to_json})))
      busy = events.find(&.type.==("busy"))
      result = events.find(&.type.==("success"))
      after = evaluate_as(Int32, %(document.getAnimations().filter((a) => a.animationName === "ap-sweeping-shimmer" && a.effect.target.id === #{element_id.to_json}).length))
      hold = busy && result ? result.at - busy.at : -1.0
      checks = {
        "busy_loop_still_at_rest"   => before == 0,
        "busy_loop_runs_while_busy" => !busy.nil? && busy.shimmer_running > 0,
        "busy_loop_stops_after"     => after == 0 && !result.nil? && result.shimmer_running == 0,
      }
      {hold.round(1), checks}
    end
  end

  module PageValues
    # An `ap:*` event on the effect page, with how many shimmer animations
    # ran on its control in the next frame.
    struct BusyLoopEvent
      include JSON::Serializable

      getter type : String = ""
      getter id : String = ""
      getter at : Float64 = 0.0
      getter shimmer_running : Int32 = 0
    end
  end
end
