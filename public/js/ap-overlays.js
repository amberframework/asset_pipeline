// ap-overlays.js: the script half of disclosure, overlays and toasts
// (BUILD_PLAN C6a). One ES module beside ap-controls.js, no build step:
//
//   <link rel="stylesheet" href="/assets/css/ap-overlays.css">
//   <script type="module" src="/assets/js/ap-overlays.js"></script>
//
// Everything that moves is CSS (ap-overlays.css). This module registers
// three effects with ap-controls.js:
//
// * "toast": the countdown of `data-ap-toast-dismiss-after` milliseconds,
//   paused while the pointer rests on the toast or the focus is inside it;
//   the exit (ease-in over duration-fast) on close, action or timeout.
//   `showToast(el)` presents a toast again. Each exit dispatches
//   `ap:toast-leave` with `detail.reason` ("close", "action" or "timeout").
// * "anchored": placement for tooltips, menus and popovers where the
//   browser has no CSS anchor positioning (`position-anchor`). The element
//   is put on its preferred side of its trigger, flipped when that side
//   does not fit, and kept inside the window with an 8 px margin. Where the
//   browser has anchor positioning this effect does nothing.
// * "share": the Web Share API from the click; where the browser has no
//   share sheet, the link is copied and the button says so. Canceling the
//   sheet returns to rest with no error look.
//
// The motion tokens are read once through ap-controls.js `motion()`, so no
// duration is written here.
import { registerEffect, motion, prefersReducedMotion } from "./ap-controls.js";

const VIEWPORT_MARGIN_PX = 8;
const FLOATING_GAP_PX = 6;

// ---------------------------------------------------------------------------
// Toast
// ---------------------------------------------------------------------------

const toasts = new WeakMap();

function toastRecord(el) {
  let record = toasts.get(el);
  if (!record) {
    record = { timer: 0, remainingMs: 0, startedAt: 0, pointerInside: false, focusInside: false, leaveTimer: 0, controller: null, restoreFrame: 0, pendingText: "" };
    toasts.set(el, record);
  }
  return record;
}

function dismissAfterMs(el) {
  const value = Number.parseInt(el.getAttribute("data-ap-toast-dismiss-after") || "0", 10);
  return Number.isFinite(value) && value > 0 ? value : 0;
}

function pausesOnHover(el) {
  return el.getAttribute("data-ap-toast-pauses-on-hover") !== "false";
}

function clearCountdown(record) {
  if (record.timer) clearTimeout(record.timer);
  record.timer = 0;
}

function runCountdown(el, record) {
  clearCountdown(record);
  if (record.remainingMs <= 0 || el.hidden) return;
  if (pausesOnHover(el) && (record.pointerInside || record.focusInside)) return;
  record.startedAt = performance.now();
  record.timer = setTimeout(() => leaveToast(el, "timeout"), record.remainingMs);
}

function pauseCountdown(el, record) {
  if (!record.timer) return;
  record.remainingMs = Math.max(0, record.remainingMs - (performance.now() - record.startedAt));
  clearCountdown(record);
  el.setAttribute("data-ap-toast-paused", "");
}

// Resumes only a countdown that pointer or focus actually paused: a toast
// that does not pause on hover, or one already leaving, keeps its timer.
function resumeCountdown(el, record) {
  if (!el.hasAttribute("data-ap-toast-paused")) return;
  if (record.pointerInside || record.focusInside) return;
  el.removeAttribute("data-ap-toast-paused");
  runCountdown(el, record);
}

/** Presents `el` (a `.ap-toast`) and starts its countdown from the full time. */
export function showToast(el) {
  const record = toastRecord(el);
  if (record.leaveTimer) clearTimeout(record.leaveTimer);
  record.leaveTimer = 0;
  el.removeAttribute("data-ap-toast-state");
  el.removeAttribute("data-ap-toast-paused");
  el.hidden = false;
  announce(el, record);
  shownToasts.delete(el);
  shownToasts.add(el);
  record.remainingMs = dismissAfterMs(el);
  runCountdown(el, record);
}

