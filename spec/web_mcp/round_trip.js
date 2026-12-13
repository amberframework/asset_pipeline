const context = document.modelContext;
const tools = native ? await context.getTools() : capturedTools;
const tool = tools.find(t => t.name === "stories.find");
const preview = tools.find(t => t.name === "stories.preview");
if (tools.length !== 2 || !tool || !preview) throw Error("missing or duplicate tool");
const schema = typeof tool.inputSchema === "string" ? JSON.parse(tool.inputSchema) : tool.inputSchema;
if (schema.required[0] !== "story_id" || schema.properties.story_id.minimum !== 0 ||
    schema.properties.story_id.maximum !== 255) throw Error("wrong input schema");

const call = input => native ? context.executeTool(tool, input) : tool.execute(input);
const result = await call({story_id: 255});
const story = typeof result === "string" ? JSON.parse(result) : result;
if (story.story_id !== 255 || story.title !== "Review chapter one") throw Error("wrong story");
const [{url, options, status}] = attempts;
if (attempts.length !== 1 || status !== 200 || url.href !== location.origin + "/stories/find" ||
    options.method !== "POST" || options.mode !== "same-origin" ||
    options.credentials !== "same-origin" || options.redirect !== "error") {
  throw Error("request left the session contract");
}
const previewSchema = typeof preview.inputSchema === "string" ? JSON.parse(preview.inputSchema) : preview.inputSchema;
const id = previewSchema.properties.story_id;
if (previewSchema.required.length || id.type !== "integer" || id.minimum !== 0 || id.maximum !== 255) {
  throw Error("wrong preview schema");
}
const callPreview = input => native ? context.executeTool(preview, input) : preview.execute(input);
const defaultResult = await callPreview({}).catch(error => {
  const attempt = attempts.at(-1);
  throw Error(`Preview sent ${attempt.options.body}, HTTP ${attempt.status}: ${error.message}`);
});
const decoded = typeof defaultResult === "string" ? JSON.parse(defaultResult) : defaultResult;
const request = attempts.at(-1);
if (attempts.length !== 2 || request.status !== 200 || request.url.href !== location.origin + "/stories/preview" ||
    request.options.body !== "{ }" || decoded.story_id !== 255 || decoded.title !== "Review chapter one") {
  throw Error("Default story did not round-trip through Amber");
}
// A default applies only to omission. Exercise the registered callback
// before sending invalid requests directly to the same Amber action.
for (const story_id of [-1, 256, null, "255", 1.5]) {
  await refusesCall(callPreview, {story_id});
}
await refusesCall(callPreview, {extra: true});
for (const story_id of [0, 254]) {
  await refusesCall(callPreview, {story_id}, 403);
  const denied = attempts.at(-1);
  if (denied.url.href !== request.url.href || denied.options.body !== JSON.stringify({story_id})) {
    throw Error("Wrong preview ID sent for authorization");
  }
}
const beforePreview = attempts.length;
const explicit = await callPreview({story_id: 255});
const selected = typeof explicit === "string" ? JSON.parse(explicit) : explicit;
const sent = attempts.at(-1);
if (attempts.length !== beforePreview + 1 || sent.status !== 200 || sent.url.href !== request.url.href ||
    sent.options.body !== '{"story_id":255}' || selected.story_id !== 255 || selected.title !== "Review chapter one") {
  throw Error("Explicit preview ID did not round-trip");
}
const absent = await send(request.url, {...request.options, body: null});
if (absent.status !== 400) throw Error("Missing preview body must fail");
const short = await send(request.url, {...request.options, body: "{}"});
if (short.status !== 400) throw Error("Two-byte preview must fail before decoding");
for (const story_id of [-1, 256, null]) {
  const response = await send(request.url, {...request.options, body: JSON.stringify({story_id})});
  if (response.status !== 400) throw Error("Invalid preview ID applied the default: " + story_id);
}
if (!native) {
  // The callback should read each field once and send exactly that value.
  let reads = 0;
  const changing = {get story_id() { return ++reads === 1 ? 255 : 256; }};
  let substitutions = 0;
  const custom = Object.defineProperty({story_id: 255}, "toJSON", {
    value() { substitutions++; return {story_id: 256}; }
  });
  for (const input of [changing, custom]) {
    const before = attempts.length;
    const response = await call(input);
    if (attempts.length !== before + 1 || attempts.at(-1).options.body !== '{"story_id":255}' ||
        response.story_id !== 255 || reads !== 1 || substitutions !== 0) {
      throw Error("Callback sent a different story from the one it validated");
    }
  }
  await refuses({get story_id() { return 256; }});
  await refuses(Object.defineProperty({}, "toJSON", {value: () => ({story_id: 255})}));
}
await refuses({story_id: -1});
await refuses({story_id: 256});
await refuses({});
await refuses({story_id: "255"});
await refuses({story_id: 255, endpoint: "//example.invalid/"});
// Zero is a valid byte, so the server gets to decide access.
await refuses({story_id: 0}, 403);
await refuses({story_id: 254}, 403);
const meta = document.querySelector('meta[name="_csrf"]');
const token = meta.content;
if (options.headers["X-CSRF-TOKEN"] !== token || options.headers.Accept !== "application/json" ||
    options.headers["Content-Type"] !== "application/json") throw Error("Wrong JSON or CSRF headers");

