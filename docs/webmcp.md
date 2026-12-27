# WebMCP page tools in Amber V2

A Drafting Room editor can ask a browser agent to read story 255 in the open
project. The tool uses the same JSON action as the **Read story 255** button.
The action checks the current editor's session, CSRF token and access to the
story on every request.

## Run the example

The [sample server](../samples/webmcp/server.cr) has its own lockfile for
Amber V2. Start at the repository root with Crystal 1.22.3 and Minecart.

```sh
cd samples/webmcp
shards-alpha install --frozen
crystal-alpha run -Dwithout_mt server.cr
```

Open the printed loopback URL. The sample represents one fictional editor
with access to story 255. The button works in an ordinary browser. In a
secure context with the [December 10, 2026 WebMCP draft API](https://webmachinelearning.github.io/webmcp/#modelcontext),
try the following in the page console. Discovery and execution require
`getTools` and `executeTool` on the context that received the registration.

```js
const context = typeof document.modelContext?.registerTool === "function"
  ? document.modelContext : navigator.modelContext;
const tools = await context.getTools();
const lookup = tools.find(tool => tool.name === "stories.find");
await context.executeTool(lookup, {story_id: 255});
const preview = tools.find(tool => tool.name === "stories.preview");
await context.executeTool(preview, {});
```

The draft returns a JSON string containing the story ID and the title
"Review chapter one". Try 254 to exercise the server's permission check.
The lookup requires an ID. An empty object or 256 fails before a lookup
request is sent. The preview defaults to story 255 when you pass `{}`.
Both actions check the editor's access to the requested story.

## Declare the tool in a view

FrontLoader previously had no WebMCP registration API. The optional require
adds typed page tools while leaving existing default imports unchanged.
Share the action's input type with the view.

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
once and insert the generated module as markup. The controller helper
`csrf_metatag` renders the masked token for the current session. In ECR, use

```html
<%= csrf_metatag %>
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
undeclared keys and reserves `_method` and `_csrf`. At the root, `_json`
is also reserved because Amber uses it to cache the request body. This
applies to field names and `JSON::Field` aliases. A nested `_json` is allowed.

When inspecting a generated schema in Crystal, read `collection_of_properties`.
The JSON Schema key remains `properties`. Leave `collection_of_parent_types`
empty for a root schema. During nested traversal the constructor temporarily
adds each active type and restores the supplied set even when a field fails.

Rendering allows **99 nested JSON objects and arrays** in the complete
declaration. The tools array and its tool object use two levels. Each
object schema and its `properties` object use two more along a field path.
A string schema uses one. A chain of 48 object schemas ending in a string
therefore reaches level 99. Adding an array schema to that path reaches
level 100 and raises `JSON::Error` with `Nesting of 100 is too deep`.
This limit applies to the generated declaration, including any nested
`type` or `required` arrays, independently of the request body limit.

The browser checks that required fields are enumerable own properties and
arrays have an entry at every index. The callback copies validated values
into a new document, reading each field once and ignoring custom serializers.
Strings can include supplementary Unicode
characters. An unpaired UTF-16 surrogate fails validation before the POST.

Integers must fit both their Crystal type and JavaScript's safe integer range.
Use a string for larger IDs. The tool also accepts finite `Float32` and
`Float64` inputs from −9,007,199,254,740,991 through 9,007,199,254,740,991,
including fractions. JavaScript can serialize a number such as `1e20` as an
integer token that Crystal reads through `Int64`. The shared bounds prevent
that overflow before the POST. Normal floating-point rounding still applies.

Use one concrete type per field, optionally combined with Nil. A nullable
object retains its declared fields. Two distinct object types in one union
fail at compile time even when both include `JSON::Serializable`.
Abstract classes, modules and any class that has subclasses fail at compile
time too, including a concrete or abstract base that uses
`use_json_discriminator`: declare the leaf subclass instead.
Use plain fields for custom converters and rooted fields. Recursive models
are unsupported.

## Read the POST behind Amber V2 CSRF

The [sample pipeline](../samples/webmcp/application.cr) loads the session,
[checks the editor and request headers](../samples/webmcp/src/require_editor.cr),
then calls Amber's CSRF pipe before dispatching `StoryController#find`.

```crystal
pipeline :web do
  plug Amber::Pipe::Session.new
  plug RequireEditor.new
  plug Amber::Pipe::CSRF.new
end
```

[CSRF](https://github.com/amberframework/amber/blob/a845d274d6f7812361c40036d38035ad5de1fa08/src/amber/pipes/csrf.cr#L53-L55)
looks up `context.params["_csrf"]?` before checking `X-CSRF-TOKEN`. Even
with the header present, that lookup can consume the request stream.
When the request is an empty JSON object, use
[`request.read_document_body`](https://github.com/amberframework/amber/blob/0ebea9c8314bcfc6a166840e43715888d6c68099/src/amber/router/request.cr#L173-L179)
to read the original bytes on Amber beta.26. An empty object contributes
zero fields to the parsed parameters, including `_json`.
The [earlier reader](https://github.com/amberframework/amber/blob/a845d274d6f7812361c40036d38035ad5de1fa08/src/amber/router/parsers/json.cr)
kept the document under `_json` for bodies longer than two characters.
The sample checks that parameter first. Amber introduced the shared
document cache with the [typed `params.json_as` reader](https://github.com/amberframework/amber/commit/c3ef02b894c6e3f3862b6896df1e1db8479d7da7).
On earlier versions a second read would touch the exhausted stream, so a
missing parameter ends the request with HTTP 400.

The preview tool sends `{ }` for a story with an omitted ID. The sample
accepts a fixed-length body of 3 through 64 bytes, including valid JSON
whitespace. The three-byte object previews story 255. The same object
returns HTTP 400 for lookup, which requires an ID. A missing body, `{}`
or a body of 65 bytes returns HTTP 400 on either route.

Crystal's JSON decoder applies a non-nil field's default to an explicit
`null` as well as an omitted field. The preview action checks Amber's cached
parameter for `null` so only omission selects the current story. The browser
also rejects null for this non-nil field before dispatch.

The [story action](../samples/webmcp/src/controllers/story_controller.cr)
uses the complete document so a quoted ID or extra field still fails validation.

```crystal
private def cached_document : String?
  params = request.params
  StoryDocument.read(request, params["_json"]?, params.responds_to?(:json_as))
end
```

The [document reader](../samples/webmcp/src/story_document.cr) selects one
source using the declared body length, the parameter and the presence of
Amber's document cache. The sample requires a single decimal
`Content-Length` field and a document with exactly that many bytes.
Each action returns HTTP 400 when the helper returns nil. The sample
accepts the browser's fixed-length `application/json` POST, up to 64 bytes
(`settings.params.max_document_body_bytes`). The route has no path parameters
and rejects query strings because those parameters take precedence over JSON.
A submitted `_json` field can also shadow the cached document. For this
single-byte ID schema, a nested lookup is shorter than the enclosing body,
so the action requires the full byte count. The outer pipe maps malformed
JSON to HTTP 400 even when parameter parsing fails before the action.

## Use the existing authorization boundary

* Choose a fixed root-relative route and a trusted description. Names must be
  unique per page, 1–128 ASCII letters, digits, underscores, periods or hyphens.
* Keep the existing authentication, CSRF and project authorization checks on
  the POST route. In your app, replace the sample's single allowed ID with
  a lookup scoped to the signed-in editor's project. Return only fields that
  editor can see.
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

The callback also works when the browser omits the signal. An active
signal is passed directly to `fetch`. If it is already canceled, the
callback rejects with the caller's abort reason. Native execution can
wrap a rejected callback in `OperationError`.

## Verify

From the repository root, run the library specs and the
[Amber integration spec](../samples/webmcp/spec/story_controller_spec.cr).
Its request stream raises on a second read after EOF.
The shared compile-error helper previously invoked `crystal` by name. It now
runs `crystal-alpha` by default. Set `CRYSTAL`
to the compiler executable when running a compatibility check with another
toolchain.

```sh
shards-alpha install --frozen
crystal-alpha spec spec/web/asset_pipeline/web_mcp_spec.cr spec/web/support/phase04_compile_check_spec.cr
mkdir -p build
(
  cd samples/webmcp
  shards-alpha install --frozen
  crystal-alpha spec -Dwithout_mt
  crystal-alpha build -Dwithout_mt server.cr -o ../../build/story-sample
)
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
