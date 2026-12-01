# The C6a web probe: drives the disclosure, overlay and toast catalog pages
# (docs/web-design-system/catalog/effects/, scripts/overlays_catalog.cr) in
# the pinned headless Chrome over the repo's CDP harness and writes what it
# measured as JSON. spec/web_latency/run_web_latency_lane.rb runs it after
# the lifecycle probe and compares its output with
# spec/web_latency/overlay_thresholds.yml.
#
#   crystal-alpha run spec/web_latency/overlay_pages_probe.cr -- \
#     --chrome PATH --out build/web-latency/overlays.json
#
# What it checks (BUILD_PLAN 2.5 and C6a):
# - every menu, popover and tooltip lies fully inside the window when its
#   trigger sits at each corner, at a desktop and a phone-sized window, with
#   CSS anchor positioning and again with the ap-overlays.js fallback;
# - each motion runs its token's length (accordion height and chevron on
#   spring-smooth, toast exit on duration-fast, menu enter on spring-snappy
#   plus the item stagger);
# - the accordion keeps one section open; the toast's countdown, pause on
#   hover and close; the share button's states;
# - hover and press change the look in the next frame;
# - main-thread time per refresh interval while things move (Chrome
#   trace), stretches of work longer than one measured refresh interval,
#   long animation frames, and INP;
# - the Reduce Motion forms.

require "http/server"
require "option_parser"
require "file_utils"
require "../../scripts/cdp_probes/devtools"
require "./web_frame_gate"

