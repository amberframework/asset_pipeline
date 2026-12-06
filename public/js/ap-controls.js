// ap-controls.js: asset_pipeline's control lifecycle runtime.
//
// One ES module, served as a static file. No build step, no transpiling, no
// outside library:
//
//   <link rel="stylesheet" href="/assets/web_tokens.css">
//   <script type="module" src="/assets/ap-controls.js"></script>
//
// What it does (design guide, DESIGN_GUIDE_SPEC.md sections 1 and 6):
//
// * Runs the action phases of every control that has `data-ap-control` and
//   `data-ap-action`: rest → pending → busy → success or error → rest, with
//   the revert of a value control after a failure. It writes
//   `data-ap-state`, `aria-busy`, `aria-invalid` and `aria-describedby`, and
//   dispatches `ap:pending`, `ap:busy`, `ap:progress`, `ap:success`,
//   `ap:error`, `ap:revert` and `ap:rest` (plus `ap:budget-exceeded` in debug).
// * Reads its timers from the motion tokens in CSS (`--ap-motion-delay-busy`,
//   `--ap-motion-hold-busy-min`, `--ap-motion-hold-success`), so no timing
//   number is written twice.
// * Never touches hover, pressed, focus or disabled: CSS draws those through
//   `:hover`, `:active`, `:focus-visible` and `:disabled` in one frame.
// * Keeps the effect registry: `data-ap-effect="name other"` names an
//   element's effects; an effect that needs script calls
//   `registerEffect(name, { attach(el, context), detach(el) })` once.
// * With `<html data-ap-debug>`, checks every transition against the timing
//   contract and prints one `[experience]` line per breach.
//
// It also loads `design-system.js`, the theme, disclosure, dialog and form
// behaviors this module grew out of, so one module tag brings everything.
import "./design-system.js";

const AP_PREFIX = "data-ap-";
const STATE_ATTRIBUTE = `${AP_PREFIX}state`;
const CONTROL_SELECTOR = `[${AP_PREFIX}control]`;
const ACTION_CONTROL_SELECTOR = `[${AP_PREFIX}control][${AP_PREFIX}action]`;
const EFFECT_ATTRIBUTE = `${AP_PREFIX}effect`;
const VALUE_CONTROLS = new Set(["toggle", "checkbox", "select", "slider"]);
const BUSY_STATES = new Set(["pending", "busy"]);

// The motion tokens the runtime reads, by CSS custom property name. The
// timers use the first three; effects read the rest through `motion()`.
const MOTION_TOKENS = Object.freeze({
  delayBusy: "--ap-motion-delay-busy",
  holdBusyMin: "--ap-motion-hold-busy-min",
  holdSuccess: "--ap-motion-hold-success",
  durationInstant: "--ap-motion-duration-instant",
  durationFast: "--ap-motion-duration-fast",
  durationBase: "--ap-motion-duration-base",
  durationSlow: "--ap-motion-duration-slow",
  durationReducedMotion: "--ap-motion-duration-reduced-motion",
  staggerStep: "--ap-motion-stagger-step",
  loopSpin: "--ap-motion-loop-spin",
  loopShimmer: "--ap-motion-loop-shimmer",
  loopPulse: "--ap-motion-loop-pulse",
  loopFlow: "--ap-motion-loop-flow",
  marqueePace: "--ap-motion-marquee-pace",
  springSmoothDuration: "--ap-motion-spring-smooth-duration",
  springSnappyDuration: "--ap-motion-spring-snappy-duration",
  springInteractiveDuration: "--ap-motion-spring-interactive-duration",
});

// The limits the debug checker holds each transition to. These are the
// contract's deadlines (spec 1.3) and budget classes (spec 1.5), not timers:
// nothing in the lifecycle waits on them.
const CONTRACT = Object.freeze({
  frameMs: 16,
  busyFirstPaintMs: 120,
  resultFirstPaintMs: 50,
  budgets: Object.freeze({
    instant: Object.freeze({ warnMs: 50, limitMs: 100 }),
    quick: Object.freeze({ warnMs: 1000, limitMs: 3000 }),
    long: Object.freeze({ warnMs: 3000, limitMs: 10000 }),
  }),
});

const reducedMotionQuery = globalThis.matchMedia?.("(prefers-reduced-motion: reduce)") ?? null;
const runs = new WeakMap();
const committedValues = new WeakMap();
const restTimers = new WeakMap();
let motionTokens = readMotionTokens();

// ---------------------------------------------------------------------------
// Motion tokens
// ---------------------------------------------------------------------------

function parseTime(raw) {
  const text = raw.trim();
  if (text.endsWith("ms")) return Number.parseFloat(text);
  if (text.endsWith("s")) return Number.parseFloat(text) * 1000;
  return Number.NaN;
}

/**
 * Reads the motion tokens from the computed style of `root` and returns them
 * in milliseconds. A token that is not defined reads as `NaN` and is named in
 * one console error, since the page then lacks `web_tokens.css`.
 */
export function readMotionTokens(root = document.documentElement) {
  const style = getComputedStyle(root);
  const tokens = {};
  const missing = [];
  for (const [name, property] of Object.entries(MOTION_TOKENS)) {
    const value = parseTime(style.getPropertyValue(property));
    tokens[name] = value;
    if (Number.isNaN(value)) missing.push(property);
  }
  if (missing.length > 0) {
    console.error(`[ap-controls] motion tokens missing (${missing.join(", ")}); load web_tokens.css before ap-controls.js`);
  }
  return Object.freeze(tokens);
}

/** Returns the motion tokens read at load (and again when Reduce Motion changes). */
export function motion() {
  return motionTokens;
}

/** Returns true when the person has asked for reduced motion. */
export function prefersReducedMotion() {
  return reducedMotionQuery?.matches ?? false;
}

function tokenDelay(value) {
  return Number.isNaN(value) ? 0 : value;
}

reducedMotionQuery?.addEventListener?.("change", () => {
  motionTokens = readMotionTokens();
});

// ---------------------------------------------------------------------------
// State transitions
// ---------------------------------------------------------------------------

/** Returns a control's lifecycle state: rest, pending, busy, success or error. */
export function controlState(el) {
  return el.getAttribute(STATE_ATTRIBUTE) || "rest";
}

function dispatch(el, name, detail) {
  el.dispatchEvent(new CustomEvent(`ap:${name}`, { bubbles: true, detail }));
}

