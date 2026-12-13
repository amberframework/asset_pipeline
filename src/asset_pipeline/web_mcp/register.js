function invalidInput() {
  throw new TypeError("Invalid WebMCP input");
}

// Copy only validated fields. Serializing the caller's object would invoke
// getters a second time and let toJSON substitute an unchecked document.
function snapshot(value, schema) {
  const kind = Array.isArray(schema.type) ? schema.type[0] : schema.type;
  if (value === null) return Array.isArray(schema.type) ? null : invalidInput();
  if (kind === "object") {
    if (typeof value !== "object" || Array.isArray(value)) invalidInput();
    const keys = Object.keys(value);
    let tag;
    if (schema.oneOf) {
      if (!keys.includes("kind")) invalidInput();
      // Keep the exact value used to select the branch, even for a getter.
      tag = value.kind;
      schema = schema.oneOf.find(branch => branch.properties?.kind.enum.includes(tag));
      if (!schema) invalidInput();
    }
    const copy = Object.create(null);
    for (const key of keys) {
      if (!key.isWellFormed() ||
          !Object.prototype.propertyIsEnumerable.call(value, key)) invalidInput();
      const field = schema.properties && Object.hasOwn(schema.properties, key)
        ? schema.properties[key] : schema.additionalProperties;
      if (!field) invalidInput();
      copy[key] = snapshot(key === "kind" && tag !== undefined ? tag : value[key], field);
    }
    if (schema.required && !schema.required.every(key => Object.hasOwn(copy, key))) invalidInput();
    return copy;
  }
  if (kind === "array") {
    if (!Array.isArray(value)) invalidInput();
    const copy = [];
    // every() skips holes, but JSON.stringify writes them as null.
    const length = value.length;
    for (let i = 0; i < length; i++) {
      if (!Object.hasOwn(value, i)) invalidInput();
      copy.push(snapshot(value[i], schema.items));
    }
    return copy;
  }
  if (kind === "integer" || kind === "number") {
    if (!Number.isFinite(value) || value < schema.minimum || value > schema.maximum ||
        (kind === "integer" && !Number.isSafeInteger(value))) invalidInput();
    return value;
  }
  if (schema.enum && !schema.enum.includes(value)) invalidInput();
  // JSON.stringify escapes lone surrogates, which Crystal's JSON reader rejects.
  if (typeof value !== kind || (kind === "string" && !value.isWellFormed())) invalidInput();
  return value;
}

async function registerPageTool(context, {name, description, inputSchema, endpoint}) {
  const url = new URL(endpoint, location.href);
  if (!endpoint.startsWith("/") || url.origin !== location.origin) {
    throw new TypeError("Invalid WebMCP endpoint");
  }
  await context.registerTool({
    name, description, inputSchema,
    async execute(input, {signal} = {}) {
      const validated = snapshot(input, inputSchema);
      const token = document.querySelector('meta[name="_csrf"]')?.content;
      if (!token) throw new Error("Missing CSRF token");
      const body = JSON.stringify(validated);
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