// A live region that appears with its text already inside is often not
// announced, so the message is emptied and put back two frames later (one
// rendered frame with the region empty). The message keeps its measured
// width meanwhile, so the box does not paint narrow. A second show before
// the restore keeps the text the first one saved.
function announce(el, record) {
  const message = el.querySelector(".ap-toast__message");
  if (!message) return;
  const pending = record.restoreFrame !== 0;
  if (pending) cancelAnimationFrame(record.restoreFrame);
  const text = pending && message.textContent === "" ? record.pendingText : message.textContent;
  record.pendingText = text;
  message.textContent = text;
  message.style.minInlineSize = `${message.getBoundingClientRect().width}px`;
  message.textContent = "";
  record.restoreFrame = requestAnimationFrame(() => {
    record.restoreFrame = requestAnimationFrame(() => {
      record.restoreFrame = 0;
      message.textContent = record.pendingText;
      message.style.removeProperty("min-inline-size");
    });
  });
}

// Shown toasts, oldest first: Escape closes the newest one.
const shownToasts = new Set();

function editable(target) {
  return target instanceof Element && target.closest("input, textarea, select, [contenteditable]:not([contenteditable='false'])") !== null;
}

const POPOVER_OPEN_SELECTOR = typeof CSS !== "undefined" && CSS.supports?.("selector(:popover-open)") ? ":popover-open, " : "";

// Escape belongs first to a text field, an open menu, popover or dialog,
// and a shown tooltip (whose handler runs in the capture phase and marks
// the event handled). Otherwise it closes the newest shown toast.
document.addEventListener("keydown", (event) => {
  if (event.key !== "Escape" || event.defaultPrevented || editable(event.target)) return;
  if (document.querySelector(`${POPOVER_OPEN_SELECTOR}dialog[open], [role="dialog"][aria-modal="true"]:not([hidden])`)) return;
  const newest = Array.from(shownToasts).reverse().find((toast) => toast.isConnected && !toast.hidden && toast.getAttribute("data-ap-toast-state") !== "leaving");
  if (newest) leaveToast(newest, "close");
});

/**
 * Plays the exit of `el`, then hides it and dispatches `ap:toast-leave`.
 * The exit is ease-in over duration-fast (100 ms cross-fade under Reduce
 * Motion), read from the motion tokens.
 */
export function leaveToast(el, reason = "close") {
  if (el.hidden || el.getAttribute("data-ap-toast-state") === "leaving") return;
  const record = toastRecord(el);
  clearCountdown(record);
  el.removeAttribute("data-ap-toast-paused");
  el.setAttribute("data-ap-toast-state", "leaving");
  shownToasts.delete(el);
  const tokens = motion();
  const exitMs = prefersReducedMotion() ? tokens.durationReducedMotion : tokens.durationFast;
  record.leaveTimer = setTimeout(() => {
    record.leaveTimer = 0;
    el.hidden = true;
    el.removeAttribute("data-ap-toast-state");
    el.dispatchEvent(new CustomEvent("ap:toast-leave", { bubbles: true, detail: { reason } }));
  }, Number.isFinite(exitMs) ? exitMs : 0);
}

registerEffect("toast", {
  attach(el) {
    const record = toastRecord(el);
    const controller = new AbortController();
    record.controller = controller;
    const options = { signal: controller.signal };
    el.addEventListener("pointerenter", () => {
      record.pointerInside = true;
      if (pausesOnHover(el)) pauseCountdown(el, record);
    }, options);
    el.addEventListener("pointerleave", () => {
      record.pointerInside = false;
      resumeCountdown(el, record);
    }, options);
    el.addEventListener("focusin", () => {
      record.focusInside = true;
      if (pausesOnHover(el)) pauseCountdown(el, record);
    }, options);
    el.addEventListener("focusout", (event) => {
      if (el.contains(event.relatedTarget)) return;
      record.focusInside = false;
      resumeCountdown(el, record);
    }, options);
    el.addEventListener("click", (event) => {
      const button = event.target instanceof Element ? event.target.closest("[data-ap-toast-leave]") : null;
      if (button && el.contains(button)) leaveToast(el, button.getAttribute("data-ap-toast-leave") || "close");
    }, options);
    if (!el.hidden) {
      shownToasts.add(el);
      record.remainingMs = dismissAfterMs(el);
      runCountdown(el, record);
    }
  },
  detach(el) {
    const record = toasts.get(el);
    if (!record) return;
    clearCountdown(record);
    if (record.leaveTimer) clearTimeout(record.leaveTimer);
    if (record.restoreFrame) cancelAnimationFrame(record.restoreFrame);
    record.controller?.abort();
    shownToasts.delete(el);
    toasts.delete(el);
  },
});

