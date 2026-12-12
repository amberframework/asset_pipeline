require "../spec_helper"
require "../../../src/asset_pipeline/web_mcp"

# Nested input used by the schema contract.
struct WebMCPStoryFilter
  include JSON::Serializable
  getter tags : Array(String)
end

# Exercises the JSON field options supported by the tool declaration.
struct WebMCPStoryQuery
  include JSON::Serializable
  include JSON::Serializable::Strict

  @[JSON::Field(key: "storyId")]
  getter story_id : Int32
  getter filter : WebMCPStoryFilter?
  getter limit : UInt8 = 1
  getter weight : Float64?
  getter? archived : Bool = false

  @[JSON::Field(ignore: true)]
  getter secret : String = ""

  @[JSON::Field(ignore_deserialize: true)]
  getter response_only : String = ""
end

private def story_tool(tool_name = "stories.find", endpoint = "/stories", description = "Find a story")
  AssetPipeline::WebMCP::Tool.new(WebMCPStoryQuery, tool_name, description, endpoint)
end

describe AssetPipeline::WebMCP::Tool do
  it "describes the same fields and defaults accepted at the JSON perimeter" do
    tool = story_tool
    tool.to_json.should contain(%("name":"stories.find"))
    tool.to_json.should contain(%("inputSchema":{"type":"object"))
    schema = tool.input_schema.to_json
    schema.should contain(%("required":["storyId"]))
    schema.should contain(%("additionalProperties":false))
    schema.should contain(%("storyId":{"type":"integer","minimum":-2147483648,"maximum":2147483647}))
    schema.should contain(%("limit":{"type":"integer","minimum":0,"maximum":255}))
    schema.should contain(%("archived":{"type":"boolean"}))
    schema.should contain(%("weight":{"type":["number","null"]}))
    schema.should contain(%("filter":{"type":["object","null"]))
    schema.should contain(%("tags":{"type":"array","items":{"type":"string"}}))
    schema.should_not contain("secret")
    schema.should_not contain("response_only")
    WebMCPStoryQuery.from_json(%({"storyId":1,"limit":255})).limit.should eq(255)
    WebMCPStoryQuery.from_json(%({"storyId":1})).limit.should eq(1)
    expect_raises(JSON::ParseException) { WebMCPStoryQuery.from_json(%({"storyId":1,"limit":256})) }
    expect_raises(JSON::ParseException) { WebMCPStoryQuery.from_json("{}") }
  end

  it "accepts both name limits and rejects empty, longer and invalid names" do
    story_tool("x").tool_name.should eq("x")
    story_tool("a-Z.0_" + "x" * 122).tool_name.size.should eq(128)
    ["", "x" * 129, "space here", "é", "end\n"].each do |invalid|
      expect_raises(ArgumentError) { story_tool(invalid) }
    end
    expect_raises(ArgumentError) { story_tool(description: "") }
  end

  it "accepts root-relative paths only" do
    story_tool(endpoint: "/").endpoint.should eq("/")
    ["", "//other", "/\\other", "/\n/other", "https://other", "relative", "/stories#private"].each do |invalid|
      expect_raises(ArgumentError) { story_tool(endpoint: invalid) }
    end
  end
end

describe AssetPipeline::FrontLoader do
  describe "#render_web_mcp" do
    it "keeps each render local to one page and rejects duplicate registrations" do
      loader = AssetPipeline::FrontLoader.new
      loader.render_web_mcp([] of AssetPipeline::WebMCP::Tool).should eq("")
      html = loader.render_web_mcp([story_tool, story_tool("next")])
      html.should contain("stories.find")
      html.should contain("next")
      loader.render_web_mcp([story_tool]).should_not contain("next")
      expect_raises(ArgumentError) { loader.render_web_mcp([story_tool, story_tool]) }
    end

    it "quotes HTML boundaries including metadata, nonce and case-insensitive end tags" do
      html = AssetPipeline::FrontLoader.new.render_web_mcp(
        [story_tool(description: "</ScRiPt><script>alert(1)</script>")], nonce: %(" onload="bad))
      html.should contain(%(<script type="module" nonce="&quot; onload=&quot;bad">))
      html.scan(/<\/script>/i).size.should eq(1)
      html.should_not contain("<script>alert")
    end
  end
end