function transition(el, to, run) {
  const from = controlState(el);
  const at = performance.now();
  if (to === "rest") {
    el.removeAttribute(STATE_ATTRIBUTE);
  } else {
    el.setAttribute(STATE_ATTRIBUTE, to);
  }
  // C6c row 79: the last outcome stays on the control (`data-ap-outcome`),
  // so its CSS can time the way back to rest by where it comes from (an
  // error returns within the timing table's 200 ms; a success over
  // duration-base).
  if (to === "success" || to === "error") el.setAttribute(`${AP_PREFIX}outcome`, to);
  if (to === "busy") {
    el.setAttribute("aria-busy", "true");
  } else {
    el.removeAttribute("aria-busy");
  }
  const detail = { from, to, at, elapsed: run ? at - run.triggerAt : 0 };
  dispatch(el, to, detail);
  if (debugChecker) debugChecker.observeTransition(el, from, to, at, run);
  return detail;
}

function controlKind(el) {
  return el.getAttribute(`${AP_PREFIX}control`) || "button";
}

function budgetClass(el) {
  const value = el.getAttribute(`${AP_PREFIX}budget`);
  return value === "instant" || value === "long" ? value : "quick";
}

function isOptimistic(el) {
  return el.getAttribute(`${AP_PREFIX}optimistic`) !== "false";
}

// ---------------------------------------------------------------------------
// Values of value controls
// ---------------------------------------------------------------------------

function readValue(el) {
  if (el instanceof HTMLInputElement && (el.type === "checkbox" || el.type === "radio")) return el.checked;
  if (el instanceof HTMLButtonElement && el.hasAttribute("aria-pressed")) return el.getAttribute("aria-pressed") === "true";
  if ("value" in el) return el.value;
  return null;
}

function writeValue(el, value) {
  if (el instanceof HTMLInputElement && (el.type === "checkbox" || el.type === "radio")) {
    el.checked = value === true;
  } else if (el instanceof HTMLButtonElement && el.hasAttribute("aria-pressed")) {
    el.setAttribute("aria-pressed", String(value === true));
  } else if ("value" in el) {
    el.value = value;
  }
  // C6c row 62: an expressive slider redraws at the value written back.
  if (el.matches?.(EXPRESSIVE_SLIDER_INPUT)) showSliderValue(el);
}

function initialValue(el) {
  if (el instanceof HTMLInputElement && (el.type === "checkbox" || el.type === "radio")) return el.defaultChecked;
  if (el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement) return el.defaultValue;
  if (el instanceof HTMLSelectElement) {
    const option = Array.from(el.options).find((candidate) => candidate.defaultSelected) ?? el.options[0];
    return option ? option.value : "";
  }
  return readValue(el);
}

function committedValue(el) {
  return committedValues.has(el) ? committedValues.get(el) : initialValue(el);
}

// ---------------------------------------------------------------------------
// Error messages
// ---------------------------------------------------------------------------

let messageCounter = 0;

function messageElementFor(el) {
  const targetId = el.getAttribute(`${AP_PREFIX}error-for`);
  if (targetId) {
    const target = document.getElementById(targetId);
    if (target) return target;
  }
  const existingId = el.dataset.apMessageId;
  const existing = existingId ? document.getElementById(existingId) : null;
  if (existing) return existing;
  messageCounter += 1;
  const message = document.createElement("p");
  message.id = `ap-control-message-${messageCounter}`;
  message.className = "ap-control-message";
  message.setAttribute("role", "alert");
  message.hidden = true;
  el.dataset.apMessageId = message.id;
  const anchor = el.closest("label") ?? el;
  anchor.insertAdjacentElement("afterend", message);
  return message;
}

function describedByList(el) {
  return (el.getAttribute("aria-describedby") || "").split(/\s+/).filter(Boolean);
}

function showError(el, text) {
  const message = messageElementFor(el);
  message.textContent = text || "That did not work. Try again.";
  message.hidden = false;
  const list = describedByList(el);
  if (!list.includes(message.id)) list.push(message.id);
  el.setAttribute("aria-describedby", list.join(" "));
  el.setAttribute("aria-invalid", "true");
}

function clearError(el) {
  el.removeAttribute("aria-invalid");
  const id = el.getAttribute(`${AP_PREFIX}error-for`) || el.dataset.apMessageId;
  if (!id) return;
  const list = describedByList(el).filter((entry) => entry !== id);
  if (list.length > 0) {
    el.setAttribute("aria-describedby", list.join(" "));
  } else {
    el.removeAttribute("aria-describedby");
  }
  const message = document.getElementById(id);
  if (message) {
    message.textContent = "";
    message.hidden = true;
  }
}

// ---------------------------------------------------------------------------
// The action lifecycle
// ---------------------------------------------------------------------------

function cancelRestTimer(el) {
  const timer = restTimers.get(el);
  if (timer !== undefined) {
    clearTimeout(timer);
    restTimers.delete(el);
  }
}

// Brings a control in success or error back to rest before a new
// interaction, so each tap starts from rest.
function settleForNewInteraction(el) {
  const state = controlState(el);
  if (state === "success") {
    cancelRestTimer(el);
    transition(el, "rest", null);
  } else if (state === "error") {
    clearError(el);
    transition(el, "rest", null);
  }
}