// Send directly with the successful call's credentials and CSRF token.
// The callback refuses these inputs before the sample can parse them.
const csrf = {"X-CSRF-TOKEN": token};
for (const [label, changes] of [
  ["below minimum", {body: '{"story_id":-1}'}],
  ["above maximum", {body: '{"story_id":256}'}],
  ["missing story_id", {body: "{}"}],
  ["cached object missing story_id", {body: "{ }"}],
  ["null story_id", {body: '{"story_id":null}'}],
  ["extra key", {body: '{"story_id":255,"extra":1}'}],
  ["malformed JSON", {body: "{"}],
  ["absent body", {body: null}],
  ["wrong content type", {headers: {...csrf, "Content-Type": "text/plain"}}],
  ["missing content type", {headers: csrf, body: new TextEncoder().encode(options.body)}]
]) {
  const response = await send(url, {...options, ...changes});
  if (response.status !== 400) throw Error(label + ": expected HTTP 400, got " + response.status);
}
const missingToken = await send(url, {...options, headers: {"Content-Type": "application/json"}});
if (missingToken.status !== 403) throw Error("Expected HTTP 403 for missing CSRF header");
const retry = await send(url, options);
if (retry.status !== 200 || (await retry.json()).story_id !== 255) throw Error("Lost authenticated session");

meta.remove();
await refuses({story_id: 255}, 0, "Missing CSRF token");
document.head.append(meta);
meta.content = "";
await refuses({story_id: 255}, 0, "Missing CSRF token");
meta.content = "wrong";
await refuses({story_id: 255}, 403);
meta.content = token;
const anonymous = await send(url, {...options, credentials: "omit"});
if (anonymous.status !== 401) throw Error("Expected HTTP 401");

if (!native) {
  const before = attempts.length;
  transport = async () => new Response("{");
  try {
    await call({story_id: 255});
    throw Error("Accepted malformed response JSON");
  } catch (error) {
    if (error.constructor !== SyntaxError || attempts.length !== before + 1) throw error;
  }
}

// Even a rejected fetch with the validator's exact error must fail a
// zero-attempt assertion. Use a valid input so execution reaches fetch.
transport = async () => { throw new TypeError("Invalid WebMCP input"); };
try {
  await refuses({story_id: 255});
} catch (error) {
  if (error.message !== 'Unexpected fetch attempt count for {"story_id":255}') throw error;
  return true;
} finally {
  window.fetch = send;
}
throw Error("Missed a rejected fetch");