// ---------------------------------------------------------------------------
// Anchored placement (the fallback where CSS anchor positioning is missing)
// ---------------------------------------------------------------------------

/**
 * True when the browser places anchored elements itself. A page can force
 * the script path with `<html data-ap-anchor-fallback>` (the web lane does,
 * to prove the fallback keeps every overlay inside the window).
 */
export function hasAnchorPositioning() {
  if (document.documentElement.hasAttribute("data-ap-anchor-fallback")) return false;
  return globalThis.CSS?.supports?.("position-anchor: --ap-anchor") ?? false;
}

const SIDES = Object.freeze({
  top: { opposite: "bottom", axis: "block" },
  bottom: { opposite: "top", axis: "block" },
  "inline-start": { opposite: "inline-end", axis: "inline" },
  "inline-end": { opposite: "inline-start", axis: "inline" },
});

// The renderer writes the preferred side as `data-ap-placement`, because a
// browser without anchor positioning drops `position-area` while parsing,
// and `placeFloating` overwrites it.
function preferredSide(floating) {
  const side = (floating.getAttribute("data-ap-placement") || "").trim();
  return SIDES[side] ? side : floating.matches(".ap-menu, .ap-popover") ? "bottom" : "top";
}

function clamp(value, low, high) {
  return Math.min(Math.max(value, low), Math.max(low, high));
}

/**
 * Places `floating` (position: fixed) beside `anchor` on `side`, flipping to
 * the opposite side when it does not fit, and clamps it inside the window.
 * Returns the side used.
 */
export function placeFloating(floating, anchor, side) {
  const rtl = getComputedStyle(anchor).direction === "rtl";
  const physical = (name) => {
    if (name === "inline-start") return rtl ? "right" : "left";
    if (name === "inline-end") return rtl ? "left" : "right";
    return name;
  };
  const viewportWidth = document.documentElement.clientWidth;
  const viewportHeight = document.documentElement.clientHeight;
  const a = anchor.getBoundingClientRect();
  floating.style.setProperty("position-area", "none");
  // The CSS flip fallbacks would otherwise mirror the left/top set here.
  floating.style.setProperty("position-try-fallbacks", "none");
  floating.style.inset = "auto";
  floating.style.left = "0px";
  floating.style.top = "0px";
  floating.style.margin = "0px";
  // Layout size, not the painted box: a menu or popover opening is still
  // scaled to 96 % by its enter transition.
  const f = { width: floating.offsetWidth, height: floating.offsetHeight };
  const room = {
    top: a.top - VIEWPORT_MARGIN_PX,
    bottom: viewportHeight - a.bottom - VIEWPORT_MARGIN_PX,
    left: a.left - VIEWPORT_MARGIN_PX,
    right: viewportWidth - a.right - VIEWPORT_MARGIN_PX,
  };
  let used = physical(side);
  const needed = used === "top" || used === "bottom" ? f.height + FLOATING_GAP_PX : f.width + FLOATING_GAP_PX;
  const opposite = { top: "bottom", bottom: "top", left: "right", right: "left" }[used];
  if (room[used] < needed && room[opposite] > room[used]) used = opposite;

  let left;
  let top;
  if (used === "top" || used === "bottom") {
    top = used === "top" ? a.top - FLOATING_GAP_PX - f.height : a.bottom + FLOATING_GAP_PX;
    if (floating.matches(".ap-menu, .ap-popover")) left = rtl ? a.right - f.width : a.left;
    else left = a.left + a.width / 2 - f.width / 2;
  } else {
    left = used === "left" ? a.left - FLOATING_GAP_PX - f.width : a.right + FLOATING_GAP_PX;
    top = a.top + a.height / 2 - f.height / 2;
  }
  left = clamp(left, VIEWPORT_MARGIN_PX, viewportWidth - VIEWPORT_MARGIN_PX - f.width);
  top = clamp(top, VIEWPORT_MARGIN_PX, viewportHeight - VIEWPORT_MARGIN_PX - f.height);
  floating.style.left = `${Math.round(left)}px`;
  floating.style.top = `${Math.round(top)}px`;
  floating.setAttribute("data-ap-placed", used);
  return used;
}

