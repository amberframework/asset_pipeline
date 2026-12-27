require "amber"
require "../../../../src/asset_pipeline/web_mcp"
require "../story_lookup"
require "../story_preview"
require "../story_summary"

# Serves a fictional editor with access to one story on loopback.
class StoryController < Amber::Controller::Base
  LOOKUP = AssetPipeline::WebMCP::Tool.new(
    StoryLookup, "stories.find", "Read a story in the current Drafting Room project.", "/stories/find"
  )
  PREVIEW = AssetPipeline::WebMCP::Tool.new(
    StoryPreview, "stories.preview", "Preview a story, defaulting to the current story.", "/stories/preview"
  )
  PAGE_TOOLS = AssetPipeline::FrontLoader.new.render_web_mcp([LOOKUP, PREVIEW])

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
    return refuse(:bad_request) unless document = cached_document
    read_story(StoryLookup.from_json(document).story_id)
  rescue JSON::ParseException
    refuse(:bad_request)
  end

  # Applies the default only after decoding a complete JSON object.
  def preview : String
    return refuse(:bad_request) unless document = cached_document
    # JSON::Serializable treats null like omission for a defaulted UInt8.
    # Amber preserves the explicit null in its cached parameter list.
    return refuse(:bad_request) if request.params["story_id"]? == "null"
    read_story(StoryPreview.from_json(document).story_id)
  rescue JSON::ParseException
    refuse(:bad_request)
  end

  private def cached_document : String?
    # The preview tool sends three bytes for an empty object, even when
    # the current Amber reader also accepts a two-byte document.
    length = request.content_length
    return unless length && length >= 3_u8

    # Earlier Amber versions kept the document in _json. An empty object
    # now has zero fields, and the request still holds the bytes read by CSRF.
    document = request.params["_json"]? || request.read_document_body
    # A submitted _json field can shadow the document with a shorter value.
    document if document.bytesize == length
  end

  private def read_story(story_id : UInt8) : String
    return refuse(:forbidden) unless story_id == 255_u8

    response.content_type = "application/json"
    StorySummary.new(story_id, "Review chapter one").to_json
  end

  private def refuse(status : HTTP::Status) : String
    response.status = status
    ""
  end
end
