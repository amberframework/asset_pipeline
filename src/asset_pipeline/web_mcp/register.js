function matches(value, schema) {
  const kind = Array.isArray(schema.type) ? schema.type[0] : schema.type;
  if (value === null) return Array.isArray(schema.type);
  if (kind === "object") {
    return typeof value === "object" && !Array.isArray(value) &&
      // JSON.stringify only includes enumerable own properties.
      schema.required.every(key => Object.prototype.propertyIsEnumerable.call(value, key)) &&
      Object.keys(value).every(key => Object.hasOwn(schema.properties, key) &&
        matches(value[key], schema.properties[key]));
  }
  if (kind === "array") {
    if (!Array.isArray(value)) return false;
    // every() skips holes, but JSON.stringify writes them as null.
    for (let i = 0; i < value.length; i++) {
      if (!Object.hasOwn(value, i) || !matches(value[i], schema.items)) return false;
    }
    return true;
  }
  if (kind === "integer") return Number.isSafeInteger(value) && value >= schema.minimum && value <= schema.maximum;
  if (kind === "number") return Number.isFinite(value) && value >= schema.minimum && value <= schema.maximum;
  // JSON.stringify escapes lone surrogates, which Crystal's JSON reader rejects.
  if (kind === "string") return typeof value === "string" && value.isWellFormed();
  return typeof value === kind;
}

async function registerPageTool(context, {name, description, inputSchema, endpoint}) {
  const url = new URL(endpoint, location.href);
  if (!endpoint.startsWith("/") || url.origin !== location.origin) {
    throw new TypeError("Invalid WebMCP endpoint");
  }
  await context.registerTool({
    name, description, inputSchema,
    async execute(input, {signal} = {}) {
      if (!matches(input, inputSchema)) throw new TypeError("Invalid WebMCP input");
      const token = document.querySelector('meta[name="_csrf"]')?.content;
      if (!token) throw new Error("Missing CSRF token");
      const body = JSON.stringify(input);
      const response = await fetch(url, {
        method: "POST", mode: "same-origin", credentials: "same-origin", redirect: "error",
        headers: {"Content-Type": "application/json", "Accept": "application/json", "X-CSRF-TOKEN": token},
        // Amber caches the document for CSRF only when it exceeds two characters.
        body: body === "{}" ? "{ }" : body, signal
      });
      if (!response.ok) throw new Error("WebMCP request failed (" + response.status + ")");
      return response.json();
    }
  });
}

async function registerPageTools(tools) {
  const context = typeof document.modelContext?.registerTool === "function"
    ? document.modelContext : navigator.modelContext;
  if (typeof context?.registerTool !== "function") return;

  // A refused tool must not reject the readiness promise for the rest of the page.
  const ready = Promise.all(tools.map(tool =>
    registerPageTool(context, tool).catch(error => {
      console.warn("WebMCP registration failed for " + tool.name, error);
    })
  ));
  await context.waitForToolsUntil?.(ready);
  await ready;
}
