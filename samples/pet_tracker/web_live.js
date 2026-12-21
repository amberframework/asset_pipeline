// Pet Tracker live page script. The server renders the shared screens and
// marks each control it can answer with `data-live` (its kind) and
// `data-live-key` (the view it names). This script posts each event, one at
// a time and in order, then patches the returned body into the page in
// place, keeping the elements, focus and caret that did not change.
(() => {
  "use strict";

  const root = document.documentElement;
  const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)");
  const prefersDark = matchMedia("(prefers-color-scheme: dark)");
  const pending = [];
  let sending = false;
  let revision = 0;

  // The server reads this on the next page load, so the first paint has the
  // layout this window needs.
  function rememberMeasure() {
    document.cookie = `pet_tracker_viewport=${Math.round(innerWidth)}; path=/; SameSite=Strict`;
  }

  function layoutFor(measure) {
    if (measure < Number(root.dataset.ptCompactBelow)) return "compact";
    if (measure < Number(root.dataset.ptNarrowBelow)) return "narrow";
    return "wide";
  }

  // Queues one event. A value event replaces a queued event for the same
  // control, so a drag or fast typing sends only the latest value.
  function post(target, controlValue = "", coalesce = false) {
    const last = pending[pending.length - 1];
    if (coalesce && last && last.target === target) last.control_value = controlValue;
    else pending.push({ target, control_value: controlValue });
    pump();
  }

  async function pump() {
    if (sending) return;
    sending = true;
    root.dataset.ptBusy = "";
    while (pending.length) {
      const event = pending.shift();
      event.viewport_width = Math.round(innerWidth);
      rememberMeasure();
      event.prefers_dark = prefersDark.matches;
      try {
        const response = await fetch("events", {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(event),
        });
        if (!response.ok) throw new Error(`events answered ${response.status}`);
        await apply(await response.json());
      } catch (error) {
        console.error("[pet-tracker]", error);
      }
    }
    sending = false;
    delete root.dataset.ptBusy;
  }

  async function apply(patch) {
    const moves = root.dataset.ptPage !== patch.page || root.dataset.ptLayout !== patch.layout ||
      (root.getAttribute("data-ap-theme") || "") !== patch.theme;
    const update = () => {
      const focus = rememberFocus();
      if (patch.theme) root.setAttribute("data-ap-theme", patch.theme);
      else root.removeAttribute("data-ap-theme");
      root.dataset.ptPage = patch.page;
      root.dataset.ptLayout = patch.layout;
      const next = document.createElement("template");
      next.innerHTML = patch.body;
      morphChildren(document.body, next.content);
      restoreFocus(focus);
      revision += 1;
      root.dataset.ptRevision = String(revision);
    };
    if (moves && document.startViewTransition && !reducedMotion.matches) {
      // Later events wait for the motion to end, so they act on the page
      // the person sees.
      await document.startViewTransition(update).finished.catch(() => {});
    } else {
      update();
    }
    if (patch.follow_up) setTimeout(() => post(patch.follow_up), patch.follow_up_delay_ms);
  }

  // --- Patching ---------------------------------------------------------

  function matches(current, next) {
    if (current.nodeType !== next.nodeType || current.nodeName !== next.nodeName) return false;
    return current.nodeType !== Node.ELEMENT_NODE || current.id === next.id;
  }

  function morphChildren(parent, next) {
    const list_of_next = [...next.childNodes];
    const by_id = new Map();
    for (const child of parent.childNodes) {
      if (child.nodeType === Node.ELEMENT_NODE && child.id) by_id.set(child.id, child);
    }
    list_of_next.forEach((incoming, index) => {
      const here = parent.childNodes[index] || null;
      let current = null;
      if (incoming.nodeType === Node.ELEMENT_NODE && incoming.id) current = by_id.get(incoming.id) || null;
      else if (here && !(here.nodeType === Node.ELEMENT_NODE && here.id)) current = here;
      if (current && matches(current, incoming)) {
        morphNode(current, incoming);
        if (current !== here) parent.insertBefore(current, here);
      } else {
        if (incoming.nodeType === Node.ELEMENT_NODE && document.body.childElementCount) incoming.dataset.ptEntering = "";
        parent.insertBefore(incoming, here);
      }
    });
    while (parent.childNodes.length > list_of_next.length) parent.removeChild(parent.lastChild);
  }

  function morphNode(current, next) {
    if (current.nodeType !== Node.ELEMENT_NODE) {
      if (current.nodeValue !== next.nodeValue) current.nodeValue = next.nodeValue;
      return;
    }
    for (const { name } of [...current.attributes]) {
      if (!next.hasAttribute(name) && name !== "data-pt-entering") current.removeAttribute(name);
    }
    for (const { name, value } of next.attributes) {
      if (current.getAttribute(name) !== value) current.setAttribute(name, value);
    }
    const focused = current === document.activeElement;
    if (current.tagName === "INPUT") {
      if (current.type === "checkbox") current.checked = next.hasAttribute("checked");
      else if (!focused) current.value = next.getAttribute("value") || "";
    }
    // Leave a note being typed alone; the server already holds its text.
    if (current.isContentEditable && focused) return;
    morphChildren(current, next);
  }

  function rememberFocus() {
    const active = document.activeElement;
    if (!active || active === document.body) return null;
    const owner = active.id ? active : active.closest("[id]");
    if (!owner) return null;
    const caret = "selectionStart" in active ? [active.selectionStart, active.selectionEnd] : null;
    return { node: active, id: owner.id, caret };
  }

  // A control whose wrapper changed (a field gaining its error message) is a
  // new element; give it the focus and caret the old one had.
  function restoreFocus(focus) {
    if (!focus || document.activeElement === focus.node) return;
    const owner = document.getElementById(focus.id);
    if (!owner) return;
    const target = owner.matches("input,[contenteditable]") ? owner : owner.querySelector("input,[contenteditable]") || owner;
    target.focus({ preventScroll: true });
    if (focus.caret && "setSelectionRange" in target) {
      try { target.setSelectionRange(focus.caret[0], focus.caret[1]); } catch (_) { /* not a text input */ }
    }
  }

  // --- Events -----------------------------------------------------------

  function control(element) {
    const live = element && element.closest ? element.closest("[data-live]") : null;
    return live ? { live, kind: live.dataset.live, key: live.dataset.liveKey } : null;
  }

  function indexIn(element, selector, container) {
    const item = element.closest(selector);
    if (!item || !container.contains(item)) return -1;
    return [...item.parentElement.children].filter((child) => child.matches(selector)).indexOf(item);
  }

  document.addEventListener("click", (event) => {
    const found = control(event.target);
    if (!found) return;
    const { live, kind, key } = found;
    if (kind === "tap") {
      post(key);
    } else if (kind === "segments") {
      const index = indexIn(event.target, '[role="button"]', live);
      if (index >= 0) post(key, String(index));
    } else if (kind === "tabs") {
      const index = indexIn(event.target, '[role="tab"]', live);
      if (index >= 0) post(key, String(index));
    } else if (kind === "stepper") {
      const button = event.target.closest("button");
      if (!button || !live.contains(button)) return;
      const list_of_buttons = [...live.querySelectorAll("button")];
      post(key, button === list_of_buttons[list_of_buttons.length - 1] ? "increment" : "decrement");
    } else if (kind === "dialog") {
      const button = event.target.closest("button");
      if (button) post(key, button.hasAttribute("data-ap-destructive") ? "confirm" : "cancel");
    }
  });

  document.addEventListener("keydown", (event) => {
    if (event.key !== "Enter" && event.key !== " ") return;
    const found = control(event.target);
    if (found && found.kind === "tap" && found.live === event.target && found.live.tagName !== "BUTTON") {
      event.preventDefault();
      post(found.key);
    }
  });

  document.addEventListener("input", (event) => {
    const found = control(event.target);
    if (!found) return;
    if (found.kind === "text") {
      const text = event.target.isContentEditable ? event.target.innerText : event.target.value;
      post(found.key, text, true);
    } else if (found.kind === "slider") {
      post(found.key, event.target.value, true);
    }
  });

  document.addEventListener("change", (event) => {
    const found = control(event.target);
    if (found && found.kind === "toggle") post(found.key, String(event.target.checked));
  });

  document.addEventListener("animationend", (event) => {
    if (event.target.dataset && "ptEntering" in event.target.dataset) delete event.target.dataset.ptEntering;
  });

  let resizeTimer = 0;
  addEventListener("resize", () => {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(() => {
      if (layoutFor(innerWidth) !== root.dataset.ptLayout) post("host:layout");
    }, 120);
  });

  // The server rendered for this window's measure. Ask again only when the
  // window changed in between, or to finish the loading page.
  rememberMeasure();
  if (layoutFor(innerWidth) !== root.dataset.ptLayout || root.dataset.ptPage === "loading") post("host:layout");
})();
