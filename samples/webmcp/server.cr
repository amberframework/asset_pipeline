require "http/server"
require "random/secure"
require "../../src/asset_pipeline/web_mcp"

# A lookup in the sample editor's one visible project.
struct StoryLookup
  include JSON::Serializable
  include JSON::Serializable::Strict

  getter story_id : UInt8
end

# Only the fields visible to the sample editor are returned.
struct StorySummary
  include JSON::Serializable

  def initialize(@story_id : UInt8, @title : String)
  end
end

# One fictional signed-in editor for this loopback-only demo.
session_id = Random::Secure.hex(32)
csrf_token = Random::Secure.hex(32)
lookup = AssetPipeline::WebMCP::Tool.new(
  StoryLookup, "stories.find", "Read a story in the current Drafting Room project.", "/stories/find"
)
scripts = AssetPipeline::FrontLoader.new.render_web_mcp([lookup])
page = <<-HTML
  <!doctype html>
  <html lang="en"><head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="_csrf" content="#{csrf_token}">
    <title>Drafting Room · Story lookup</title>
    #{scripts}
  </head><body>
    <main>
      <h1>Drafting Room</h1>
      <p>Signed in as the sample editor. This project contains story 255.</p>
      <button type="button">Read story 255</button>
      <output aria-live="polite"></output>
    </main>
    <script type="module">
      document.querySelector("button").onclick = async () => {
        const response = await fetch("/stories/find", {
          method: "POST", redirect: "error",
          headers: {"Content-Type": "application/json", "X-CSRF-TOKEN": document.querySelector('meta[name="_csrf"]').content},
          body: JSON.stringify({story_id: 255})
        });
        document.querySelector("output").textContent = response.ok ? (await response.json()).title : "Story unavailable";
      };
    </script>
  </body></html>
  HTML

server = HTTP::Server.new do |context|
  request = context.request
  response = context.response
  response.headers["Cache-Control"] = "no-store"
  if request.hostname != "127.0.0.1"
    response.respond_with_status(403)
  elsif request.method == "GET" && request.path == "/"
    response.headers["Set-Cookie"] = "editor=#{session_id}; Path=/; HttpOnly; SameSite=Strict"
    response.content_type = "text/html; charset=utf-8"
    response.print(page)
  elsif request.method == "POST" && request.path == "/stories/find"
    cookie = request.cookies["editor"]?
    body = request.body
    if !cookie || cookie.value != session_id
      response.respond_with_status(401)
    elsif request.headers["X-CSRF-TOKEN"]? != csrf_token
      response.respond_with_status(403)
    elsif !body || request.headers["Content-Type"]? != "application/json"
      response.respond_with_status(400)
    else
      begin
        query = StoryLookup.from_json(body)
        if query.story_id == 255
          response.content_type = "application/json"
          response.print(StorySummary.new(query.story_id, "Review chapter one").to_json)
        else
          response.respond_with_status(403)
        end
      rescue JSON::ParseException
        response.respond_with_status(400)
      end
    end
  else
    response.respond_with_status(404)
  end
end
address = server.bind_tcp("127.0.0.1", 0)
STDOUT.print("http://127.0.0.1:#{address.port}/\n")
STDOUT.flush
server.listen
