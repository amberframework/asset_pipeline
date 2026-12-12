# WebMCP page tools in Amber V2

A Drafting Room editor can ask a browser agent to read story 255 in the open
project. The tool uses the same JSON action as the **Read story 255** button.
The action checks the current editor's session, CSRF token and access to the
story on every request.

## Run the example

From this checkout, run the [sample server](../samples/webmcp/server.cr).

```sh
shards-alpha install --frozen
crystal-alpha run samples/webmcp/server.cr
```

Open the printed loopback URL. The sample represents one fictional editor
with access to story 255. The button works in an ordinary browser. In a
secure context with the [December 10, 2026 WebMCP draft API](https://webmachinelearning.github.io/webmcp/#modelcontext),
try the following in the page console.

```js
const context = document.modelContext ?? navigator.modelContext;
const tools = await context.getTools();
const lookup = tools.find(tool => tool.name === "stories.find");
await context.executeTool(lookup, {story_id: 255});
```

The draft returns a JSON string containing the story ID and the title
"Review chapter one". Try 254 to exercise the server's permission check.
An empty object or 256 fails before a request is sent.

## Declare the tool in a view

Add the opt-in require and share the action's input type with the view.

```crystal
require "asset_pipeline/web_mcp"

struct StoryLookup
  include JSON::Serializable
  include JSON::Serializable::Strict

  getter story_id : UInt8
end

lookup = AssetPipeline::WebMCP::Tool.new(
  StoryLookup,
  tool_name: "stories.find",
  description: "Read a story in the current Drafting Room project.",
  endpoint: "/stories/find"
)
loader = AssetPipeline::FrontLoader.new
page_tools = loader.render_web_mcp([lookup])
```

In the signed-in layout, include [Amber's CSRF meta tag](https://github.com/amberframework/amber/blob/v2-dev/src/amber/pipes/csrf.cr)
once and insert the generated module as markup. For example, in ECR with the
current request's masked `csrf_token` and the `page_tools` string in scope, use

```html
<meta name="_csrf" content="<%= HTML.escape(csrf_token) %>">
<%= page_tools %>
```

Pass `nonce: response_nonce` to `render_web_mcp` if your Content Security
Policy uses a script nonce. Render once per document with only the tools
available on that page. Keep session-specific markup out of shared caches.
An empty tool list emits an empty string. The module is embedded at compile
time and needs no bundler or additional asset route.

The generated `inputSchema` for this lookup is

```json
{
  "type": "object",
  "properties": {
    "story_id": {"type": "integer", "minimum": 0, "maximum": 255}
  },
  "required": ["story_id"],
  "additionalProperties": false
}
```

The generator reads Crystal's typed instance variables. It handles strings,
booleans, integers, floats, arrays and nested serializable objects.
It honors `JSON::Field` keys, `ignore` and `ignore_deserialize`. Fields with
defaults can be omitted. Nilable fields can also be null. The tool rejects
undeclared keys and reserves `_method` and `_csrf`.

The browser checks that required fields are enumerable own properties and
arrays have an entry at every index. Strings can include supplementary Unicode
characters. An unpaired UTF-16 surrogate fails validation before the POST.

Integers must fit both their Crystal type and JavaScript's safe integer range.
Use a string for larger IDs. The tool also accepts finite `Float32` and
`Float64` inputs from −9,007,199,254,740,991 through 9,007,199,254,740,991,
including fractions. JavaScript can serialize a number such as `1e20` as an
integer token that Crystal reads through `Int64`. The shared bounds prevent
that overflow before the POST. Normal floating-point rounding still applies.

Use plain input fields for custom
converters, rooted fields, recursive models and multi-type unions. These
layouts are unsupported.

## Use the existing authorization boundary

* Choose a fixed root-relative route and a trusted description. Names must be
  unique per page, 1–128 ASCII letters, digits, underscores, periods or hyphens.
* Keep the existing authentication, CSRF and project authorization checks on
  the POST route. Parse the JSON body directly with
  `StoryLookup.from_json(body)`, look up the story within the signed-in
  editor's accessible project, and return only fields that editor can see.
  The [sample](../samples/webmcp/server.cr) shows the whole request and response.
  A schema describes input. The server decides who may act.
* The module reads the current `_csrf` meta value for each call, sends
  `X-CSRF-TOKEN` and JSON with same-origin credentials, and refuses redirects.
  Keep the meta value current when using single-use tokens. Missing tokens,
  failed requests and invalid JSON reject the invocation. Tool arguments
  cannot select a URL, method or headers.
* Expose only actions appropriate for an agent. For consequential changes,
  keep user confirmation in the application. Treat agent input and returned
  user content as untrusted.

The draft puts `registerTool` on `document.modelContext`. The module also
supports browsers with the earlier `navigator.modelContext.registerTool`.
It selects one context, forwards the execution abort signal, and registers
without additional exposed origins. If registration is unavailable it returns
quietly. If the browser refuses a tool, the module logs a console warning
with the tool name and browser error. Other tools can still register and
ordinary page controls remain usable. Some browsers support registration
before they support the console discovery and execution methods above.

## Verify

```sh
crystal-alpha spec spec/web/asset_pipeline/web_mcp_spec.cr
mkdir -p build
crystal-alpha build samples/webmcp/server.cr -o build/story-sample
crystal-alpha build fixtures/web_mcp/transport.cr -o build/transport
/usr/bin/ruby spec/web_mcp/chrome_spec.rb ./build/story-sample "$CHROME" "$CHROME_SHA256" ./build/transport
```

Supply the path and trusted executable SHA-256 for your pinned Chrome build.
The browser spec uses a temporary profile, the DevTools pipe and experimental
web platform features. It requires native discovery and execution for the
first case. It then isolates registration failures, navigator fallback and absent
APIs on separate pages. The transport fixture echoes the typed inputs it decodes
from real browser requests. The [WebMCP job](../.github/workflows/core.yml)
pins Chrome for Testing 158.0.8127.108 on Linux and checks both the archive
and executable before running these cases.