function wait(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function postAction(el, run) {
  const url = el.getAttribute(`${AP_PREFIX}action`);
  const method = (el.getAttribute(`${AP_PREFIX}method`) || "post").toUpperCase();
  const body = VALUE_CONTROLS.has(run.kind) || run.kind === "text-field" ? { value: run.next } : {};
  try {
    const response = await fetch(url, {
      method,
      credentials: "same-origin",
      headers: { "Accept": "application/json", "Content-Type": "application/json" },
      body: method === "GET" ? undefined : JSON.stringify(body),
    });
    let payload = {};
    try {
      payload = await response.json();
    } catch {
      payload = {};
    }
    const outcome = payload.outcome === "failure" || (!response.ok && payload.outcome === undefined) ? "failure" : "success";
    return { outcome, message: typeof payload.message === "string" ? payload.message : "" };
  } catch {
    return { outcome: "failure", message: "Could not reach the server." };
  }
}

async function runAction(el, triggerEvent) {
  const kind = controlKind(el);
  const isValueControl = VALUE_CONTROLS.has(kind);
  const run = {
    kind,
    budget: budgetClass(el),
    triggerAt: triggerEvent.timeStamp,
    workStartedAt: performance.now(),
    workEndedAt: null,
    busyShownAt: null,
    previous: isValueControl ? committedValue(el) : null,
    next: isValueControl || kind === "text-field" ? readValue(el) : null,
  };
  runs.set(el, run);

  // A value control without `data-ap-optimistic` keeps its old value on
  // screen until the server agrees.
  if (isValueControl && !isOptimistic(el)) writeValue(el, run.previous);

  transition(el, "pending", run);
  const busyTimer = run.budget === "instant"
    ? null
    : setTimeout(() => {
      if (controlState(el) !== "pending") return;
      run.busyShownAt = transition(el, "busy", run).at;
    }, tokenDelay(motionTokens.delayBusy));

  const result = await postAction(el, run);
  run.workEndedAt = performance.now();
  if (busyTimer !== null) clearTimeout(busyTimer);
  if (debugChecker) debugChecker.observeWork(el, run);

  // Once busy shows, it stays at least `hold-busy-min`, so a spinner never
  // flashes for one frame.
  if (run.busyShownAt !== null) {
    const holdUntil = run.busyShownAt + tokenDelay(motionTokens.holdBusyMin);
    while (performance.now() < holdUntil) await wait(holdUntil - performance.now());
  }
  run.resultDueAt = performance.now();

  if (result.outcome === "failure") {
    if (isValueControl && isOptimistic(el)) {
      writeValue(el, run.previous);
      const at = performance.now();
      dispatch(el, "revert", { from: controlState(el), to: "error", at, elapsed: at - run.triggerAt, value: run.previous });
    }
    showError(el, result.message);
    transition(el, "error", run);
  } else {
    if (isValueControl) {
      if (!isOptimistic(el)) writeValue(el, run.next);
      committedValues.set(el, run.next);
    }
    transition(el, "success", run);
    restTimers.set(el, setTimeout(() => {
      restTimers.delete(el);
      if (controlState(el) === "success") transition(el, "rest", run);
    }, tokenDelay(motionTokens.holdSuccess)));
  }
  runs.delete(el);
}

/**
 * Reports progress for a `data-ap-budget="long"` action: sets
 * `--ap-progress` on the control and dispatches `ap:progress`.
 */
export function reportProgress(el, fraction) {
  const clamped = Math.min(Math.max(fraction, 0), 1);
  el.style.setProperty("--ap-progress", String(clamped));
  const run = runs.get(el);
  const at = performance.now();
  dispatch(el, "progress", { from: controlState(el), to: controlState(el), at, elapsed: run ? at - run.triggerAt : 0, fraction: clamped });
  if (debugChecker && run) run.reportedProgress = true;
}

function actionControlFrom(target) {
  return target instanceof Element ? target.closest(ACTION_CONTROL_SELECTOR) : null;
}

function triggersOnChange(el) {
  return el instanceof HTMLInputElement || el instanceof HTMLSelectElement || el instanceof HTMLTextAreaElement;
}

// Remember the committed value before the person changes it, and bring a
// finished control back to rest when a new interaction starts.
function onInteractionStart(event) {
  const el = actionControlFrom(event.target);
  if (!el) return;
  if (BUSY_STATES.has(controlState(el))) {
    // A further tap while pending or busy is dropped, as on native.
    if (event.type === "pointerdown" || (event.type === "keydown" && event.key !== "Tab")) {
      event.preventDefault();
      event.stopImmediatePropagation();
    }
    return;
  }
  if (!committedValues.has(el) && VALUE_CONTROLS.has(controlKind(el))) committedValues.set(el, readValue(el));
  settleForNewInteraction(el);
}

function onClick(event) {
  const el = actionControlFrom(event.target);
  if (!el) return;
  if (BUSY_STATES.has(controlState(el))) {
    event.preventDefault();
    event.stopImmediatePropagation();
    return;
  }
  if (triggersOnChange(el) || el.disabled) return;
  if (el instanceof HTMLButtonElement && el.hasAttribute("aria-pressed") && VALUE_CONTROLS.has(controlKind(el))) {
    if (!committedValues.has(el)) committedValues.set(el, readValue(el));
    el.setAttribute("aria-pressed", String(el.getAttribute("aria-pressed") !== "true"));
  }
  if (el instanceof HTMLAnchorElement || el.getAttribute("href")) event.preventDefault();
  settleForNewInteraction(el);
  runAction(el, event);
}

function onChange(event) {
  const el = actionControlFrom(event.target);
  if (!el || !triggersOnChange(el)) return;
  if (BUSY_STATES.has(controlState(el))) {
    // The change is dropped, so the control shows the value in flight again.
    const run = runs.get(el);
    if (run && VALUE_CONTROLS.has(run.kind)) writeValue(el, isOptimistic(el) ? run.next : run.previous);
    return;
  }
  settleForNewInteraction(el);
  runAction(el, event);
}

function onInput(event) {
  const el = actionControlFrom(event.target);
  if (el && controlState(el) === "error") settleForNewInteraction(el);
}

document.addEventListener("pointerdown", onInteractionStart, true);
document.addEventListener("keydown", onInteractionStart, true);
document.addEventListener("click", onClick, true);
document.addEventListener("change", onChange);
document.addEventListener("input", onInput);

// ---------------------------------------------------------------------------
// C6c row 62: expressive slider
// ---------------------------------------------------------------------------
//
// The expressive slider draws its tracks and handle from one custom property
// on its wrapper, `--ap-slider-value` (a percentage). The range input laid
// over them copies its value there on every `input` event (the drag follows
// the pointer one to one) and whenever the lifecycle writes a value back
// (`writeValue`: the revert after a failure, or a change dropped while
// busy). CSS picks each move's curve: none while dragging, spring-smooth for
// the revert in the error state.

const EXPRESSIVE_SLIDER_INPUT = "[data-ap-slider-style] > input[type=\"range\"]";

function showSliderValue(input) {
  const min = Number(input.min || 0);
  const max = Number(input.max || 100);
  const fraction = max > min ? Math.min(Math.max((Number(input.value) - min) / (max - min), 0), 1) : 0;
  input.parentElement.style.setProperty("--ap-slider-value", `${Number((fraction * 100).toFixed(3))}%`);
}

document.addEventListener("input", (event) => {
  if (event.target instanceof HTMLInputElement && event.target.matches(EXPRESSIVE_SLIDER_INPUT)) showSliderValue(event.target);
});

// ---------------------------------------------------------------------------
// The effect registry
// ---------------------------------------------------------------------------

const effects = new Map();
const attachedEffects = new WeakMap();

function effectNames(el) {
  return new Set((el.getAttribute(EFFECT_ATTRIBUTE) || "").split(/\s+/).filter(Boolean));
}

function effectContext() {
  return { motion: motionTokens, reducedMotion: prefersReducedMotion() };
}

function attachEffect(el, name) {
  const effect = effects.get(name);
  if (!effect) return;
  let attached = attachedEffects.get(el);
  if (!attached) {
    attached = new Set();
    attachedEffects.set(el, attached);
  }
  if (attached.has(name)) return;
  attached.add(name);
  try {
    effect.attach(el, effectContext());
  } catch (error) {
    console.error(`[ap-controls] effect "${name}" failed to attach`, error);
  }
}

function detachEffect(el, name) {
  const attached = attachedEffects.get(el);
  if (!attached || !attached.has(name)) return;
  attached.delete(name);
  const effect = effects.get(name);
  try {
    effect?.detach?.(el);
  } catch (error) {
    console.error(`[ap-controls] effect "${name}" failed to detach`, error);
  }
}

function syncEffects(el) {
  const wanted = effectNames(el);
  const attached = attachedEffects.get(el);
  if (attached) {
    for (const name of Array.from(attached)) {
      if (!wanted.has(name) || !el.isConnected) detachEffect(el, name);
    }
  }
  if (!el.isConnected) return;
  for (const name of wanted) attachEffect(el, name);
}

function effectElementsIn(node) {
  if (!(node instanceof Element)) return [];
  const found = Array.from(node.querySelectorAll(`[${EFFECT_ATTRIBUTE}]`));
  if (node.hasAttribute(EFFECT_ATTRIBUTE)) found.unshift(node);
  return found;
}

function detachSubtree(node) {
  if (!(node instanceof Element) || node.isConnected) return;
  const elements = [node, ...node.querySelectorAll("*")];
  for (const el of elements) {
    const attached = attachedEffects.get(el);
    if (attached) for (const name of Array.from(attached)) detachEffect(el, name);
  }
}

/**
 * Registers an effect that needs script. `attach(el, context)` runs once for
 * each element whose `data-ap-effect` names the effect, when it appears;
 * `detach(el)` runs when it leaves or drops the name. `context` carries the
 * motion tokens and whether Reduce Motion is on. CSS-only effects need no
 * registration.
 */
export function registerEffect(name, effect) {
  if (typeof name !== "string" || !/^[a-z][a-z0-9-]*$/.test(name)) {
    throw new TypeError(`registerEffect: "${name}" is not a valid effect name (lowercase letters, digits and dashes)`);
  }
  if (!effect || typeof effect.attach !== "function") {
    throw new TypeError(`registerEffect: effect "${name}" needs an attach(el, context) function`);
  }
  if (effects.has(name)) {
    throw new Error(`registerEffect: effect "${name}" is already registered`);
  }
  effects.set(name, effect);
  for (const el of document.querySelectorAll(`[${EFFECT_ATTRIBUTE}~="${name}"]`)) attachEffect(el, name);
}

/** Removes a registered effect and detaches it from every element. */
export function unregisterEffect(name) {
  if (!effects.has(name)) return;
  for (const el of document.querySelectorAll(`[${EFFECT_ATTRIBUTE}]`)) detachEffect(el, name);
  effects.delete(name);
}

const effectObserver = new MutationObserver((mutations) => {
  for (const mutation of mutations) {
    if (mutation.type === "attributes") {
      if (mutation.target instanceof Element) syncEffects(mutation.target);
      continue;
    }
    for (const node of mutation.removedNodes) detachSubtree(node);
    for (const node of mutation.addedNodes) for (const el of effectElementsIn(node)) syncEffects(el);
  }
});
effectObserver.observe(document.documentElement, {
  subtree: true,
  childList: true,
  attributes: true,
  attributeFilter: [EFFECT_ATTRIBUTE],
});

// ---------------------------------------------------------------------------
// Scroll progress fallback
// ---------------------------------------------------------------------------

const scrollTimelineSupported = globalThis.CSS?.supports?.("animation-timeline: scroll()") ?? false;
const scrollTracked = new Set();
let scrollFramePending = false;

function writeScrollProgress() {
  scrollFramePending = false;
  const root = document.documentElement;
  const scrollable = root.scrollHeight - root.clientHeight;
  root.style.setProperty("--ap-scroll-progress", String(scrollable > 0 ? root.scrollTop / scrollable : 0));
  const viewport = root.clientHeight;
  for (const el of scrollTracked) {
    const rect = el.getBoundingClientRect();
    const progress = (viewport - rect.top) / (viewport + rect.height);
    el.style.setProperty("--ap-view-progress", String(Math.min(Math.max(progress, 0), 1)));
  }
}

function onScroll() {
  if (scrollFramePending) return;
  scrollFramePending = true;
  requestAnimationFrame(writeScrollProgress);
}

/**
 * Keeps `--ap-scroll-progress` (on `<html>`) and `--ap-view-progress` (on
 * `el`) current where the browser has no `animation-timeline: scroll()`.
 * One passive scroll listener serves every tracked element, inside
 * `requestAnimationFrame`. Returns a function that stops tracking `el`.
 * Where scroll timelines exist it does nothing: CSS runs the effect off the
 * main thread.
 */
export function trackScrollProgress(el) {
  if (scrollTimelineSupported) return () => {};
  if (scrollTracked.size === 0) globalThis.addEventListener("scroll", onScroll, { passive: true });
  scrollTracked.add(el);
  onScroll();
  return () => {
    scrollTracked.delete(el);
    if (scrollTracked.size === 0) globalThis.removeEventListener("scroll", onScroll);
  };
}

// ---------------------------------------------------------------------------
// The debug checker (<html data-ap-debug>)
// ---------------------------------------------------------------------------

function controlName(el) {
  return el.id || el.getAttribute("aria-label") || el.textContent.trim().slice(0, 40) || el.tagName.toLowerCase();
}

// Resolves after the next frame has been presented: the rAF callback runs
// before the frame paints, and the message task after it.
function afterNextPaint() {
  return new Promise((resolve) => {
    requestAnimationFrame(() => {
      const channel = new MessageChannel();
      channel.port1.onmessage = () => resolve(performance.now());
      channel.port2.postMessage(null);
    });
  });
}

function createDebugChecker() {
  const records = [];
  const longFrames = [];
  const slowEvents = [];
  const RECORD_LIMIT = 512;

  function push(list, entry) {
    list.push(entry);
    if (list.length > RECORD_LIMIT) list.shift();
  }

  function mainThreadCause(from, to) {
    const overlapping = longFrames.filter((frame) => frame.startTime < to && frame.startTime + frame.duration > from);
    if (overlapping.length === 0) return "";
    const blocking = overlapping.reduce((sum, frame) => sum + (frame.blockingDuration ?? 0), 0);
    const script = overlapping.flatMap((frame) => frame.scripts ?? []).sort((a, b) => b.duration - a.duration)[0];
    const where = script ? ` in ${script.sourceFunctionName || script.invoker || "script"}` : "";
    return ` Main thread busy ${Math.round(blocking)} ms${where}.`;
  }

  // Draws the breach on the control: a red outline that fades over
  // `duration-slow` on the ease-out curve, or holds for the reduced-motion
  // cross-fade when Reduce Motion is on. `<html data-ap-debug="console">`
  // prints the line alone.
  function flash(el) {
    if (document.documentElement.getAttribute(`${AP_PREFIX}debug`) === "console") return;
    const tokens = motion();
    const reduced = prefersReducedMotion();
    const duration = tokenDelay(reduced ? tokens.durationReducedMotion : tokens.durationSlow);
    const easing = getComputedStyle(document.documentElement).getPropertyValue("--ap-motion-ease-out").trim() || "linear";
    const ring = { outline: "2px solid rgb(220 38 38)", outlineOffset: "2px" };
    el.animate(reduced ? [ring, ring] : [ring, { ...ring, outline: "2px solid transparent" }], { duration, easing });
  }

  function report(el, line, detail) {
    console.warn(`[experience] ${controlName(el)} (${controlKind(el)}) ${line}`);
    flash(el);
    dispatch(el, "budget-exceeded", detail);
  }

  function observeTransition(el, from, to, at, run) {
    const record = {
      control: controlName(el),
      kind: controlKind(el),
      from,
      to,
      at,
      triggerAt: run?.triggerAt ?? null,
      workStartedAt: run?.workStartedAt ?? null,
      workEndedAt: run?.workEndedAt ?? null,
      resultDueAt: run?.resultDueAt ?? null,
      firstPaintAt: null,
    };
    push(records, record);
    afterNextPaint().then((paintedAt) => {
      record.firstPaintAt = paintedAt;
      if (!run) return;
      if (to === "pending") {
        const handled = at - run.triggerAt;
        if (handled > CONTRACT.frameMs) {
          report(el, `${from} → pending: action started ${Math.round(handled)} ms after the input (budget ${CONTRACT.frameMs} ms).${mainThreadCause(run.triggerAt, at)}`, { from, to, at, elapsed: handled, budget: CONTRACT.frameMs });
        }
      } else if (to === "busy") {
        const shown = paintedAt - run.triggerAt;
        if (shown > CONTRACT.busyFirstPaintMs) {
          report(el, `pending → busy: busy on screen ${Math.round(shown)} ms after the input (budget ${CONTRACT.busyFirstPaintMs} ms).${mainThreadCause(run.triggerAt, paintedAt)}`, { from, to, at, elapsed: shown, budget: CONTRACT.busyFirstPaintMs });
        }
      } else if ((to === "success" || to === "error") && run.resultDueAt) {
        const shown = paintedAt - run.resultDueAt;
        if (shown > CONTRACT.resultFirstPaintMs) {
          report(el, `${from} → ${to}: result on screen ${Math.round(shown)} ms after the work ended (budget ${CONTRACT.resultFirstPaintMs} ms).${mainThreadCause(run.resultDueAt, paintedAt)}`, { from, to, at, elapsed: shown, budget: CONTRACT.resultFirstPaintMs });
        }
      }
    });
  }

  function observeWork(el, run) {
    const budget = CONTRACT.budgets[run.budget];
    const worked = run.workEndedAt - run.workStartedAt;
    if (worked > budget.limitMs) {
      report(el, `${run.budget} action ran ${Math.round(worked)} ms (limit ${budget.limitMs} ms).`, { from: "busy", to: "busy", at: run.workEndedAt, elapsed: worked, budget: budget.limitMs });
    } else if (run.budget === "long" && worked > budget.warnMs && !run.reportedProgress) {
      report(el, `long action ran ${Math.round(worked)} ms without reporting progress (warn at ${budget.warnMs} ms).`, { from: "busy", to: "busy", at: run.workEndedAt, elapsed: worked, budget: budget.warnMs });
    } else if (worked > budget.warnMs) {
      console.warn(`[experience] ${controlName(el)} (${controlKind(el)}) ${run.budget} action ran ${Math.round(worked)} ms (target ${budget.warnMs} ms).`);
    }
  }

  if (typeof PerformanceObserver === "function") {
    const supported = PerformanceObserver.supportedEntryTypes ?? [];
    if (supported.includes("event")) {
      new PerformanceObserver((list) => {
        for (const entry of list.getEntries()) {
          const control = entry.target instanceof Element ? entry.target.closest(CONTROL_SELECTOR) : null;
          if (!control) continue;
          push(slowEvents, { control: controlName(control), name: entry.name, startTime: entry.startTime, duration: entry.duration });
          // Event Timing rounds to 8 ms and counts until the frame is
          // presented, so an input answered in the next frame reads 16 to
          // 32 ms. Past two frames, the next frame was missed.
          if (entry.duration > CONTRACT.frameMs * 2) {
            console.warn(`[experience] ${controlName(control)} (${controlKind(control)}) ${entry.name}: next paint ${Math.round(entry.duration)} ms after the input (budget: the next frame).${mainThreadCause(entry.startTime, entry.startTime + entry.duration)}`);
            flash(control);
          }
        }
      }).observe({ type: "event", durationThreshold: CONTRACT.frameMs, buffered: true });
    }
    if (supported.includes("long-animation-frame")) {
      new PerformanceObserver((list) => {
        for (const entry of list.getEntries()) push(longFrames, entry);
      }).observe({ type: "long-animation-frame", buffered: true });
    }
  }

  return { records, longFrames, slowEvents, observeTransition, observeWork, contract: CONTRACT };
}

const debugChecker = document.documentElement.hasAttribute(`${AP_PREFIX}debug`) ? createDebugChecker() : null;

// ---------------------------------------------------------------------------
// Core effects that need a little script (BUILD_PLAN C4)
// ---------------------------------------------------------------------------
//
// ap-effects.css draws every core effect. Three need script, and none of it
// runs per frame: it runs when the element appears, when its children
// change, or when it is resized.

const MARQUEE_PACE_POINTS = 100;
const childIndexObservers = new WeakMap();
const marqueeObservers = new WeakMap();

function indexChildren(el) {
  Array.from(el.children).forEach((child, index) => child.style.setProperty("--ap-stagger-index", String(index)));
}

// staggered-entrance: each child's index, for browsers without
// `sibling-index()`; CSS multiplies it by the stagger-step token.
registerEffect("staggered-entrance", {
  attach(el) {
    indexChildren(el);
    const observer = new MutationObserver(() => indexChildren(el));
    observer.observe(el, { childList: true });
    childIndexObservers.set(el, observer);
  },
  detach(el) {
    childIndexObservers.get(el)?.disconnect();
    childIndexObservers.delete(el);
  },
});

// marquee-scroll: the strip moves 100 points per `marquee-pace`, so its
// loop lasts one copy's width (half the strip) at that pace.
registerEffect("marquee-scroll", {
  attach(el) {
    const setDuration = () => {
      const copyWidth = el.scrollWidth / 2;
      const pace = tokenDelay(motionTokens.marqueePace);
      if (copyWidth > 0 && pace > 0) el.style.setProperty("--ap-marquee-duration", `${Math.round((copyWidth / MARQUEE_PACE_POINTS) * pace)}ms`);
    };
    setDuration();
    if (typeof ResizeObserver === "function") {
      const observer = new ResizeObserver(setDuration);
      observer.observe(el);
      marqueeObservers.set(el, observer);
    }
  },
  detach(el) {
    marqueeObservers.get(el)?.disconnect();
    marqueeObservers.delete(el);
  },
});

// dot-ring: an element the renderer did not fill gets its dots here.
registerEffect("dot-ring", {
  attach(el) {
    if (el.querySelector(":scope > .ap-dot-ring__dot")) return;
    const count = Number.parseInt(getComputedStyle(el).getPropertyValue("--ap-dot-count"), 10) || 8;
    if (!el.style.getPropertyValue("--ap-ring-size")) el.style.setProperty("--ap-ring-size", `${el.clientWidth}px`);
    for (let index = 0; index < count; index += 1) {
      const dot = document.createElement("span");
      dot.className = "ap-dot-ring__dot";
      dot.dataset.apGenerated = "";
      // A spinner carries meaning, so each dot keeps turning under Reduce
      // Motion (design guide 1.6); the base layer's mark covers only the
      // element it is on, never its contents.
      dot.dataset.apReducedMotion = "continue";
      dot.style.setProperty("--ap-dot-index", String(index));
      el.append(dot);
    }
  },
  detach(el) {
    for (const dot of el.querySelectorAll(":scope > .ap-dot-ring__dot[data-ap-generated]")) dot.remove();
  },
});

// ---------------------------------------------------------------------------
// Digit roll and the stepper
// ---------------------------------------------------------------------------
//
// `data-ap-effect="digit-roll"` rolls the characters of an element's text
// that change, like the wheels of a lock (UI::Effects::DigitRoll, survey
// rows 09 and 32). Set the element's `textContent` and the changed
// characters roll: up when the number grows and down when it shrinks, or
// always one way with `--ap-roll-direction: up | down`. Characters are
// matched from the right. The real text stays in the element for screen
// readers; the rolling copy is hidden from them. The move plays
// `spring-snappy` on `transform` and `opacity` only (the compositor runs
// it); under Reduce Motion the changed characters cross-fade over 100 ms.
//
// The stepper (`data-ap-stepper`) steps its value between `data-ap-min` and
// `data-ap-max` by `data-ap-step`, shows it in its `digit-roll` output, and
// dispatches `ap:change` with the new value. Its output rolls the way the
// button pressed points, the new digit leaning in from that button's side.

const ROLL_TILT_DEGREES = 70;
const ROLL_LEAN_EM = 0.28;
const rollStates = new WeakMap();

function rollDirection(el) {
  const value = getComputedStyle(el).getPropertyValue("--ap-roll-direction").trim();
  return value === "up" || value === "down" ? value : "follow";
}

function numberIn(text) {
  let digits = "";
  for (const character of text) {
    if (character >= "0" && character <= "9") digits += character;
    else if (character === "." || (character === "-" && digits === "")) digits += character;
  }
  const value = Number.parseFloat(digits);
  return Number.isNaN(value) ? null : value;
}

function rollSlot(character) {
  const slot = document.createElement("span");
  slot.setAttribute("data-ap-roll-slot", "");
  const glyph = document.createElement("span");
  glyph.textContent = character;
  slot.append(glyph);
  return slot;
}

function renderRoll(el, state, text) {
  state.writing = true;
  const reader = document.createElement("span");
  reader.setAttribute("data-ap-roll-text", "");
  reader.textContent = text;
  const line = document.createElement("span");
  line.setAttribute("data-ap-roll-line", "");
  line.setAttribute("aria-hidden", "true");
  for (const character of text) line.append(rollSlot(character));
  el.replaceChildren(reader, line);
  state.text = text;
  state.reader = reader;
  state.line = line;
  state.observer.takeRecords();
  state.writing = false;
}

// Changes the roll's own nodes without the observer taking them for a new
// text set by the page.
function quietly(state, change) {
  state.writing = true;
  change();
  state.observer.takeRecords();
  state.writing = false;
}

function animateGlyph(glyph, keyframes, reduced, tokens) {
  const easing = reduced
    ? "linear"
    : getComputedStyle(document.documentElement).getPropertyValue("--ap-motion-spring-snappy").trim() || "ease-out";
  const duration = tokenDelay(reduced ? tokens.durationReducedMotion : tokens.springSnappyDuration);
  return glyph.animate(keyframes, { duration, easing, fill: "backwards" });
}

/**
 * Rolls `el` (an element with the `digit-roll` effect) to `text`. `upward`
 * picks the roll (null reads the numbers and `--ap-roll-direction`); `side`
 * leans the new character in from the leading (-1) or trailing (1) side.
 */
export function rollText(el, text, { upward = null, side = 0 } = {}) {
  const state = rollStates.get(el);
  if (!state) {
    el.textContent = text;
    return;
  }
  const oldText = state.text;
  if (text === oldText) return;
  const direction = rollDirection(el);
  let goesUp = upward;
  if (goesUp === null) {
    const before = numberIn(oldText);
    const after = numberIn(text);
    goesUp = before === null || after === null ? true : after >= before;
  }
  if (direction === "up") goesUp = true;
  if (direction === "down") goesUp = false;

  // Slots still closing from an earlier change keep closing; the new text
  // is matched against the open slots only.
  const closing = Array.from(state.line.children).filter((slot) => slot.hasAttribute("data-ap-roll-closing"));
  const oldSlots = Array.from(state.line.children).filter((slot) => !slot.hasAttribute("data-ap-roll-closing"));
  const oldCharacters = Array.from(oldText);
  const newCharacters = Array.from(text);
  const offset = newCharacters.length - oldCharacters.length;
  const reduced = prefersReducedMotion();
  const tokens = motion();
  const sign = goesUp ? 1 : -1;
  const lean = ROLL_LEAN_EM * side;
  const enter = reduced
    ? [{ opacity: 0 }, { opacity: 1 }]
    : [
      { transform: `translate(${lean}em, ${sign * 100}%) rotateX(${-sign * ROLL_TILT_DEGREES}deg)`, opacity: 0 },
      { transform: "none", opacity: 1 },
    ];
  const exit = reduced
    ? [{ opacity: 1 }, { opacity: 0 }]
    : [
      { transform: "none", opacity: 1 },
      { transform: `translate(${-lean}em, ${-sign * 100}%) rotateX(${sign * ROLL_TILT_DEGREES}deg)`, opacity: 0 },
    ];

  state.writing = true;
  state.reader.textContent = text;
  const newSlots = newCharacters.map((character, index) => {
    const oldIndex = index - offset;
    const kept = oldIndex >= 0 && oldIndex < oldSlots.length && oldCharacters[oldIndex] === character;
    if (kept) return oldSlots[oldIndex];
    const slot = oldIndex >= 0 && oldIndex < oldSlots.length ? oldSlots[oldIndex] : rollSlot("");
    const outgoing = slot.lastElementChild;
    const glyph = document.createElement("span");
    glyph.textContent = character;
    slot.append(glyph);
    animateGlyph(glyph, enter, reduced, tokens);
    if (outgoing && outgoing.textContent !== "") {
      outgoing.setAttribute("data-ap-roll-leaving", "");
      const drop = () => quietly(state, () => outgoing.remove());
      animateGlyph(outgoing, exit, reduced, tokens).finished.then(drop, drop);
    } else if (outgoing) {
      outgoing.remove();
    }
    return slot;
  });
  // Characters the new text no longer has leave, then their slots close.
  const dropped = oldSlots.filter((slot) => !newSlots.includes(slot));
  for (const slot of dropped) {
    const glyph = slot.lastElementChild;
    slot.setAttribute("data-ap-roll-closing", "");
    if (glyph) {
      const close = () => quietly(state, () => slot.remove());
      animateGlyph(glyph, exit, reduced, tokens).finished.then(close, close);
    } else {
      slot.remove();
    }
  }
  // A leaving slot keeps its place on the leading side while it closes.
  state.line.replaceChildren(...closing, ...dropped, ...newSlots);
  state.text = text;
  state.observer.takeRecords();
  state.writing = false;
}

registerEffect("digit-roll", {
  attach(el) {
    const state = { text: "", reader: null, line: null, writing: false, observer: null };
    state.observer = new MutationObserver(() => {
      if (state.writing) return;
      // Someone set the element's text: roll from the old text to it.
      const text = el.textContent;
      renderRoll(el, state, state.text);
      rollText(el, text);
    });
    rollStates.set(el, state);
    renderRoll(el, state, el.textContent);
    state.observer.observe(el, { childList: true, characterData: true, subtree: true });
  },
  detach(el) {
    const state = rollStates.get(el);
    if (!state) return;
    state.observer.disconnect();
    rollStates.delete(el);
    el.textContent = state.text;
  },
});

function stepperNumber(el, name, fallback) {
  const value = Number.parseFloat(el.getAttribute(`${AP_PREFIX}${name}`) ?? "");
  return Number.isNaN(value) ? fallback : value;
}

function stepperDecimals(step) {
  let places = 0;
  let scaled = step;
  while (places < 3 && Math.abs(Math.round(scaled) - scaled) > 1e-9) {
    places += 1;
    scaled *= 10;
  }
  return places;
}

function showStepperLimits(stepper, value) {
  const wraps = stepper.hasAttribute(`${AP_PREFIX}wraps`);
  const minimum = stepperNumber(stepper, "min", 0);
  const maximum = stepperNumber(stepper, "max", 100);
  const buttons = Array.from(stepper.querySelectorAll(`[${AP_PREFIX}step]`));
  const atLimit = new Map(buttons.map((button) => {
    const delta = Number.parseFloat(button.getAttribute(`${AP_PREFIX}step`));
    return [button, !wraps && (delta < 0 ? value <= minimum : value >= maximum)];
  }));
  // Enable first, then disable: a disabled button loses keyboard focus to
  // the page, so focus moves to a button that stays enabled before its
  // own button turns off (on a two-value range too).
  for (const button of buttons) if (!atLimit.get(button)) button.disabled = false;
  for (const button of buttons) {
    if (!atLimit.get(button)) continue;
    if (document.activeElement === button) buttons.find((other) => !atLimit.get(other))?.focus();
    button.disabled = true;
  }
}

/** Steps a `data-ap-stepper` by `direction` (1 or -1) steps. */
export function stepStepper(stepper, direction) {
  const minimum = stepperNumber(stepper, "min", 0);
  const maximum = stepperNumber(stepper, "max", 100);
  const step = stepperNumber(stepper, "step-size", 1);
  const value = stepperNumber(stepper, "value", minimum);
  const wraps = stepper.hasAttribute(`${AP_PREFIX}wraps`);
  const decimals = stepperDecimals(step);
  // Rounded to 10 places, so sums like 0.1 + 0.2 neither drift nor wrap a
  // step early, while steps finer than the shown places still move.
  let next = Number((value + step * direction).toFixed(Math.max(decimals, 10)));
  if (next > maximum) next = wraps ? minimum : maximum;
  if (next < minimum) next = wraps ? maximum : minimum;
  if (next === value) return;
  const text = decimals === 0 ? String(Math.round(next)) : next.toFixed(decimals);
  stepper.setAttribute(`${AP_PREFIX}value`, String(next));
  showStepperLimits(stepper, next);
  const output = stepper.querySelector(`[${AP_PREFIX}stepper-value]`);
  if (output) {
    const upward = direction > 0;
    if (rollStates.has(output)) {
      rollText(output, text, { upward, side: upward ? 1 : -1 });
    } else {
      output.textContent = text;
    }
  }
  stepper.dispatchEvent(new CustomEvent("ap:change", { bubbles: true, detail: { value: next, text } }));
}

document.addEventListener("click", (event) => {
  const button = event.target instanceof Element ? event.target.closest(`[${AP_PREFIX}step]`) : null;
  const stepper = button?.closest(`[${AP_PREFIX}stepper]`);
  if (!button || !stepper || button.disabled) return;
  stepStepper(stepper, Number.parseFloat(button.getAttribute(`${AP_PREFIX}step`)) < 0 ? -1 : 1);
});

for (const stepper of document.querySelectorAll(`[${AP_PREFIX}stepper]`)) {
  showStepperLimits(stepper, stepperNumber(stepper, "value", 0));
}

// ---------------------------------------------------------------------------
// The drawn check mark's revert
// ---------------------------------------------------------------------------

// The id of the undraw animation, which the latency lane reads.
const CHECK_REVERT_ANIMATION_ID = "ap-checkbox-revert";
// The id of the draw that takes over when the person taps during a revert.
const CHECK_REDRAW_ANIMATION_ID = "ap-checkbox-redraw";

// When a drawn checkbox turns to error (its action failed and its old value
// is back), the mark goes back from wherever it is over the whole
// `duration-slow` revert window on `ease-out`, so the person sees it go
// (still moving at 300 ms). A CSS transition cannot promise that: one that
// reverses a draw-in still running is shortened by the browser.
// The revert playing on each mark, so a new change can stop it.
const checkReverts = new WeakMap();

function checkMarkPath(input) {
  return input.parentElement?.querySelector("svg path") ?? null;
}

function revertCheckMark(input) {
  const path = checkMarkPath(input);
  if (!path || prefersReducedMotion()) return;
  const from = cancelCheckAnimation(path) ?? Number.parseFloat(getComputedStyle(path).strokeDashoffset);
  const to = input.checked ? 0 : 1;
  // Nothing to move: the mark is already where the old value puts it.
  if (Math.abs(from - to) < 0.001) {
    path.style.removeProperty("transition");
    return;
  }
  path.style.transition = "none";
  const easing = getComputedStyle(document.documentElement).getPropertyValue("--ap-motion-ease-out").trim() || "ease-out";
  const undraw = path.animate([{ strokeDashoffset: String(from) }, { strokeDashoffset: String(to) }], {
    duration: tokenDelay(motion().durationSlow),
    easing,
    id: CHECK_REVERT_ANIMATION_ID,
  });
  checkReverts.set(path, { animation: undraw, to });
  const settle = () => {
    if (checkReverts.get(path)?.animation !== undraw) return;
    checkReverts.delete(path);
    path.style.removeProperty("transition");
  };
  undraw.finished.then(settle, settle);
}

// Cancels the mark's revert or redraw, leaving the place it reached for
// the next animation to start from.
function cancelCheckAnimation(path) {
  const running = checkReverts.get(path);
  if (!running) return undefined;
  const reached = Number.parseFloat(getComputedStyle(path).strokeDashoffset);
  checkReverts.delete(path);
  running.animation.cancel();
  return reached;
}

// The box changed while its revert or redraw plays (the person tapped
// again, or the box left the error state). When the mark is already
// heading where the box now puts it, the animation keeps going (a press
// that clears the error keeps the whole revert window). Otherwise the
// mark is carried from the place it reached to the new value, as the CSS
// draw does: `spring-smooth` over `duration-base`. (Removing the
// animation would let the mark jump: the browser starts no transition
// from a canceled animation's position.)
function stopCheckRevert(input) {
  const path = checkMarkPath(input);
  const running = path ? checkReverts.get(path) : undefined;
  if (!path || !running) return;
  const to = input.checked ? 0 : 1;
  if (running.to === to) return;
  const from = Number.parseFloat(getComputedStyle(path).strokeDashoffset);
  cancelCheckAnimation(path);
  if (prefersReducedMotion() || Math.abs(from - to) < 0.001) {
    path.style.removeProperty("transition");
    return;
  }
  const easing = getComputedStyle(document.documentElement).getPropertyValue("--ap-motion-spring-smooth").trim() || "ease-out";
  const draw = path.animate([{ strokeDashoffset: String(from) }, { strokeDashoffset: String(to) }], {
    duration: tokenDelay(motion().durationBase),
    easing,
    id: CHECK_REDRAW_ANIMATION_ID,
  });
  checkReverts.set(path, { animation: draw, to });
  const settle = () => {
    if (checkReverts.get(path)?.animation !== draw) return;
    checkReverts.delete(path);
    path.style.removeProperty("transition");
  };
  draw.finished.then(settle, settle);
}

function isDrawnCheckbox(target) {
  return target instanceof HTMLInputElement && target.matches(`[${AP_PREFIX}checkbox-box] > input`);
}

new MutationObserver((records) => {
  for (const record of records) {
    const input = record.target;
    if (!isDrawnCheckbox(input)) continue;
    const isError = input.getAttribute("data-ap-state") === "error";
    if (isError && record.oldValue !== "error") revertCheckMark(input);
    if (!isError && record.oldValue === "error") stopCheckRevert(input);
  }
}).observe(document.documentElement, { subtree: true, attributes: true, attributeFilter: ["data-ap-state"], attributeOldValue: true });

document.addEventListener("change", (event) => {
  if (isDrawnCheckbox(event.target)) stopCheckRevert(event.target);
}, true);

// ---------------------------------------------------------------------------
// Avatar photos
// ---------------------------------------------------------------------------

// A UI::Avatar photo fades in over duration-fast once it has loaded, not
// when its element appears. Until it loads it carries
// data-ap-avatar-waiting, which the token CSS keeps transparent, so the
// initials show; a photo already loaded is left as it is.
const AVATAR_PHOTO = "img[data-ap-avatar-photo]";
const AVATAR_WAITING = `${AP_PREFIX}avatar-waiting`;

function watchAvatarPhoto(img) {
  if (img.hasAttribute(AVATAR_WAITING) || (img.complete && img.naturalWidth > 0)) return;
  img.setAttribute(AVATAR_WAITING, "");
  const loaded = () => img.removeAttribute(AVATAR_WAITING);
  img.addEventListener("load", loaded, { once: true });
  img.addEventListener("error", loaded, { once: true });
}

function avatarPhotosIn(node) {
  if (!(node instanceof Element)) return [];
  const photos = Array.from(node.querySelectorAll(AVATAR_PHOTO));
  if (node.matches(AVATAR_PHOTO)) photos.unshift(node);
  return photos;
}

new MutationObserver((mutations) => {
  for (const mutation of mutations) for (const node of mutation.addedNodes) avatarPhotosIn(node).forEach(watchAvatarPhoto);
}).observe(document.documentElement, { subtree: true, childList: true });

// ---------------------------------------------------------------------------
// Start
// ---------------------------------------------------------------------------

for (const el of document.querySelectorAll(`[${EFFECT_ATTRIBUTE}]`)) syncEffects(el);
for (const img of document.querySelectorAll(AVATAR_PHOTO)) watchAvatarPhoto(img);

const api = Object.freeze({
  registerEffect,
  unregisterEffect,
  reportProgress,
  readMotionTokens,
  motion,
  prefersReducedMotion,
  controlState,
  trackScrollProgress,
  rollText,
  stepStepper,
  debug: debugChecker,
});

// Classic scripts and test harnesses reach the same functions here.
globalThis.APControls = api;

export default api;
