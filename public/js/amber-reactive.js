/**
 * Amber Reactive Client
 * Real-time component updates via WebSocket
 * 
 * Features:
 * - WebSocket connection management
 * - Component registration and tracking
 * - DOM morphing for efficient updates
 * - Event handling and action dispatch
 * - Update queue management
 * - Mutation observer for dynamic content
 */

(function(window) {
  'use strict';

  // Constants
  const RECONNECT_DELAY = 1000;
  const MAX_RECONNECT_DELAY = 30000;
  const HEARTBEAT_INTERVAL = 30000;

  class AmberReactive {
    constructor(options = {}) {
      this.options = {
        url: options.url || this._buildWebSocketUrl(),
        debug: options.debug || false,
        reconnect: options.reconnect !== false,
        heartbeat: options.heartbeat !== false,
        morphdom: options.morphdom || window.morphdom,
        ...options
      };

      this.components = new Map();
      this.socket = null;
      this.connected = false;
      this.reconnectDelay = RECONNECT_DELAY;
      this.reconnectTimer = null;
      this.heartbeatTimer = null;
      this.messageQueue = [];
      this.sessionId = this._generateSessionId();

      this._bindMethods();
      this._setupMutationObserver();
    }

    // Initialize the reactive system
    init() {
      this._connect();
      this._scanForComponents();
      this._setupEventDelegation();
      
      if (this.options.debug) {
        console.log('AmberReactive initialized', {
          sessionId: this.sessionId,
          url: this.options.url
        });
      }
    }

    // Connect to WebSocket server
    _connect() {
      if (this.socket && this.socket.readyState === WebSocket.OPEN) {
        return;
      }

      try {
        this.socket = new WebSocket(this.options.url);
        this._setupSocketHandlers();
      } catch (error) {
        this._log('error', 'Failed to connect:', error);
        this._scheduleReconnect();
      }
    }

    // Setup WebSocket event handlers
    _setupSocketHandlers() {
      this.socket.onopen = () => {
        this.connected = true;
        this.reconnectDelay = RECONNECT_DELAY;
        this._log('info', 'Connected to server');
        
        // Send registration message
        this._send({
          type: 'register',
          sessionId: this.sessionId,
          components: Array.from(this.components.keys())
        });

        // Process queued messages
        this._flushMessageQueue();

        // Start heartbeat
        if (this.options.heartbeat) {
          this._startHeartbeat();
        }
      };

      this.socket.onclose = () => {
        this.connected = false;
        this._stopHeartbeat();
        this._log('info', 'Disconnected from server');
        
        if (this.options.reconnect) {
          this._scheduleReconnect();
        }
      };

      this.socket.onerror = (error) => {
        this._log('error', 'WebSocket error:', error);
      };

      this.socket.onmessage = (event) => {
        try {
          const message = JSON.parse(event.data);
          this._handleMessage(message);
        } catch (error) {
          this._log('error', 'Failed to parse message:', error);
        }
      };
    }

    // Handle incoming messages
    _handleMessage(message) {
      this._log('debug', 'Received message:', message);

      switch (message.type) {
        case 'update':
          this._updateComponent(message.componentId, message.html, message.state, message.events);
          break;
        
        case 'batch_update':
          message.updates.forEach(update => {
            this._updateComponent(update.componentId, update.html, update.state, update.events);
          });
          break;
        
        case 'reload':
          window.location.reload();
          break;
        
        case 'eval':
          if (message.code) {
            try {
              eval(message.code);
            } catch (error) {
              this._log('error', 'Failed to evaluate code:', error);
            }
          }
          break;
        
        case 'pong':
          // Heartbeat response
          break;
        
        default:
          this._log('warn', 'Unknown message type:', message.type);
      }
    }

    // Paths are logical view slots. The renderer may have inserted extra
    // markup (grid rows, field hints, and other wrappers) between them.
    _patchTargets(root) {
      const targets = new Map();
      for (const node of root.querySelectorAll('[data-ap-patch-path]')) {
        if (node.closest('[data-component-id]') === root) {
          targets.set(node.dataset.apPatchPath, node);
        }
      }
      if (root.hasAttribute('data-ap-patch-path')) targets.set('', root);
      return targets;
    }

    _dispatchPatch(node, patch) {
      const detail = { ...patch, ...patch.changes?.[0] };
      const event = new CustomEvent(patch.kind, {
        detail, bubbles: !patch.propagation_stopped, cancelable: true
      });
      event.stop_propagation = () => event.stopPropagation();
      event.prevent_default = () => event.preventDefault();
      if (patch.default_prevented) event.preventDefault();
      return node.dispatchEvent(event);
    }

    _transition(node, kind, before) {
      if (!node.animate) return;
      const reduced = window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
      const style = getComputedStyle(node);
      const token = reduced ? 'reduced-motion' : ({
        inserted: 'base', removed: 'fast', moved: 'base',
        property_changed: 'fast', root_replaced: 'slow'
      })[kind];
      const key = '--ap-motion-duration-' + token;
      const time = (style.getPropertyValue(key) || getComputedStyle(document.documentElement).getPropertyValue(key)).trim();
      const ms = parseFloat(time) * (time.endsWith('ms') ? 1 : 1000);
      const duration = Number.isFinite(ms) ? ms : ({ base: 240, slow: 420 })[token] ?? 150;
      if (duration <= 0) return;
      const easing = style.getPropertyValue('--ap-motion-ease-out').trim() || 'ease-out';
      const from = { opacity: 0 };
      const to = { opacity: 1 };
      if (kind === 'removed') {
        // Freeze the departing appearance outside layout. The live element
        // leaves with the patch and cannot receive another click.
        const ghost = node.cloneNode(true);
        ghost.removeAttribute('id');
        ghost.querySelectorAll('[id]').forEach(child => child.removeAttribute('id'));
        ghost.inert = true;
        ghost.setAttribute('aria-hidden', 'true');
        Object.assign(ghost.style, {
          position: 'fixed', left: before.left + 'px', top: before.top + 'px',
          width: before.width + 'px', height: before.height + 'px',
          margin: '0', pointerEvents: 'none'
        });
        document.body.appendChild(ghost);
        const finish = () => ghost.remove();
        ghost.animate([to, from], { duration, easing }).finished.then(finish, finish);
        return;
      }
      if (!reduced && kind === 'moved' && before) {
        const after = node.getBoundingClientRect();
        from.transform = `translate(${before.left - after.left}px, ${before.top - after.top}px)`;
        from.opacity = 1;
      } else if (!reduced && kind === 'inserted') {
        from.transform = 'translateY(var(--ap-spacing-4, 1rem))';
      } else if (!reduced && kind === 'root_replaced') {
        from.transform = 'translateX(100%)';
      }
      node.animate([from, to], { duration, easing });
    }

    // Keep keyed children and DOM listeners when morphdom is unavailable.
    _syncNode(node, next) {
      if (!node.isEqualNode(next)) {
        if (node.nodeType !== 1) {
          node.nodeValue = next.nodeValue;
          return;
        }
        for (const attr of Array.from(node.attributes)) {
          if (!next.hasAttribute(attr.name)) node.removeAttribute(attr.name);
        }
        for (const attr of next.attributes) node.setAttribute(attr.name, attr.value);
        const pool = Array.from(node.childNodes);
        const keyed = new Map(pool.filter(child => child.id).map(child => [child.id, child]));
        let cursor = node.firstChild;
        for (const child of Array.from(next.childNodes)) {
          const match = child.id ? keyed.get(child.id) : cursor;
          if (match && match.nodeName === child.nodeName && match.id === child.id) {
            if (match !== cursor) node.insertBefore(match, cursor);
            this._syncNode(match, child);
            cursor = match.nextSibling;
          } else {
            node.insertBefore(child, cursor);
          }
        }
        while (cursor) {
          const rest = cursor.nextSibling;
          cursor.remove();
          cursor = rest;
        }
        if (node.tagName === 'INPUT') node.checked = next.checked;
        if (node.tagName === 'INPUT' || node.tagName === 'TEXTAREA') {
          if (node.value !== next.value) node.value = next.value;
        }
      }
    }

    _updateComponent(componentId, html, state, events = []) {
      const element = document.querySelector(`[data-component-id="${componentId}"]`);
      if (!element) {
        this._log('warn', 'Component not found:', componentId);
        return;
      }
      const parent = element.parentElement;
      const old = this._patchTargets(element);
      const frames = new Map();
      for (const patch of events) {
        const node = old.get((patch.previous_path || patch.path).join('/'));
        if (!node) continue;
        if (patch.kind === 'moved') frames.set(patch, node.getBoundingClientRect());
        if (patch.kind === 'removed' && this._dispatchPatch(node, patch)) {
          this._transition(node, patch.kind, node.getBoundingClientRect());
        }
      }

      let current = element;
      if (this.options.morphdom) {
        current = this.options.morphdom(element, html, {
          onBeforeElUpdated: (fromEl) => {
            if (fromEl === document.activeElement && fromEl.tagName === 'INPUT') {
              const cursorPos = fromEl.selectionStart;
              requestAnimationFrame(() => {
                fromEl.focus();
                if (cursorPos !== null) fromEl.setSelectionRange(cursorPos, cursorPos);
              });
            }
            return true;
          }
        }) || element;
      } else {
        const template = document.createElement('template');
        template.innerHTML = html;
        const next = template.content.firstElementChild;
        if (!next) return;
        if (next.nodeName === element.nodeName) this._syncNode(element, next);
        else {
          element.replaceWith(next);
          current = next;
        }
      }

      const targets = this._patchTargets(current);
      for (const patch of events) {
        if (patch.kind === 'removed') continue;
        const node = targets.get(patch.path.join('/'));
        if (node && this._dispatchPatch(node, patch)) {
          this._transition(node, patch.kind, frames.get(patch));
        }
      }
      const component = this.components.get(componentId);
      if (component) {
        component.element = current;
        if (state) component.state = state;
      }
      this._scanForComponents(parent || document);
    }

    // Scan DOM for components
    _scanForComponents(root = document) {
      const elements = root.querySelectorAll('[data-component-id]');
      
      elements.forEach(element => {
        const componentId = element.dataset.componentId;
        
        if (!this.components.has(componentId)) {
          const component = {
            id: componentId,
            element: element,
            type: element.dataset.componentType || 'unknown',
            state: {}
          };
          
          this.components.set(componentId, component);
          
          // Notify server of new component
          if (this.connected) {
            this._send({
              type: 'component_added',
              componentId: componentId,
              componentType: component.type
            });
          }
        }
      });
    }

    // Setup event delegation for actions
    _setupEventDelegation() {
      document.addEventListener('click', this._handleAction);
      document.addEventListener('submit', this._handleAction);
      document.addEventListener('input', this._handleAction);
      document.addEventListener('change', this._handleAction);
    }

    // Handle action events
    _handleAction(event) {
      const target = event.target;
      const action = target.dataset.action;
      
      if (!action) return;

      // Parse action format: "event->method"
      const [eventType, method] = action.split('->');
      
      if (eventType !== event.type) return;

      // Find component
      const componentElement = target.closest('[data-component-id]');
      if (!componentElement) return;

      const componentId = componentElement.dataset.componentId;
      
      // Prevent default for forms
      if (event.type === 'submit') {
        event.preventDefault();
      }

      // Gather event data
      const eventData = this._gatherEventData(event, target);

      // Send action to server
      this._send({
        type: 'action',
        componentId: componentId,
        method: method,
        event: eventData
      });
    }

    // Gather relevant event data
    _gatherEventData(event, target) {
      const data = {
        type: event.type,
        timestamp: Date.now()
      };

      switch (event.type) {
        case 'input':
        case 'change':
          data.value = target.value;
          data.name = target.name;
          break;
        
        case 'submit':
          // Gather form data
          const form = event.target;
          const formData = new FormData(form);
          data.fields = {};
          
          for (const [key, value] of formData.entries()) {
            data.fields[key] = value;
          }
          break;
        
        case 'click':
          data.x = event.clientX;
          data.y = event.clientY;
          break;
      }

      return data;
    }

    // Setup mutation observer for dynamic content
    _setupMutationObserver() {
      if (!window.MutationObserver) return;

      const observer = new MutationObserver((mutations) => {
        mutations.forEach(mutation => {
          if (mutation.type === 'childList') {
            mutation.addedNodes.forEach(node => {
              if (node.nodeType === Node.ELEMENT_NODE) {
                this._scanForComponents(node);
              }
            });
          }
        });
      });

      // Start observing when connected
      this._mutationObserver = observer;
    }

    // Start observing mutations
    _startObserving() {
      if (this._mutationObserver) {
        this._mutationObserver.observe(document.body, {
          childList: true,
          subtree: true
        });
      }
    }

    // Send message to server
    _send(message) {
      if (this.connected && this.socket.readyState === WebSocket.OPEN) {
        this.socket.send(JSON.stringify(message));
      } else {
        // Queue message for later
        this.messageQueue.push(message);
      }
    }

    // Flush queued messages
    _flushMessageQueue() {
      while (this.messageQueue.length > 0) {
        const message = this.messageQueue.shift();
        this._send(message);
      }
    }

    // Heartbeat to keep connection alive
    _startHeartbeat() {
      this._stopHeartbeat();
      
      this.heartbeatTimer = setInterval(() => {
        if (this.connected) {
          this._send({ type: 'ping' });
        }
      }, HEARTBEAT_INTERVAL);
    }

    _stopHeartbeat() {
      if (this.heartbeatTimer) {
        clearInterval(this.heartbeatTimer);
        this.heartbeatTimer = null;
      }
    }

    // Reconnection logic
    _scheduleReconnect() {
      if (this.reconnectTimer) {
        clearTimeout(this.reconnectTimer);
      }

      this.reconnectTimer = setTimeout(() => {
        this._log('info', 'Attempting to reconnect...');
        this._connect();
      }, this.reconnectDelay);

      // Exponential backoff
      this.reconnectDelay = Math.min(this.reconnectDelay * 2, MAX_RECONNECT_DELAY);
    }

    // Utility methods
    _bindMethods() {
      this._handleAction = this._handleAction.bind(this);
    }

    _buildWebSocketUrl() {
      const protocol = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
      return `${protocol}//${window.location.host}/components/ws`;
    }

    _generateSessionId() {
      return `session_${Date.now()}_${Math.random().toString(36).substr(2, 9)}`;
    }

    _log(level, ...args) {
      if (this.options.debug || level === 'error') {
        console[level]('[AmberReactive]', ...args);
      }
    }

    // Public API
    
    // Manually trigger component update
    updateComponent(componentId, state) {
      this._send({
        type: 'update_state',
        componentId: componentId,
        state: state
      });
    }

    // Register custom event handler
    on(eventType, handler) {
      document.addEventListener(`amber:${eventType}`, handler);
    }

    // Trigger custom event
    emit(eventType, detail) {
      const event = new CustomEvent(`amber:${eventType}`, { detail });
      document.dispatchEvent(event);
    }

    // Disconnect from server
    disconnect() {
      this.options.reconnect = false;
      
      if (this.socket) {
        this.socket.close();
      }
    }

    // Reconnect to server
    reconnect() {
      this.options.reconnect = true;
      this._connect();
    }
  }

  // Export to window
  window.AmberReactive = AmberReactive;

  // Auto-initialize if data attribute present
  document.addEventListener('DOMContentLoaded', () => {
    if (document.body.dataset.amberReactive) {
      const reactive = new AmberReactive();
      reactive.init();
      window.amberReactive = reactive;
    }
  });

})(window);