const context = document.modelContext;
const [tool, ...others] = native ? await context.getTools() : [window.captured];
if (others.length || tool?.name !== "stories.find") throw Error("missing or duplicate tool");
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