function anchorFor(floating, host) {
  if (floating.id) {
    const trigger = document.querySelector(`[popovertarget="${CSS.escape(floating.id)}"]`);
    if (trigger) return trigger;
  }
  return Array.from(host.children).find((child) => !child.hasAttribute("data-ap-floating")) || host;
}

const anchored = new WeakMap();

registerEffect("anchored", {
  attach(el) {
    // The effect sits on a tooltip host (its bubble is a child) or on a
    // [popover] menu or popover itself.
    const floating = el.hasAttribute("data-ap-floating") ? el : el.querySelector(":scope > [data-ap-floating]");
    if (!floating) return;
    const host = floating === el ? el.parentElement || el : el;
    const describedBy = floating.matches('[role="tooltip"]') ? anchorFor(floating, host) : null;
    if (describedBy && floating.id === "") floating.id = `ap-tooltip-${Math.random().toString(36).slice(2, 10)}`;
    if (describedBy && describedBy !== host) {
      const list = new Set((describedBy.getAttribute("aria-describedby") || "").split(/\s+/).filter(Boolean));
      list.add(floating.id);
      describedBy.setAttribute("aria-describedby", Array.from(list).join(" "));
    }
    const controller = new AbortController();
    anchored.set(el, controller);
    const options = { signal: controller.signal };
    if (describedBy) {
      // Escape hides a shown tooltip until the pointer and focus leave its
      // host (WCAG 1.4.13: dismissible without moving the pointer).
      document.addEventListener("keydown", (event) => {
        if (event.key !== "Escape" || host.hasAttribute("data-ap-dismissed")) return;
        // Escape inside a menu, popover or dialog belongs to that overlay.
        if (event.target instanceof Element && event.target.closest("[popover], dialog, [role='dialog']")) return;
        // Only a bubble that is actually shown (past its delay) takes it.
        if (getComputedStyle(floating).visibility !== "visible") return;
        host.setAttribute("data-ap-dismissed", "");
        event.preventDefault();
      }, { ...options, capture: true });
      const undismiss = () => { if (!host.matches(":hover, :focus-within")) host.removeAttribute("data-ap-dismissed"); };
      host.addEventListener("pointerleave", () => requestAnimationFrame(undismiss), options);
      host.addEventListener("focusout", () => requestAnimationFrame(undismiss), options);
    }
    if (hasAnchorPositioning()) return;
    const place = () => placeFloating(floating, anchorFor(floating, host), preferredSide(floating));
    if (floating.hasAttribute("popover")) {
      // Hidden until placed, so no frame paints it at the browser's own spot.
      floating.addEventListener("beforetoggle", (event) => {
        if (event.newState === "open") floating.style.visibility = "hidden";
      }, options);
      floating.addEventListener("toggle", (event) => {
        if (event.newState !== "open") return;
        place();
        floating.style.removeProperty("visibility");
        if (floating.matches(".ap-menu")) focusFirstMenuItem(floating);
      }, options);
      if (floating.matches(":popover-open")) place();
    } else {
      host.addEventListener("pointerenter", place, options);
      host.addEventListener("focusin", place, options);
      if (host.getAttribute("data-visible") === "true") place();
    }
    const replace = () => {
      if (floating.matches(":popover-open") || host.matches(":hover, :focus-within, [data-visible='true']")) place();
    };
    globalThis.addEventListener("resize", replace, { ...options, passive: true });
    globalThis.addEventListener("scroll", replace, { ...options, passive: true, capture: true });
  },
  detach(el) {
    anchored.get(el)?.abort();
    anchored.delete(el);
  },
});

// ---------------------------------------------------------------------------
// Share
// ---------------------------------------------------------------------------

const shareRuns = new WeakMap();

function setShareState(el, state, labelText) {
  el.setAttribute("data-ap-state", state);
  el.setAttribute("aria-busy", state === "busy" ? "true" : "false");
  const label = el.querySelector(".ap-share-button__label");
  if (label && labelText !== undefined) label.textContent = labelText;
  el.dispatchEvent(new CustomEvent(`ap:${state}`, { bubbles: true }));
}

function restAfterHold(el, run) {
  run.restTimer = setTimeout(() => {
    run.restTimer = 0;
    setShareState(el, "rest", run.restLabel);
  }, motion().holdSuccess);
}