module OverlayPagesProbe
  REPO_ROOT    = File.expand_path("../..", __DIR__)
  PAGES_PREFIX = "/docs/web-design-system/catalog/effects/"

  LIST_OF_SERVED_PREFIXES = ["/docs/web-design-system/catalog/", "/public/js/", "/public/css/", "/src/ui/design_tokens/dist/"]
  CONTENT_TYPES           = {".html" => "text/html; charset=utf-8", ".js" => "text/javascript; charset=utf-8", ".css" => "text/css; charset=utf-8"}

  # The window sizes the placement check runs at: a desktop window and a
  # phone-sized one, where an overlay has the least room.
  LIST_OF_VIEWPORTS = [{1280, 900}, {390, 700}]

  # Runs before any page script when the anchor fallback is forced.
  # Runs before the parser creates <html>, so it waits for the root element
  # and marks it before any page script runs.
  FORCE_FALLBACK_SCRIPT = <<-JS
    (() => {
      const mark = () => {
        if (!document.documentElement) return false;
        document.documentElement.setAttribute("data-ap-anchor-fallback", "");
        return true;
      };
      if (mark()) return;
      const watcher = new MutationObserver(() => { if (mark()) watcher.disconnect(); });
      watcher.observe(document, { childList: true });
    })()
    JS

  # The page helpers the probe calls. Each returns plain JSON.
  HELPER_SCRIPT = <<-JS
    (() => {
      if (window.__c6a) return true;
      const nextFrame = () => new Promise((resolve) => requestAnimationFrame(() => resolve()));
      const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
      const eventEntries = [];
      const loaf = [];
      try {
        new PerformanceObserver((list) => { for (const e of list.getEntries()) eventEntries.push({ name: e.name, duration: e.duration, interactionId: e.interactionId || 0 }); })
          .observe({ type: "event", durationThreshold: 16, buffered: true });
      } catch (_) {}
      try {
        new PerformanceObserver((list) => { for (const e of list.getEntries()) loaf.push(e.duration); })
          .observe({ type: "long-animation-frame", buffered: true });
      } catch (_) {}

      // Times one transition from transitionstart to transitionend.
      function timeTransition(target, property, pseudo, trigger, timeoutMs = 4000) {
        return new Promise((resolve) => {
          let start = null;
          const matches = (e) => e.target === target && e.propertyName === property && (pseudo === null || e.pseudoElement === pseudo);
          const onStart = (e) => { if (matches(e) && start === null) start = e.elapsedTime === 0 ? performance.now() : null; };
          const onEnd = (e) => {
            if (!matches(e) || start === null) return;
            cleanup();
            resolve(performance.now() - start);
          };
          const cleanup = () => { target.removeEventListener("transitionstart", onStart); target.removeEventListener("transitionend", onEnd); clearTimeout(timer); };
          const timer = setTimeout(() => { cleanup(); resolve(-1); }, timeoutMs);
          target.addEventListener("transitionstart", onStart);
          target.addEventListener("transitionend", onEnd);
          trigger();
        });
      }

      // Times a height change that fires no transition events and is not
      // listed by getAnimations (the ::details-content block-size): samples
      // the element's height every frame, and returns the time from the
      // first frame it moved to the first frame it reached its end height.
      // The spring's linear() curve reaches 1 only at its last point, so
      // the end height (to 0.01 px) lands on the token's duration.
      async function timeHeightChange(target, trigger, settleMs = 1200) {
        const samples = [];
        const before = target.getBoundingClientRect().height;
        trigger();
        const begin = performance.now();
        while (performance.now() - begin < settleMs) {
          await nextFrame();
          samples.push([document.timeline.currentTime, target.getBoundingClientRect().height]);
        }
        const end = samples[samples.length - 1][1];
        const moved = samples.find(([, h]) => Math.abs(h - before) > 0.01);
        const settled = samples.find(([, h]) => Math.abs(h - end) <= 0.01);
        if (!moved || !settled || Math.abs(end - before) < 1) return -1;
        // The first moved frame already shows one frame of motion.
        return settled[0] - moved[0] + (samples[1] ? samples[1][0] - samples[0][0] : 16.7);
      }

      // Where an open overlay sits: fully inside the window, and beside its
      // trigger (the gap between the two boxes at most BESIDE_PX on each axis),
      // so an overlay that lands somewhere else in the window still fails.
      const BESIDE_PX = 12;
      function anchorOf(host) {
        if (host.matches(".ap-tooltip-host")) return Array.from(host.children).find((c) => !c.hasAttribute("data-ap-floating")) || host;
        return host.querySelector(".ap-menu-trigger");
      }
      function inside(el, anchor) {
        const r = el.getBoundingClientRect();
        const a = anchor.getBoundingClientRect();
        const w = document.documentElement.clientWidth;
        const h = document.documentElement.clientHeight;
        const gapX = Math.max(0, r.left - a.right, a.left - r.right);
        const gapY = Math.max(0, r.top - a.bottom, a.top - r.bottom);
        const inWindow = r.left >= -0.5 && r.top >= -0.5 && r.right <= w + 0.5 && r.bottom <= h + 0.5 && r.width > 0 && r.height > 0;
        return { inside: inWindow && gapX <= BESIDE_PX && gapY <= BESIDE_PX, in_window: inWindow, gap: [Math.round(gapX), Math.round(gapY)],
                 rect: [Math.round(r.left), Math.round(r.top), Math.round(r.right), Math.round(r.bottom)], viewport: [w, h] };
      }

      const corners = {
        "top-left": "top: 2px; left: 2px;",
        "top-right": "top: 2px; right: 2px;",
        "bottom-left": "bottom: 2px; left: 2px;",
        "bottom-right": "bottom: 2px; right: 2px;",
      };

      // Pins a host to a window corner, opens its overlay, and reports
      // whether the overlay lies fully inside the window.
      async function placementAt(host, corner) {
        const saved = host.getAttribute("style");
        host.setAttribute("style", `${saved || ""}; position: fixed; z-index: 2000; ${corners[corner]}`);
        await nextFrame();
        let floating;
        if (host.matches(".ap-tooltip-host")) {
          floating = host.querySelector(":scope > .ap-tooltip");
          host.setAttribute("data-visible", "true");
          host.dispatchEvent(new PointerEvent("pointerenter"));
        } else {
          const trigger = host.querySelector(".ap-menu-trigger");
          floating = document.getElementById(trigger.getAttribute("popovertarget"));
          floating.showPopover();
        }
        await wait(700);
        const result = inside(floating, anchorOf(host));
        if (host.matches(".ap-tooltip-host")) host.removeAttribute("data-visible"); else floating.hidePopover();
        if (saved === null) host.removeAttribute("style"); else host.setAttribute("style", saved);
        await wait(300);
        return { ...result, corner, what: host.getAttribute("data-component") + " " + (host.textContent || "").trim().slice(0, 24) };
      }

      // Script fallback only: each overlay in the page's own demos (where its
      // preferred side has room) opens on the side the renderer asked for,
      // on the first opening and again on the second (re-placement).
      async function sides() {
        // The side the renderer asked for, in physical terms for the
        // anchor's own direction (the same resolution placeFloating does).
        const physicalFor = (side, anchor) => {
          const rtl = getComputedStyle(anchor).direction === "rtl";
          if (side === "inline-start") return rtl ? "right" : "left";
          if (side === "inline-end") return rtl ? "left" : "right";
          return side === "top" || side === "bottom" ? side : "";
        };
        const out = [];
        const hosts = Array.from(document.querySelectorAll(".ap-tooltip-host, .ap-menu-host")).filter((h) => !h.closest(".edge, .edge-stage"));
        for (const host of hosts) {
          const tooltip = host.matches(".ap-tooltip-host");
          const floating = tooltip ? host.querySelector(":scope > .ap-tooltip") : document.getElementById(host.querySelector(".ap-menu-trigger").getAttribute("popovertarget"));
          for (const pass of [1, 2]) {
            host.scrollIntoView({ block: "center" });
            await nextFrame();
            if (tooltip) { host.setAttribute("data-visible", "true"); host.dispatchEvent(new PointerEvent("pointerenter")); } else floating.showPopover();
            await wait(200);
            const anchor = tooltip ? (Array.from(host.children).find((c) => !c.hasAttribute("data-ap-floating")) || host) : host.querySelector(".ap-menu-trigger");
            const wanted = physicalFor(floating.getAttribute("data-ap-placement") || "", anchor);
            const placed = floating.getAttribute("data-ap-placed") || "";
            out.push({ what: (host.textContent || "").trim().slice(0, 24), pass, wanted, placed, rtl: getComputedStyle(anchor).direction === "rtl", matches: wanted !== "" && wanted === placed });
            if (tooltip) host.removeAttribute("data-visible"); else floating.hidePopover();
            await wait(250);
          }
        }
        return out;
      }

      // Plays one page's motions for the main-thread trace, with no probe
      // sampling while they run. Each motion is bracketed by the marks
      // c6a-motion-start and c6a-motion-end; only the frames inside those
      // marks count toward the gate.
      async function motions(kind) {
        let count = 0;
        const play = async (trigger, ms) => {
          performance.mark("c6a-motion-start");
          trigger();
          await wait(ms);
          performance.mark("c6a-motion-end");
          count += 1;
          await wait(120);
        };
        if (kind === "accordion") {
          const sections = Array.from(document.querySelectorAll("#faq > details"));
          for (let i = 0; i < 6; i++) await play(() => sections[(i + 1) % sections.length].querySelector("summary").click(), 900);
        } else if (kind === "menu") {
          const menuEl = document.getElementById("actions-menu");
          for (let i = 0; i < 4; i++) {
            await play(() => menuEl.showPopover(), 700);
            await play(() => menuEl.hidePopover(), 450);
          }
        } else if (kind === "toast") {
          const { showToast } = await import("../../../../public/js/ap-overlays.js");
          const el = document.getElementById("toast-live");
          for (let i = 0; i < 5; i++) {
            await play(() => showToast(el), 600);
            await play(() => el.querySelector(".ap-toast__close").click(), 300);
          }
        }
        return count;
      }

      async function placements() {
        const hosts = Array.from(document.querySelectorAll(".ap-tooltip-host, .ap-menu-host")).filter((h) => !h.closest(".edge"));
        const out = [];
        for (const host of hosts) for (const corner of Object.keys(corners)) out.push(await placementAt(host, corner));
        // The page's own corner stage, as it is drawn.
        for (const host of document.querySelectorAll(".edge .ap-tooltip-host, .edge .ap-menu-host")) {
          host.scrollIntoView({ block: "center" });
          await nextFrame();
          if (host.matches(".ap-tooltip-host")) { host.setAttribute("data-visible", "true"); host.dispatchEvent(new PointerEvent("pointerenter")); }
          else document.getElementById(host.querySelector(".ap-menu-trigger").getAttribute("popovertarget")).showPopover();
          await wait(700);
          const floating = host.matches(".ap-tooltip-host") ? host.querySelector(":scope > .ap-tooltip") : document.getElementById(host.querySelector(".ap-menu-trigger").getAttribute("popovertarget"));
          out.push({ ...inside(floating, anchorOf(host)), corner: "stage", what: (host.textContent || "").trim().slice(0, 24) });
          if (host.matches(".ap-tooltip-host")) host.removeAttribute("data-visible"); else floating.hidePopover();
          await wait(300);
        }
        return out;
      }

      async function accordion() {
        const sections = Array.from(document.querySelectorAll("#faq > details"));
        const heights = [];
        const chevrons = [];
        let oneOpen = true;
        for (let i = 0; i < 6; i++) {
          const target = sections[(i + 1) % sections.length];
          const chevron = target.querySelector(".ap-disclosure__chevron");
          const chevronRun = timeTransition(chevron, "rotate", null, () => {});
          heights.push(await timeHeightChange(target, () => target.querySelector("summary").click()));
          chevrons.push(await chevronRun);
          await wait(150);
          if (sections.filter((s) => s.open).length !== 1 || !target.open) oneOpen = false;
        }
        // Clicking the open header closes it: every section closed.
        const open = sections.find((s) => s.open);
        open.querySelector("summary").click();
        await wait(900);
        const allClosed = sections.every((s) => !s.open);
        sections[0].querySelector("summary").click();
        await wait(900);
        return { heights, chevrons, oneOpen, allClosed };
      }

      async function toast() {
        const { showToast } = await import("../../../../public/js/ap-overlays.js");
        const el = document.getElementById("toast-live");
        const close = el.querySelector(".ap-toast__close");
        showToast(el);
        await wait(500);
        const closeRect = close.getBoundingClientRect();
        const leaves = [];
        el.addEventListener("ap:toast-leave", (e) => leaves.push({ reason: e.detail.reason, at: performance.now() }));
        const exits = [];
        const fades = [];
        for (let i = 0; i < 5; i++) {
          showToast(el);
          await wait(600);
          const start = performance.now();
          const fade = timeTransition(el, "opacity", null, () => {});
          close.click();
          fades.push(await fade);
          await wait(250);
          const leave = leaves[leaves.length - 1];
          exits.push(leave && leave.reason === "close" ? leave.at - start : -1);
        }
        // Timeout: shown at t0, leaves at dismiss-after.
        const dismissAfter = Number(el.getAttribute("data-ap-toast-dismiss-after"));
        let shownAt = performance.now();
        showToast(el);
        while (!el.hidden && performance.now() - shownAt < dismissAfter + 2000) await wait(20);
        const timeoutLeave = leaves[leaves.length - 1];
        const timeoutMs = timeoutLeave && timeoutLeave.reason === "timeout" ? timeoutLeave.at - shownAt : -1;
        // Pause: the pointer rests on it for 1500 ms one second in.
        shownAt = performance.now();
        showToast(el);
        await wait(1000);
        el.dispatchEvent(new PointerEvent("pointerenter"));
        const paused = el.hasAttribute("data-ap-toast-paused");
        await wait(1500);
        el.dispatchEvent(new PointerEvent("pointerleave"));
        while (!el.hidden && performance.now() - shownAt < dismissAfter + 4000) await wait(20);
        const pausedLeave = leaves[leaves.length - 1];
        const pausedMs = pausedLeave && pausedLeave.reason === "timeout" ? pausedLeave.at - shownAt : -1;
        // The sticky toast has no countdown.
        const sticky = document.getElementById("toast-sticky");
        showToast(sticky);
        await wait(Math.min(dismissAfter, 1500));
        const stickyStays = !sticky.hidden;
        sticky.querySelector(".ap-toast__close").click();
        await wait(400);
        return { exits, fades, timeoutMs, pausedMs, paused, stickyStays, stickyClosed: sticky.hidden, closeWidth: closeRect.width, closeHeight: closeRect.height, dismissAfter };
      }

      async function menu() {
        const trigger = document.querySelector("#actions .ap-menu-trigger");
        const menuEl = document.getElementById(trigger.getAttribute("popovertarget"));
        const items = Array.from(menuEl.querySelectorAll(".ap-menu__item"));
        const enters = [];
        const exits = [];
        let orderIn = true;
        let orderOut = true;
        for (let i = 0; i < 4; i++) {
          const ends = [];
          const record = (e) => { if (e.propertyName === "opacity" && e.target.classList.contains("ap-menu__item")) ends.push({ index: items.indexOf(e.target), at: performance.now() }); };
          menuEl.addEventListener("transitionend", record);
          const start = performance.now();
          menuEl.showPopover();
          await wait(900);
          enters.push(ends.length === items.length ? ends[ends.length - 1].at - start : -1);
          if (ends.map((e) => e.index).join() !== items.map((_, k) => k).join()) orderIn = false;
          ends.length = 0;
          const closeStart = performance.now();
          menuEl.hidePopover();
          await wait(700);
          exits.push(ends.length === items.length ? ends[ends.length - 1].at - closeStart : -1);
          if (ends.map((e) => e.index).join() !== items.map((_, k) => k).reverse().join()) orderOut = false;
          menuEl.removeEventListener("transitionend", record);
        }
        return { enters, exits, orderIn, orderOut, count: items.length };
      }

      async function share() {
        const button = document.getElementById("share-invoice");
        const label = button.querySelector(".ap-share-button__label");
        const rest = label.textContent;
        const states = {};
        const realShare = navigator.share;
        const realCanShare = navigator.canShare;
        const holdSuccess = window.APControls.motion().holdSuccess;
        Object.defineProperty(navigator, "canShare", { configurable: true, value: () => true });
        Object.defineProperty(navigator, "share", { configurable: true, value: () => wait(200) });
        button.click();
        await nextFrame();
        states.busyWhileSheetOpen = button.getAttribute("data-ap-state") === "busy";
        await wait(260);
        states.sharedShowsSuccess = button.getAttribute("data-ap-state") === "success" && label.textContent === button.getAttribute("data-ap-share-shared-label");
        await wait(holdSuccess + 100);
        states.successReturnsToRest = button.getAttribute("data-ap-state") === "rest" && label.textContent === rest;
        Object.defineProperty(navigator, "share", { configurable: true, value: () => wait(100).then(() => { throw new DOMException("closed", "AbortError"); }) });
        button.click();
        await wait(200);
        states.cancelReturnsToRestWithNoError = button.getAttribute("data-ap-state") === "rest";
        Object.defineProperty(navigator, "share", { configurable: true, value: undefined });
        let copied = null;
        const clipboard = navigator.clipboard;
        Object.defineProperty(navigator, "clipboard", { configurable: true, value: { writeText: (text) => { copied = text; return Promise.resolve(); } } });
        button.click();
        await wait(100);
        states.fallbackCopiesTheLink = copied === button.getAttribute("data-ap-share-url");
        states.fallbackSaysLinkCopied = button.getAttribute("data-ap-state") === "success" && label.textContent === button.getAttribute("data-ap-share-copied-label");
        await wait(holdSuccess + 100);
        Object.defineProperty(navigator, "clipboard", { configurable: true, value: { writeText: () => Promise.reject(new DOMException("denied", "NotAllowedError")) } });
        button.click();
        await wait(100);
        states.refusedCopyShowsError = button.getAttribute("data-ap-state") === "error";
        await wait(holdSuccess + 100);
        states.errorReturnsToRest = button.getAttribute("data-ap-state") === "rest";
        Object.defineProperty(navigator, "clipboard", { configurable: true, value: clipboard });
        Object.defineProperty(navigator, "share", { configurable: true, value: realShare });
        Object.defineProperty(navigator, "canShare", { configurable: true, value: realCanShare });
        return states;
      }

      // The settled look an input changes: background, transform, outline,
      // or a transition starting on one of them.
      function look(el) {
        const s = getComputedStyle(el);
        return [s.backgroundColor, s.transform, s.scale, s.outlineStyle, s.outlineColor].join("|");
      }
      function running(el) {
        return el.getAnimations().some((a) => a.playState === "running");
      }

      async function settle(el) {
        for (let i = 0; i < 60 && running(el); i++) await nextFrame();
        await nextFrame();
      }

      window.__c6a = {
        nextFrame, wait, motions, placements, sides, accordion, toast, menu, share, look, running, settle, inside,
        eventEntries, loaf,
        inp() { const ids = new Map(); for (const e of eventEntries) if (e.interactionId) ids.set(e.interactionId, Math.max(ids.get(e.interactionId) || 0, e.duration)); return Math.max(0, ...ids.values()); },
        computed(selector, property, pseudo = null) { const el = document.querySelector(selector); return el ? getComputedStyle(el, pseudo).getPropertyValue(property) : ""; },
      };
      return true;
    })()
    JS

  # A Chrome trace event, as the Tracing domain reports it.
  struct TraceArguments
    include JSON::Serializable

    @[JSON::Field(key: "name")]
    getter thread_name : String? = nil
  end

  struct TraceEvent
    include JSON::Serializable

    @[JSON::Field(key: "name")]
    getter event_name : String = ""
    @[JSON::Field(key: "ph")]
    getter phase : String = ""
    @[JSON::Field(key: "ts")]
    getter timestamp_us : Float64 = 0.0
    @[JSON::Field(key: "dur")]
    getter duration_us : Float64 = 0.0
    getter pid : Int64 = 0
    getter tid : Int64 = 0
    getter args : TraceArguments? = nil
  end

  # The answer to Page.addScriptToEvaluateOnNewDocument.
  struct AddScriptAnswer
    include JSON::Serializable

    struct Result
      include JSON::Serializable

      getter identifier : String = ""
    end

    getter result : Result = Result.from_json(%({}))
  end

  struct TracingChunk
    include JSON::Serializable

    struct Params
      include JSON::Serializable

      getter value : Array(TraceEvent) = [] of TraceEvent
    end

    getter params : Params = Params.from_json(%({}))
  end

  # The page values the probe reads, parsed at once from the evaluate result.
  module PageValues
    struct Placement
      include JSON::Serializable

      getter inside : Bool = false
      getter? in_window : Bool = false
      # Gap in px between the overlay and its trigger, [inline, block].
      getter gap : Array(Int32) = [] of Int32
      getter rect : Array(Int32) = [] of Int32
      getter viewport : Array(Int32) = [] of Int32
      getter corner : String = ""
      getter what : String = ""
    end

    struct Side
      include JSON::Serializable

      getter what : String = ""
      getter pass : Int32 = 0
      getter wanted : String = ""
      getter placed : String = ""
      getter? rtl : Bool = false
      getter? matches : Bool = false

      # The case this sample covers: the wanted side and the text direction.
      def case_name : String
        "#{wanted} #{rtl? ? "rtl" : "ltr"}"
      end
    end

    struct Accordion
      include JSON::Serializable

      getter heights : Array(Float64) = [] of Float64
      getter chevrons : Array(Float64) = [] of Float64
      @[JSON::Field(key: "oneOpen")]
      getter? one_open : Bool = false
      @[JSON::Field(key: "allClosed")]
      getter? all_closed : Bool = false
    end

    struct Toast
      include JSON::Serializable

      getter exits : Array(Float64) = [] of Float64
      getter fades : Array(Float64) = [] of Float64
      @[JSON::Field(key: "timeoutMs")]
      getter timeout_ms : Float64 = -1.0
      @[JSON::Field(key: "pausedMs")]
      getter paused_ms : Float64 = -1.0
      getter? paused : Bool = false
      @[JSON::Field(key: "stickyStays")]
      getter? sticky_stays : Bool = false
      @[JSON::Field(key: "stickyClosed")]
      getter? sticky_closed : Bool = false
      @[JSON::Field(key: "closeWidth")]
      getter close_width : Float64 = 0.0
      @[JSON::Field(key: "closeHeight")]
      getter close_height : Float64 = 0.0
      @[JSON::Field(key: "dismissAfter")]
      getter dismiss_after : Float64 = 0.0
    end

    struct Menu
      include JSON::Serializable

      getter enters : Array(Float64) = [] of Float64
      getter exits : Array(Float64) = [] of Float64
      @[JSON::Field(key: "orderIn")]
      getter? order_in : Bool = false
      @[JSON::Field(key: "orderOut")]
      getter? order_out : Bool = false
      getter count : Int32 = 0
    end
  end

  # The main thread's cost per refresh interval inside the motion windows,
  # and its stretches of work longer than one refresh interval
  # (web_frame_gate.cr).
  alias MainThreadCost = WebFrameGate::MainThreadCost

  # Everything the probe measured; the lane runner reads it.
  class Result
    include JSON::Serializable

    property motion_tokens : Hash(String, Float64) = {} of String => Float64
    property placement_samples : Int32 = 0
    property placements_outside : Int32 = -1
    property list_of_placements_outside : Array(String) = [] of String
    property fallback_side_samples : Int32 = 0
    property fallback_side_mismatches : Int32 = -1
    property fallback_side_cases : Int32 = 0
    property list_of_fallback_side_mismatches : Array(String) = [] of String
    property accordion_height_error_frames : Float64 = -1.0
    property accordion_chevron_error_frames : Float64 = -1.0
    property toast_exit_error_ms : Float64 = -1.0
    property toast_fade_error_frames : Float64 = -1.0
    property toast_timeout_error_ms : Float64 = -1.0
    property toast_pause_error_ms : Float64 = -1.0
    property toast_close_hit_area_px : Float64 = -1.0
    property menu_enter_error_frames : Float64 = -1.0
    property menu_exit_error_frames : Float64 = -1.0
    # The refresh interval of the display under test (requestAnimationFrame
    # median), the deadline of the dropped-frame rule and the frame length
    # the motion errors are counted in.
    property refresh_interval_ms : Float64 = -1.0
    property input_samples : Int32 = 0
    property input_changed_in_next_frame_percent : Float64 = -1.0
    property list_of_inputs_unchanged : Array(String) = [] of String
    property main_thread : MainThreadCost? = nil
    property long_animation_frames : Int32 = -1
    property inp_ms : Float64 = -1.0
    property behavior : Hash(String, Bool) = {} of String => Bool
    property reduced_motion : Hash(String, Bool) = {} of String => Bool

    def initialize
    end
  end

  # Serves the catalog pages, the tokens, the CSS and the modules.
  class PageServer
    getter port : Int32

    def initialize
      @server = HTTP::Server.new { |context| handle(context) }
      @port = @server.bind_tcp("127.0.0.1", 0).port
    end

    def start : Nil
      spawn { @server.listen }
    end

    def close : Nil
      @server.close
    end

    private def handle(context : HTTP::Server::Context) : Nil
      path = context.request.path
      file = File.join(REPO_ROOT, path)
      if LIST_OF_SERVED_PREFIXES.any? { |prefix| path.starts_with?(prefix) } && !path.includes?("..") && File.file?(file)
        context.response.content_type = CONTENT_TYPES.fetch(File.extname(file), "application/octet-stream")
        context.response.headers["Cache-Control"] = "no-store"
        File.open(file) { |io| IO.copy(io, context.response) }
      else
        context.response.status = :not_found
      end
    end
  end

  # The answer to DevTools `PUT /json/new`.
  struct PageTarget
    include JSON::Serializable

    @[JSON::Field(key: "webSocketDebuggerUrl")]
    getter web_socket_debugger_url : String
  end

  # Chrome exited, or never answered, before the probe could connect.
  class BrowserStartError < Exception
  end

  # A headless Chrome and its page target (the same start-up as the
  # lifecycle probe's).
  class Browser
    getter devtools : CDPProbes::DevTools

    def initialize(chrome : String, @profile_dir : String)
      Dir.mkdir_p(@profile_dir)
      @process = Process.new(chrome, [
        "--headless", "--remote-debugging-port=0", "--user-data-dir=#{@profile_dir}",
        "--no-first-run", "--disable-background-networking", "--disable-extensions",
        "--window-size=1280,900", "about:blank",
      ], output: Process::Redirect::Close, error: Process::Redirect::Close)
      @devtools = connect(HTTP::Client.new("127.0.0.1", devtools_port))
    end

    private def devtools_port : Int32
      port_file = File.join(@profile_dir, "DevToolsActivePort")
      200.times do
        raise BrowserStartError.new("Chrome exited before it wrote #{port_file}") if @process.terminated?
        if File.exists?(port_file)
          first_line = File.read_lines(port_file).first?
          if first_line && (port = first_line.to_i?)
            return port
          end
        end
        sleep(100.milliseconds)
      end
      raise BrowserStartError.new("Chrome never wrote #{port_file}")
    end

    private def connect(client : HTTP::Client) : CDPProbes::DevTools
      200.times do
        begin
          response = client.exec("PUT", "/json/new?about:blank")
          if response.status.success?
            return CDPProbes::DevTools.new(PageTarget.from_json(response.body).web_socket_debugger_url)
          end
        rescue IO::Error | Socket::Error
          # DevTools is still starting.
        end
        sleep(100.milliseconds)
      end
      raise BrowserStartError.new("Chrome DevTools never became ready")
    end

    def close : Nil
      @devtools.close
      @process.terminate unless @process.terminated?
      @process.wait
      FileUtils.rm_rf(@profile_dir)
    end
  end

  # Drives the pages and collects every measurement.
  class Run
    TRACE_CATEGORIES = ["toplevel", "devtools.timeline", "disabled-by-default-devtools.timeline", "blink.user_timing"]

    # The controls whose hover and press looks must change in the next
    # frame, by page.
    LIST_OF_INPUT_TARGETS = {
      "48-exclusive-accordion" => ["#faq > details:nth-of-type(2) > summary"],
      "64-menu-stagger"        => ["#actions .ap-menu-trigger", "#sort .ap-menu-trigger"],
      "19-share-button"        => ["#share-invoice"],
    }

    @result = Result.new
    @fallback_script_id : String? = nil

    def initialize(@devtools : CDPProbes::DevTools, @base_url : String)
    end

    def perform : Result
      @devtools.call("Page.enable")
      @devtools.call("Runtime.enable")
      set_viewport(1280, 900)
      load_page("48-exclusive-accordion", reduced_motion: false)
      @result.motion_tokens = evaluate_as(Hash(String, Float64), "APControls.motion()")
      @result.refresh_interval_ms = measure_refresh_interval
      check_placement
      measure_accordion
      measure_menu
      measure_toast
      @result.main_thread = trace_motions
      check_share
      measure_inputs
      check_reduced_motion
      @result
    end

    private def evaluate(expression : String) : Nil
      @devtools.evaluate(expression)
    end

    private def evaluate_as(type : T.class, expression : String) : T forall T
      raw = @devtools.evaluate(expression)
      type.from_json(raw.nil? ? "null" : raw.to_json)
    end

    private def set_viewport(width : Int32, height : Int32) : Nil
      @devtools.call("Emulation.setDeviceMetricsOverride", {width: width, height: height, deviceScaleFactor: 1, mobile: false}.to_json)
    end

    private def load_page(slug : String, reduced_motion : Bool) : Nil
      @devtools.set_emulated_media([{name: "prefers-reduced-motion", value: reduced_motion ? "reduce" : "no-preference"}])
      @devtools.take_events("Page.loadEventFired")
      @devtools.call("Page.navigate", {url: "#{@base_url}#{PAGES_PREFIX}#{slug}.html"}.to_json)
      @devtools.wait_for_event("Page.loadEventFired", 30.seconds)
      deadline = Time.instant + 10.seconds
      until evaluate_as(Bool?, "typeof window.APOverlays === 'object' && typeof window.APControls === 'object'") == true
        raise "#{slug}: ap-overlays.js never loaded" if Time.instant > deadline
        sleep(50.milliseconds)
      end
      evaluate(HELPER_SCRIPT)
      evaluate_as(Int32?, "window.__c6a.settle(document.body).then(() => 0)")
    end

    private def force_anchor_fallback(on : Bool) : Nil
      if on
        return if @fallback_script_id
        answer = @devtools.call("Page.addScriptToEvaluateOnNewDocument", {source: FORCE_FALLBACK_SCRIPT}.to_json)
        script_id = AddScriptAnswer.from_json(answer.to_json).result.identifier
        raise "Page.addScriptToEvaluateOnNewDocument returned no identifier" if script_id.empty?
        @fallback_script_id = script_id
      elsif script_id = @fallback_script_id
        @devtools.call("Page.removeScriptToEvaluateOnNewDocument", {identifier: script_id}.to_json)
        @fallback_script_id = nil
      end
    end

    private def frames(milliseconds : Float64) : Float64
      milliseconds / refresh_interval_ms
    end

    # The refresh interval perform measured first; every measure that
    # counts frames uses it.
    private def refresh_interval_ms : Float64
      interval = @result.refresh_interval_ms
      raise WebFrameGate::NoRefreshIntervalError.new("the refresh interval was not measured") unless interval > 0
      interval
    end

    private def median(values : Array(Float64)) : Float64
      return -1.0 if values.empty?
      sorted = values.sort
      sorted[sorted.size // 2]
    end

    private def token(name : String) : Float64
      @result.motion_tokens[name]? || raise "motion token #{name} is missing"
    end

    # The refresh interval of the display under test: the median gap between
    # WebFrameGate::REFRESH_SAMPLES requestAnimationFrame callbacks, never
    # assumed. 16.67 ms at 60 Hz, 8.33 ms at 120 Hz.
    private def measure_refresh_interval : Float64
      WebFrameGate.checked_refresh_interval(evaluate_as(Float64, WebFrameGate::REFRESH_INTERVAL_SCRIPT))
    end

    # Every menu, popover and tooltip, at each corner, at each window size,
    # with CSS anchor positioning and with the script fallback.
    private def check_placement : Nil
      outside = [] of String
      samples = 0
      {false, true}.each do |fallback|
        force_anchor_fallback(fallback)
        LIST_OF_VIEWPORTS.each do |(width, height)|
          set_viewport(width, height)
          {"64-menu-stagger", "04-anchored-tooltip"}.each do |slug|
            load_page(slug, reduced_motion: false)
            placements = evaluate_as(Array(PageValues::Placement), "window.__c6a.placements()")
            samples += placements.size
            placements.reject(&.inside).each do |placement|
              outside << "#{fallback ? "fallback" : "anchor"} #{width}x#{height} #{slug} #{placement.what} at #{placement.corner}: #{placement.rect} in #{placement.viewport}, #{placement.in_window? ? "in the window" : "outside the window"}, #{placement.gap} px from its trigger"
            end
          end
        end
      end
      set_viewport(1280, 900)
      force_anchor_fallback(true)
      mismatches = [] of String
      side_samples = 0
      side_cases = Set(String).new
      {"64-menu-stagger", "04-anchored-tooltip"}.each do |slug|
        load_page(slug, reduced_motion: false)
        list_of_sides = evaluate_as(Array(PageValues::Side), "window.__c6a.sides()")
        side_samples += list_of_sides.size
        list_of_sides.each { |side| side_cases << side.case_name }
        list_of_sides.reject(&.matches?).each do |side|
          mismatches << "#{slug} #{side.what} pass #{side.pass}: wanted #{side.wanted.inspect}, placed #{side.placed.inspect}"
        end
      end
      @result.fallback_side_samples = side_samples
      @result.fallback_side_mismatches = mismatches.size
      @result.fallback_side_cases = side_cases.size
      @result.list_of_fallback_side_mismatches = mismatches
      force_anchor_fallback(false)
      @result.placement_samples = samples

      @result.placements_outside = outside.size
      @result.list_of_placements_outside = outside
    end

    private def measure_accordion : Nil
      load_page("48-exclusive-accordion", reduced_motion: false)
      accordion = evaluate_as(PageValues::Accordion, "window.__c6a.accordion()")
      smooth = token("springSmoothDuration")
      heights = accordion.heights.select(&.>=(0))
      chevrons = accordion.chevrons.select(&.>=(0))
      @result.accordion_height_error_frames = heights.size == accordion.heights.size && !heights.empty? ? frames(median(heights.map { |ms| (ms - smooth).abs })).round(3) : -1.0
      @result.accordion_chevron_error_frames = chevrons.size == accordion.chevrons.size && !chevrons.empty? ? frames(median(chevrons.map { |ms| (ms - smooth).abs })).round(3) : -1.0
      @result.behavior["accordion keeps one section open"] = accordion.one_open?
      @result.behavior["clicking the open header closes it"] = accordion.all_closed?
    end

    private def measure_menu : Nil
      load_page("64-menu-stagger", reduced_motion: false)
      menu = evaluate_as(PageValues::Menu, "window.__c6a.menu()")
      stagger = (menu.count - 1) * token("staggerStep")
      enter_expected = token("springSnappyDuration") + stagger
      exit_expected = token("durationFast") + stagger
      enters = menu.enters.select(&.>=(0))
      exits = menu.exits.select(&.>=(0))
      # From the call, so one frame of style start is built in: the gate
      # allows two frames.
      @result.menu_enter_error_frames = enters.size == menu.enters.size && !enters.empty? ? frames(median(enters.map { |ms| (ms - enter_expected).abs })).round(3) : -1.0
      @result.menu_exit_error_frames = exits.size == menu.exits.size && !exits.empty? ? frames(median(exits.map { |ms| (ms - exit_expected).abs })).round(3) : -1.0
      @result.behavior["menu items arrive first to last"] = menu.order_in?
      @result.behavior["menu items leave last to first"] = menu.order_out?
    end

    private def measure_toast : Nil
      load_page("80-toast-close", reduced_motion: false)
      toast = evaluate_as(PageValues::Toast, "window.__c6a.toast()")
      fast = token("durationFast")
      exits = toast.exits.select(&.>=(0))
      fades = toast.fades.select(&.>=(0))
      @result.toast_exit_error_ms = exits.size == toast.exits.size && !exits.empty? ? exits.max_of { |ms| (ms - fast).abs }.round(3) : -1.0
      @result.toast_fade_error_frames = fades.size == toast.fades.size && !fades.empty? ? frames(median(fades.map { |ms| (ms - fast).abs })).round(3) : -1.0
      @result.toast_timeout_error_ms = toast.timeout_ms >= 0 ? (toast.timeout_ms - toast.dismiss_after - fast).abs.round(3) : -1.0
      @result.toast_pause_error_ms = toast.paused_ms >= 0 ? (toast.paused_ms - toast.dismiss_after - 1500.0 - fast).abs.round(3) : -1.0
      @result.toast_close_hit_area_px = Math.min(toast.close_width, toast.close_height)
      @result.behavior["toast countdown pauses while the pointer rests on it"] = toast.paused?
      @result.behavior["a toast with no countdown stays until closed"] = toast.sticky_stays?
      @result.behavior["the close button hides the toast"] = toast.sticky_closed?
    end

    private def check_share : Nil
      load_page("19-share-button", reduced_motion: false)
      evaluate_as(Hash(String, Bool), "window.__c6a.share()").each do |name, passed|
        @result.behavior["share: #{name}"] = passed
      end
    end

    # Hover and press each control through real CDP input; in the first
    # frame after the input its look must differ from the settled look.
    private def measure_inputs : Nil
      samples = 0
      changed = 0
      unchanged = [] of String
      LIST_OF_INPUT_TARGETS.each do |slug, selectors|
        load_page(slug, reduced_motion: false)
        selectors.each do |selector|
          evaluate(%(document.querySelector(#{selector.to_json}).scrollIntoView({block: "center"})))
          sleep(150.milliseconds)
          5.times do
            mouse("mouseMoved", 2.0, 2.0)
            # A press on a summary toggles its section, which moves the
            # headers below: wait for the layout to settle, then aim again.
            sleep(900.milliseconds)
            evaluate_as(Int32?, %(window.__c6a.settle(document.querySelector(#{selector.to_json})).then(() => 0)))
            x, y = center_of(selector)
            {"hover", "press"}.each do |input|
              rest_look = evaluate_as(String, %(window.__c6a.look(document.querySelector(#{selector.to_json}))))
              if input == "hover"
                mouse("mouseMoved", x, y)
              else
                mouse("mousePressed", x, y)
              end
              next_look = evaluate_as(Array(String), %(window.__c6a.nextFrame().then(() => { const e = document.querySelector(#{selector.to_json}); return [window.__c6a.look(e), String(window.__c6a.running(e))]; })))
              samples += 1
              if next_look[0] != rest_look || next_look[1] == "true"
                changed += 1
              else
                unchanged << "#{slug} #{selector} #{input}"
              end
              if input == "press"
                mouse("mouseReleased", x, y)
                # A press on a menu trigger opens its menu, and on a summary
                # toggles it; close any open menu before the next sample.
                evaluate(%(document.querySelectorAll(":popover-open").forEach((m) => m.hidePopover())))
              else
                evaluate_as(Int32?, %(window.__c6a.settle(document.querySelector(#{selector.to_json})).then(() => 0)))
              end
            end
          end
        end
      end
      @result.input_samples = samples
      @result.input_changed_in_next_frame_percent = samples > 0 ? (changed * 100.0 / samples).round(2) : -1.0
      @result.list_of_inputs_unchanged = unchanged
      @result.inp_ms = evaluate_as(Float64, "window.__c6a.inp()").round(2)
    end

    private def check_reduced_motion : Nil
      checks = @result.reduced_motion
      load_page("48-exclusive-accordion", reduced_motion: true)
      crossfade = evaluate_as(Float64, "APControls.motion().durationReducedMotion")
      checks["accordion content cross-fades"] = evaluate_as(String, %(window.__c6a.computed("#faq > details", "transition-property", "::details-content"))).includes?("opacity")
      checks["accordion height does not move"] = !evaluate_as(String, %(window.__c6a.computed("#faq > details", "transition-property", "::details-content"))).includes?("block-size")
      checks["accordion cross-fade is 100 ms"] = evaluate_as(String, %(window.__c6a.computed("#faq > details", "transition-duration", "::details-content"))).split(',').first.strip == "#{(crossfade / 1000).round(3).to_s.rstrip('0').rstrip('.')}s"
      load_page("80-toast-close", reduced_motion: true)
      evaluate(%(APOverlays.showToast(document.getElementById("toast-live"))))
      sleep(500.milliseconds)
      checks["toast has no rise"] = evaluate_as(String, %(window.__c6a.computed("#toast-live", "translate"))).in?({"none", "0px", "0px 0px"})
      checks["toast transitions only opacity and display"] = !evaluate_as(String, %(window.__c6a.computed("#toast-live", "transition-property"))).includes?("translate")
      exit_ms = evaluate_as(Float64, <<-JS)
        new Promise((resolve) => {
          const el = document.getElementById("toast-live");
          const start = performance.now();
          el.addEventListener("ap:toast-leave", () => resolve(performance.now() - start), { once: true });
          el.querySelector(".ap-toast__close").click();
        })
        JS
      checks["toast exit is the 100 ms cross-fade"] = (exit_ms - crossfade).abs <= 16.7
      load_page("64-menu-stagger", reduced_motion: true)
      evaluate(%(document.getElementById("actions-menu").showPopover()))
      sleep(400.milliseconds)
      checks["menu opens with no scale"] = evaluate_as(String, %(window.__c6a.computed("#actions-menu", "scale"))).in?({"none", "1"})
      checks["menu items arrive together"] = evaluate_as(String, %(window.__c6a.computed("#actions-menu > .ap-menu__item:last-child", "transition-delay"))).split(',').all? { |delay| delay.strip == "0s" }
      checks["stagger step is 0"] = evaluate_as(Float64, "APControls.motion().staggerStep") == 0.0
    end

    private def center_of(selector : String) : Tuple(Float64, Float64)
      point = evaluate_as(Array(Float64)?, %((() => { const e = document.querySelector(#{selector.to_json}); if (!e) return null; const r = e.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; })()))
      raise "no element #{selector}" unless point && point.size == 2
      {point[0], point[1]}
    end

    private def mouse(type : String, x : Float64, y : Float64) : Nil
      button = type == "mouseMoved" ? "none" : "left"
      @devtools.call("Input.dispatchMouseEvent", {type: type, x: x, y: y, button: button, clickCount: 1}.to_json)
    end

    private def start_trace : Nil
      @devtools.take_events("Tracing.dataCollected")
      @devtools.call("Tracing.start", {transferMode: "ReportEvents", traceConfig: {includedCategories: TRACE_CATEGORIES}}.to_json)
    end

    # The three motion pages, each traced on its own while window.__c6a
    # .motions plays its motions, with no probe sampling in the page.
    LIST_OF_MOTION_PAGES = {"48-exclusive-accordion" => "accordion", "64-menu-stagger" => "menu", "80-toast-close" => "toast"}

    private def trace_motions : MainThreadCost
      interval_ms = refresh_interval_ms
      list_of_frame_ms = [] of Float64
      list_of_stretch_lengths_ms = [] of Float64
      long_animation_frames = 0
      LIST_OF_MOTION_PAGES.each do |slug, kind|
        load_page(slug, reduced_motion: false)
        start_trace
        played = evaluate_as(Int32, "window.__c6a.motions(#{kind.to_json})")
        raise "the #{kind} page played no motions" if played.zero?
        long_animation_frames += evaluate_as(Int32, "window.__c6a.loaf.length")
        frame_ms, stretch_lengths_ms = stop_trace_work(interval_ms)
        list_of_frame_ms.concat(frame_ms)
        list_of_stretch_lengths_ms.concat(stretch_lengths_ms)
      end
      @result.long_animation_frames = long_animation_frames
      raise "the trace has no frames inside a motion" if list_of_frame_ms.empty?
      MainThreadCost.from_work(list_of_frame_ms, list_of_stretch_lengths_ms, interval_ms)
    end

    # Ends the trace and returns, for the motion windows (each from a
    # c6a-motion-start mark to the next c6a-motion-end mark), the renderer
    # main thread's top-level task time in each bin one refresh interval
    # (*interval_ms*) long, and the lengths of the stretches of work formed
    # by the tasks that overlap a window. A task overlapping a window counts
    # whole in its stretch, so work just outside a window still lengthens a
    # stretch that reaches into it.
    private def stop_trace_work(interval_ms : Float64) : Tuple(Array(Float64), Array(Float64))
      @devtools.call("Tracing.end")
      @devtools.wait_for_event("Tracing.tracingComplete", 60.seconds)
      events = @devtools.take_events("Tracing.dataCollected").flat_map do |message|
        TracingChunk.from_json(message.to_json).params.value
      end
      main = events.find { |event| event.phase == "M" && event.event_name == "thread_name" && event.args.try(&.thread_name) == "CrRendererMain" }
      raise "the trace has no renderer main thread" unless main
      tasks = events.select { |event| event.pid == main.pid && event.tid == main.tid && event.phase == "X" && event.event_name == "RunTask" }
      marks = events.select { |event| event.pid == main.pid && event.event_name.starts_with?("c6a-motion-") }.sort_by!(&.timestamp_us)
      list_of_windows = [] of Tuple(Float64, Float64)
      opened_at = nil
      marks.each do |mark|
        if mark.event_name == "c6a-motion-start"
          opened_at = mark.timestamp_us
        elsif (started = opened_at) && mark.event_name == "c6a-motion-end"
          list_of_windows << {started, mark.timestamp_us}
          opened_at = nil
        end
      end
      raise "the trace has no motion marks (blink.user_timing)" if list_of_windows.empty?
      list_of_spans = tasks.map { |task| {task.timestamp_us, task.timestamp_us + task.duration_us} }
      list_of_frame_ms = list_of_windows.flat_map do |(window_start, window_end)|
        WebFrameGate.work_per_interval_ms(list_of_spans, window_start, window_end, interval_ms)
      end
      list_of_window_spans = list_of_spans.select do |(start, finish)|
        list_of_windows.any? { |(window_start, window_end)| finish >= window_start && start <= window_end }
      end
      {list_of_frame_ms, WebFrameGate.work_stretch_lengths_ms(list_of_window_spans)}
    end
  end

  def self.main(argv : Array(String)) : Nil
    chrome = ENV["CHROME_BIN"]? || ""
    out_path = ""
    OptionParser.parse(argv) do |parser|
      parser.on("--chrome PATH", "Chrome for Testing binary") { |value| chrome = value }
      parser.on("--out PATH", "where to write the JSON result") { |value| out_path = value }
    end
    raise "pass --chrome (the verified Chrome for Testing binary)" if chrome.empty?
    raise "pass --out" if out_path.empty?

    server = PageServer.new
    server.start
    browser = Browser.new(chrome, File.tempname("overlay-pages-chrome"))
    begin
      result = Run.new(browser.devtools, "http://127.0.0.1:#{server.port}").perform
      Dir.mkdir_p(File.dirname(out_path))
      File.write(out_path, result.to_pretty_json)
    ensure
      browser.close
      server.close
    end
  end
end

OverlayPagesProbe.main(ARGV)
