require "amber"
require "../../../../src/asset_pipeline/web_mcp"
require "../story_lookup"
require "../story_summary"

# Serves a fictional editor with access to one story on loopback.
class StoryController < Amber::Controller::Base
  LOOKUP = AssetPipeline::WebMCP::Tool.new(
    StoryLookup, "stories.find", "Read a story in the current Drafting Room project.", "/stories/find"
  )
  PAGE_TOOLS = AssetPipeline::FrontLoader.new.render_web_mcp([LOOKUP])

  # Starts the demo session and renders its masked token on each visit.
  def index : String
    session["editor"] = "demo"
    response.content_type = "text/html; charset=utf-8"
    <<-HTML
      <!doctype html>
      <html lang="en"><head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        #{csrf_metatag}
        <title>Drafting Room · Story lookup</title>
        #{PAGE_TOOLS}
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
  end

  # Decodes the whole document Amber cached while looking for _csrf.
  def find : String
    document = request.params["_json"]?
    # A JSON field named _json can replace the cache entry with a shorter value.
    return refuse(:bad_request) unless document && document.bytesize == request.content_length

    query = StoryLookup.from_json(document)
    return refuse(:forbidden) unless query.story_id == 255_u8

    response.content_type = "application/json"
    StorySummary.new(query.story_id, "Review chapter one").to_json
  rescue JSON::ParseException
    refuse(:bad_request)
  end

  private def refuse(status : HTTP::Status) : String
    response.status = status
    ""
  end
end