async function share(el, run) {
  const url = el.getAttribute("data-ap-share-url") || globalThis.location.href;
  const data = { url };
  const title = el.getAttribute("data-ap-share-title");
  const text = el.getAttribute("data-ap-share-text");
  if (title) data.title = title;
  if (text) data.text = text;
  if (run.restTimer) clearTimeout(run.restTimer);
  setShareState(el, "busy", run.restLabel);
  const canShare = typeof navigator.share === "function" && (typeof navigator.canShare !== "function" || navigator.canShare(data));
  const copyLink = async () => {
    await navigator.clipboard.writeText(url);
    setShareState(el, "success", el.getAttribute("data-ap-share-copied-label") || run.restLabel);
  };
  try {
    if (canShare) {
      try {
        await navigator.share(data);
        setShareState(el, "success", el.getAttribute("data-ap-share-shared-label") || run.restLabel);
      } catch (error) {
        // Sharing blocked here (a frame without the web-share permission,
        // or data the sheet refuses): copy the link instead.
        if (!error || (error.name !== "NotAllowedError" && error.name !== "TypeError")) throw error;
        await copyLink();
      }
    } else {
      await copyLink();
    }
    restAfterHold(el, run);
  } catch (error) {
    if (error && error.name === "AbortError") {
      // Closing the share sheet is not a failure.
      setShareState(el, "rest", run.restLabel);
    } else {
      setShareState(el, "error", run.restLabel);
      restAfterHold(el, run);
    }
  }
}

registerEffect("share", {
  attach(el) {
    const label = el.querySelector(".ap-share-button__label");
    const run = { restLabel: label ? label.textContent : "", restTimer: 0, controller: new AbortController() };
    shareRuns.set(el, run);
    el.addEventListener("click", () => {
      if (el.getAttribute("data-ap-state") === "busy") return;
      share(el, run);
    }, { signal: run.controller.signal });
  },
  detach(el) {
    const run = shareRuns.get(el);
    if (!run) return;
    if (run.restTimer) clearTimeout(run.restTimer);
    run.controller.abort();
    shareRuns.delete(el);
  },
});

// ---------------------------------------------------------------------------
// Menus: focus moves to the first item on open; Arrow Up and Down move
// between items (wrapping), Home and End jump to the ends. Escape and a
// click outside close the menu through the popover itself.
// ---------------------------------------------------------------------------

function menuItems(menuEl) {
  return Array.from(menuEl.querySelectorAll(".ap-menu__item:not([disabled])"));
}

function focusFirstMenuItem(menuEl) {
  const first = menuItems(menuEl)[0];
  if (first) first.focus({ focusVisible: false });
}

// Where the fallback places the menu, its own toggle listener focuses the
// first item after placing it (the menu is unfocusable until then).
document.addEventListener("toggle", (event) => {
  const menuEl = event.target;
  if (!(menuEl instanceof HTMLElement) || !menuEl.matches(".ap-menu") || event.newState !== "open") return;
  if (menuEl.style.visibility === "hidden") return;
  focusFirstMenuItem(menuEl);
}, true);

document.addEventListener("keydown", (event) => {
  const menuEl = event.target instanceof Element ? event.target.closest(".ap-menu") : null;
  if (!menuEl) return;
  const items = menuItems(menuEl);
  if (items.length === 0) return;
  const index = items.indexOf(document.activeElement);
  let next = -1;
  if (event.key === "ArrowDown") next = (index + 1) % items.length;
  else if (event.key === "ArrowUp") next = (index - 1 + items.length) % items.length;
  else if (event.key === "Home") next = 0;
  else if (event.key === "End") next = items.length - 1;
  if (next < 0) return;
  event.preventDefault();
  items[next].focus();
});

// ---------------------------------------------------------------------------
// Accordion: browsers that ignore <details name> (before Firefox 130 and
// Safari 17.2) get the one-open rule from here.
// ---------------------------------------------------------------------------

if (typeof HTMLDetailsElement !== "undefined" && !("name" in HTMLDetailsElement.prototype)) {
  document.addEventListener("toggle", (event) => {
    const opened = event.target;
    if (!(opened instanceof HTMLDetailsElement) || !opened.open) return;
    const group = opened.getAttribute("name");
    if (!group) return;
    document.querySelectorAll(`details[name="${CSS.escape(group)}"][open]`).forEach((other) => {
      if (other !== opened) other.open = false;
    });
  }, true);
}

const api = Object.freeze({ showToast, leaveToast, placeFloating, hasAnchorPositioning });
globalThis.APOverlays = api;
export default api;
