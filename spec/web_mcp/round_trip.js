const context = document.modelContext ?? navigator.modelContext;
const [tool, ...others] = await context.getTools();
if (others.length || tool?.name !== "stories.find") throw Error("missing or duplicate tool");
const schema = typeof tool.inputSchema === "string" ? JSON.parse(tool.inputSchema) : tool.inputSchema;
if (schema.required[0] !== "story_id" || schema.properties.story_id.maximum !== 255) {
  throw Error("wrong input schema");
}

const requests = [];
const send = window.fetch;
window.fetch = async (url, options) => {
  const response = await send(url, options);
  requests.push({url, options, status: response.status});
  return response;
};
const call = input => context.executeTool(tool, input);
async function refuses(input, expectedStatus) {
  const before = requests.length;
  try { await call(input); }
  catch (error) {
    const expectedCount = before + (expectedStatus ? 1 : 0);
    if (requests.length !== expectedCount || (expectedStatus && requests.at(-1).status !== expectedStatus)) {
      throw Error("wrong request count or HTTP refusal for " + JSON.stringify(input));
    }
    return;
  }
  throw Error("accepted " + JSON.stringify(input));
}

const result = await call({story_id: 255});
const story = typeof result === "string" ? JSON.parse(result) : result;
if (story.story_id !== 255 || story.title !== "Review chapter one") throw Error("wrong story");
const [{url, options, status}] = requests;
if (status !== 200 || url.href !== location.origin + "/stories/find" || options.method !== "POST" ||
    options.mode !== "same-origin" || options.credentials !== "same-origin" || options.redirect !== "error") {
  throw Error("request left the session contract");
}
await refuses({story_id: 256});
await refuses({});
await refuses({story_id: "255"});
await refuses({story_id: 255, endpoint: "//example.invalid/"});
await refuses({story_id: 254}, 403);
const meta = document.querySelector('meta[name="_csrf"]');
const token = meta.content;
meta.content = "";
await refuses({story_id: 255});
meta.content = "wrong";
await refuses({story_id: 255}, 403);
meta.content = token;
const anonymous = await send(url, {...options, credentials: "omit"});
return anonymous.status === 401;
