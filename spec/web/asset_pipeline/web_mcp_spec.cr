require "../spec_helper"
require "../../../src/asset_pipeline/web_mcp"

# Nested input used by the schema contract.
struct WebMCPStoryFilter
  include JSON::Serializable
  @[JSON::Field(key: "tags")]
  getter list_of_tags : Array(String)
end

# Exercises the JSON field options supported by the tool declaration.
struct WebMCPStoryQuery
  include JSON::Serializable
  include JSON::Serializable::Strict

  @[JSON::Field(key: "storyId")]
  getter story_id : UInt8
  getter filter : WebMCPStoryFilter?
  getter limit : UInt8 = 1
  getter weight : Float64?
  getter? archived : Bool = false

  @[JSON::Field(ignore: true)]
  getter secret : String = ""

  @[JSON::Field(ignore_deserialize: true)]
  getter response_only : String = ""
end

# An abstract discriminator base and its concrete subclass.
abstract class WebMCPShape
  include JSON::Serializable
  use_json_discriminator "type", {point: WebMCPPoint}
  getter type : String
end

class WebMCPPoint < WebMCPShape
  @[JSON::Field(key: "x")]
  getter horizontal_position : UInt8
end

# A concrete discriminator base, its leaf subclass and a nullable holder.
class WebMCPConcreteShape
  include JSON::Serializable
  use_json_discriminator "type", {point: WebMCPConcretePoint}
  getter type : String
end

class WebMCPConcretePoint < WebMCPConcreteShape
  @[JSON::Field(key: "x")]
  getter horizontal_position : UInt8
end

struct WebMCPConcretePointEnvelope
  include JSON::Serializable
  getter shape : WebMCPConcretePoint?
end

private def story_tool(tool_name : String = "stories.find", endpoint : String = "/stories", description : String = "Find a story") : AssetPipeline::WebMCP::Tool
  AssetPipeline::WebMCP::Tool.new(WebMCPStoryQuery, tool_name, description, endpoint)
end

# Reusing a type in a sibling field is independent of recursion.
struct WebMCPFilterPair
  include JSON::Serializable
  getter first : WebMCPStoryFilter
  getter second : WebMCPStoryFilter
end

# A recursive JSON object cannot be represented by a finite inline schema.
class WebMCPNestedInput
  include JSON::Serializable
  getter child : WebMCPNestedInput?
end

# A payload must not choose the route's HTTP method.
struct WebMCPMethodOverride
  include JSON::Serializable
  @[JSON::Field(key: "_method")]
  getter override_method : String
end

struct WebMCPCsrfOverride
  include JSON::Serializable
  @[JSON::Field(key: "_csrf")]
  getter request_token : String
end

struct WebMCPDocumentKey
  include JSON::Serializable
  getter _json : String
end

struct WebMCPDocumentAlias
  include JSON::Serializable
  @[JSON::Field(key: "_json")]
  getter document : String
end

struct WebMCPNestedDocument
  include JSON::Serializable
  getter filter : WebMCPDocumentAlias
end

struct WebMCPDuplicateKey
  include JSON::Serializable
  @[JSON::Field(key: "storyId")]
  getter first_id : UInt8
  @[JSON::Field(key: "storyId")]
  getter second_id : UInt8
end

# Both this object and its child enter the ancestor set before the key fails.
struct WebMCPNestedOverride
  include JSON::Serializable
  getter filter : WebMCPCsrfOverride
end

describe AssetPipeline::WebMCP::Schema do
  describe ".new" do
    it "maps a primitive array to its element schema" do
      AssetPipeline::WebMCP::Schema.new(Array(String)).to_json.should eq(%({"type":"array","items":{"type":"string"}}))
    end

    context "at the boundary of exact JavaScript integers" do
      it "limits wider IDs to the safe range" do
        AssetPipeline::WebMCP::Schema.new(Int64).to_json.should eq(%({"type":"integer","minimum":-9007199254740991,"maximum":9007199254740991}))
        AssetPipeline::WebMCP::Schema.new(UInt64).to_json.should eq(%({"type":"integer","minimum":0,"maximum":9007199254740991}))
        AssetPipeline::WebMCP::Schema.new(Int128).to_json.should eq(%({"type":"integer","minimum":-9007199254740991,"maximum":9007199254740991}))
        AssetPipeline::WebMCP::Schema.new(UInt128).to_json.should eq(%({"type":"integer","minimum":0,"maximum":9007199254740991}))
      end

      it "bounds both floating types before JavaScript can emit oversized integer tokens" do
        expected = %({"type":"number","minimum":-9007199254740991,"maximum":9007199254740991})
        AssetPipeline::WebMCP::Schema.new(Float32).to_json.should eq(expected)
        AssetPipeline::WebMCP::Schema.new(Float64).to_json.should eq(expected)
      end
    end

    it "allows the same nested type on separate branches" do
      schema = AssetPipeline::WebMCP::Schema.new(WebMCPFilterPair).to_json
      schema.scan(/"tags":/).size.should eq(2)
    end

    context "with a caller-owned ancestor set" do
      it "detects the active parent at its child and releases it on return" do
        collection_of_parent_types = Set{"Other"}
        original = collection_of_parent_types.dup
        collection_of_parent_types.includes?("WebMCPNestedInput").should be_false
        expect_raises(ArgumentError, /\ARecursive WebMCP input: WebMCPNestedInput\z/) do
          AssetPipeline::WebMCP::Schema.new(WebMCPNestedInput, collection_of_parent_types)
        end
        collection_of_parent_types.should eq(original)
        schema = AssetPipeline::WebMCP::Schema.new(WebMCPStoryFilter, collection_of_parent_types: collection_of_parent_types)
        collection_of_properties = schema.collection_of_properties
        raise "Missing filter properties" unless collection_of_properties
        collection_of_properties.has_key?("tags").should be_true
        schema.to_json.should contain(%("properties":{"tags":))
        collection_of_parent_types.should eq(original)
      end

      it "preserves a caller's entry when the first nested field collides with it" do
        collection_of_parent_types = Set{"Other", "WebMCPStoryFilter"}
        original = collection_of_parent_types.dup
        expect_raises(ArgumentError, /\ARecursive WebMCP input: WebMCPStoryFilter\z/) do
          AssetPipeline::WebMCP::Schema.new(WebMCPFilterPair, collection_of_parent_types)
        end
        collection_of_parent_types.should eq(original)
        expect_raises(ArgumentError, /\ARecursive WebMCP input: WebMCPStoryFilter\z/) do
          AssetPipeline::WebMCP::Schema.new(WebMCPStoryFilter, collection_of_parent_types)
        end
        collection_of_parent_types.should eq(original)
        collection_of_parent_types.delete("WebMCPStoryFilter").should be_true
        schema = AssetPipeline::WebMCP::Schema.new(WebMCPFilterPair, collection_of_parent_types)
        schema.to_json.scan(/"tags":/).size.should eq(2)
        collection_of_parent_types.should eq(Set{"Other"})
      end

      it "unwinds both frames on a reserved key and reuses the set for sibling fields" do
        collection_of_parent_types = Set{"Other"}
        original = collection_of_parent_types.dup
        before = AssetPipeline::WebMCP::Schema.new(WebMCPFilterPair, collection_of_parent_types).to_json
        before.scan(/"tags":/).size.should eq(2)
        collection_of_parent_types.should eq(original)
        expect_raises(ArgumentError, /\AReserved Amber request parameter: _csrf\z/) do
          AssetPipeline::WebMCP::Schema.new(WebMCPNestedOverride, collection_of_parent_types)
        end
        collection_of_parent_types.should eq(original)
        AssetPipeline::WebMCP::Schema.new(WebMCPFilterPair, collection_of_parent_types).to_json.should eq(before)
        collection_of_parent_types.should eq(original)
      end

      it "requires a set for the shared recursion path" do
        status, output = Phase04CompileCheck.run(<<-CR, ["--no-color"])
          require "../../src/asset_pipeline/web_mcp/schema"
          AssetPipeline::WebMCP::Schema.new(String, ["Other"])
          CR
        status.success?.should be_false
        output.should contain("to be Set(String), not Array(String)")
      end
    end

    context "just past the boundary of finite schemas" do
      it "requires a concrete floating-point type" do
        status, output = Phase04CompileCheck.run(<<-CR, ["--no-color"])
          require "../../src/asset_pipeline/web_mcp/schema"
          AssetPipeline::WebMCP::Schema.new(Float)
          CR
        status.success?.should be_false
        output.should contain("Unsupported WebMCP field type Float")
      end

      it "rejects custom converters and rooted fields at compile time" do
        [%(converter: Time::EpochConverter), %(root: "data")].each do |option|
          status, output = Phase04CompileCheck.run(<<-CR, ["--no-color"])
            require "../../src/asset_pipeline/web_mcp/schema"
            struct CustomInput
              include JSON::Serializable
              @[JSON::Field(#{option})]
              getter event_time : Time
            end
            AssetPipeline::WebMCP::Schema.new(CustomInput)
            CR
          status.success?.should be_false
          output.should contain("WebMCP requires a plain JSON field for CustomInput.event_time")
        end
      end

      it "rejects unions with multiple non-nil types at compile time" do
        status, output = Phase04CompileCheck.run(<<-CR, ["--no-color"])
          require "../../src/asset_pipeline/web_mcp/schema"
          AssetPipeline::WebMCP::Schema.new(Bool | String)
          CR
        status.success?.should be_false
        output.should contain("Unsupported WebMCP field type (Bool | String)")
      end

      it "rejects an input that contains itself" do
        expect_raises(ArgumentError, /\ARecursive WebMCP input: WebMCPNestedInput\z/) { AssetPipeline::WebMCP::Schema.new(WebMCPNestedInput) }
      end
    end

    it "stores numeric ceilings as UInt64 and omits bounds for strings" do
      # JSON numbers alone cannot distinguish signed from unsigned storage.
      AssetPipeline::WebMCP::Schema.new(Int8).maximum.class.should eq(UInt64)
      AssetPipeline::WebMCP::Schema.new(UInt32).maximum.class.should eq(UInt64)
      AssetPipeline::WebMCP::Schema.new(Int128).maximum.class.should eq(UInt64)
      AssetPipeline::WebMCP::Schema.new(UInt128).maximum.class.should eq(UInt64)
      AssetPipeline::WebMCP::Schema.new(Float32).maximum.class.should eq(UInt64)
      AssetPipeline::WebMCP::Schema.new(Float64).maximum.class.should eq(UInt64)
      AssetPipeline::WebMCP::Schema.new(Int128).minimum.class.should eq(Int64)
      AssetPipeline::WebMCP::Schema.new(String).maximum.should be_nil
    end

    context "at the boundary of one concrete object type" do
      it "keeps the required fields of a nullable object" do
        schema = AssetPipeline::WebMCP::Schema.new(WebMCPStoryFilter?).to_json
        schema.should eq(%({"type":["object","null"],"properties":{"tags":{"type":"array","items":{"type":"string"}}},"required":["tags"],"additionalProperties":false}))
      end
    end

    context "at the boundary of a concrete subclass" do
      it "keeps the inherited discriminator and the subclass's own required field" do
        schema = AssetPipeline::WebMCP::Schema.new(WebMCPPoint).to_json
        schema.should eq(%({"type":"object","properties":{"type":{"type":"string"},"x":{"type":"integer","minimum":0,"maximum":255}},"required":["type","x"],"additionalProperties":false}))
      end
    end

    it "keeps a leaf subclass's required field, root and nullable, when its discriminator base is concrete" do
      point = %({"type":"object","properties":{"type":{"type":"string"},"x":{"type":"integer","minimum":0,"maximum":255}},"required":["type","x"],"additionalProperties":false})
      AssetPipeline::WebMCP::Schema.new(WebMCPConcretePoint).to_json.should eq(point)
      nullable = point.sub(%("type":"object"), %("type":["object","null"]))
      AssetPipeline::WebMCP::Schema.new(WebMCPConcretePointEnvelope).to_json.should eq(%({"type":"object","properties":{"shape":#{nullable}},"required":[],"additionalProperties":false}))
    end

    context "just past the boundary of a concrete subclass" do
      {
        "Shape"                    => "Shape",
        "Envelope(Shape)"          => "Shape",
        "Envelope(Shape?)"         => "Shape",
        "ShapeModule"              => "ShapeModule",
        "ConcreteShape"            => "ConcreteShape",
        "Envelope(ConcreteShape)"  => "ConcreteShape",
        "Envelope(ConcreteShape?)" => "ConcreteShape",
      }.each do |type, rejected|
        it "rejects #{type} before reflecting its fields" do
          status, output = Phase04CompileCheck.run(<<-CR, ["--no-color"])
            require "../../src/asset_pipeline/web_mcp/schema"
            abstract class Shape
              include JSON::Serializable
              use_json_discriminator "type", {point: Point}
              getter type : String
            end
            class Point < Shape
              @[JSON::Field(key: "x")]
              getter horizontal_position : UInt8
            end
            module ShapeModule
              include JSON::Serializable
            end
            class ConcreteShape
              include JSON::Serializable
              use_json_discriminator "type", {point: ConcretePoint}
              getter type : String
            end
            class ConcretePoint < ConcreteShape
              @[JSON::Field(key: "x")]
              getter horizontal_position : UInt8
            end
            struct Envelope(T)
              include JSON::Serializable
              getter shape : T
            end
            AssetPipeline::WebMCP::Schema.new(#{type})
            CR
          status.success?.should be_false
          output.should contain("Unsupported WebMCP field type #{rejected}")
        end
      end
    end

    context "just past the boundary of one concrete object type" do
      it "rejects two serializable alternatives even when the field also permits nil" do
        ["DraftQuery | PublishedQuery", "DraftQuery | PublishedQuery | Nil"].each do |alternatives|
          status, output = Phase04CompileCheck.run(<<-CR, ["--no-color"])
            require "../../src/asset_pipeline/web_mcp/schema"
            struct DraftQuery
              include JSON::Serializable
              getter draft_id : UInt8
            end
            struct PublishedQuery
              include JSON::Serializable
              getter publication_id : UInt8
            end
            struct StoryRequest
              include JSON::Serializable
              getter query : #{alternatives}
            end
            AssetPipeline::WebMCP::Schema.new(StoryRequest)
            CR
          status.success?.should be_false
          output.should contain("Unsupported WebMCP field type (#{alternatives})")
        end
      end
    end
  end
end

describe AssetPipeline::WebMCP::Tool do
  describe ".new" do
    it "describes the same fields and defaults accepted at the JSON perimeter" do
      tool = story_tool
      tool.to_json.should contain(%("name":"stories.find"))
      tool.to_json.should contain(%("inputSchema":{"type":"object"))
      schema = tool.input_schema.to_json
      schema.should contain(%("required":["storyId"]))
      schema.should contain(%("additionalProperties":false))
      schema.should contain(%("storyId":{"type":"integer","minimum":0,"maximum":255}))
      schema.should contain(%("limit":{"type":"integer","minimum":0,"maximum":255}))
      schema.should contain(%("archived":{"type":"boolean"}))
      schema.should contain(%("weight":{"type":["number","null"],"minimum":-9007199254740991,"maximum":9007199254740991}))
      schema.should contain(%("filter":{"type":["object","null"]))
      schema.should contain(%("tags":{"type":"array","items":{"type":"string"}}))
      schema.should_not contain("secret")
      schema.should_not contain("response_only")
      WebMCPStoryQuery.from_json(%({"storyId":1,"limit":0})).limit.should eq(0)
      WebMCPStoryQuery.from_json(%({"storyId":1,"limit":255})).limit.should eq(255)
      WebMCPStoryQuery.from_json(%({"storyId":1})).limit.should eq(1)
      expect_raises(JSON::SerializableError, /Can't read UInt8.*\n  parsing WebMCPStoryQuery#limit/) { WebMCPStoryQuery.from_json(%({"storyId":1,"limit":-1})) }
      expect_raises(JSON::SerializableError, /Can't read UInt8.*\n  parsing WebMCPStoryQuery#limit/) { WebMCPStoryQuery.from_json(%({"storyId":1,"limit":256})) }
    end

    it "accepts only byte-sized story IDs under the declared alias" do
      WebMCPStoryQuery.from_json(%({"storyId":0})).story_id.should eq(0_u8)
      WebMCPStoryQuery.from_json(%({"storyId":255})).story_id.should eq(255_u8)
      expect_raises(JSON::SerializableError, /Can't read UInt8.*\n  parsing WebMCPStoryQuery#storyId/) do
        WebMCPStoryQuery.from_json(%({"storyId":-1}))
      end
      expect_raises(JSON::SerializableError, /Can't read UInt8.*\n  parsing WebMCPStoryQuery#storyId/) do
        WebMCPStoryQuery.from_json(%({"storyId":256}))
      end
      expect_raises(JSON::SerializableError, /\AMissing JSON attribute: storyId\n/) do
        WebMCPStoryQuery.from_json("{}")
      end
    end

    it "accepts a concrete subclass of a discriminator base as the tool input" do
      tool = AssetPipeline::WebMCP::Tool.new(WebMCPPoint, "shapes.point", "Place a point", "/points")
      tool.input_schema.list_of_required_keys.should eq(["type", "x"])
    end

    it "rejects an abstract discriminator base as the tool input" do
      status, output = Phase04CompileCheck.run(<<-CR, ["--no-color"])
        require "../../src/asset_pipeline/web_mcp/tool"
        abstract class Root
          include JSON::Serializable
          use_json_discriminator "type", {left: Left}
          getter type : String
        end
        class Left < Root
          getter left_id : UInt8
        end
        AssetPipeline::WebMCP::Tool.new(Root, "find", "Find", "/stories")
        CR
      status.success?.should be_false
      output.should contain("Unsupported WebMCP field type Root")
    end

    context "at the boundary of valid names and paths" do
      it "accepts the shortest and longest names and the root path" do
        story_tool(endpoint: "/").endpoint.should eq("/")
        story_tool(endpoint: "/!?q=1").endpoint.should eq("/!?q=1")
        story_tool("x").tool_name.should eq("x")
        story_tool("a-Z.0_" + "x" * 122).tool_name.size.should eq(128)
      end

      it "accepts a one-character description" do
        story_tool(description: "X").description.should eq("X")
      end
    end

    context "just past the boundary of a valid declaration" do
      it "rejects missing and malformed names and missing descriptions" do
        ["", "x" * 129, "space here", "é", "end\n"].each do |invalid|
          expect_raises(ArgumentError, /\AInvalid WebMCP tool name or description\z/) { story_tool(invalid) }
        end
        expect_raises(ArgumentError, /\AInvalid WebMCP tool name or description\z/) { story_tool(description: "") }
      end

      it "refuses to let a tool override the HTTP method" do
        expect_raises(ArgumentError, /\AReserved Amber request parameter: _method\z/) do
          AssetPipeline::WebMCP::Tool.new(WebMCPMethodOverride, "find", "Find", "/stories")
        end
      end

      it "refuses a field aliased to the CSRF parameter" do
        expect_raises(ArgumentError, /\AReserved Amber request parameter: _csrf\z/) do
          AssetPipeline::WebMCP::Tool.new(WebMCPCsrfOverride, "find", "Find", "/stories")
        end
      end

      it "refuses a root field named for the cached Amber document" do
        expect_raises(ArgumentError, /\AReserved Amber request parameter: _json\z/) do
          AssetPipeline::WebMCP::Tool.new(WebMCPDocumentKey, "find", "Find", "/stories")
        end
      end

      it "refuses a root alias for the cached Amber document" do
        expect_raises(ArgumentError, /\AReserved Amber request parameter: _json\z/) do
          AssetPipeline::WebMCP::Tool.new(WebMCPDocumentAlias, "find", "Find", "/stories")
        end
      end

      it "allows the same alias one level below the request parameters" do
        tool = AssetPipeline::WebMCP::Tool.new(WebMCPNestedDocument, "find", "Find", "/stories")
        tool.input_schema.to_json.should contain(%("filter":{"type":"object","properties":{"_json":{"type":"string"}}))
      end

      it "refuses two fields with the same JSON key" do
        expect_raises(ArgumentError, /\ADuplicate WebMCP input key: storyId\z/) do
          AssetPipeline::WebMCP::Tool.new(WebMCPDuplicateKey, "find", "Find", "/stories")
        end
      end

      it "rejects missing and nonlocal paths" do
        ["", "//other", "/\\other", "/\n/other", "/\0", "/ ", "/\x7f", "https://other", "relative", "/stories#private"].each do |invalid|
          expect_raises(ArgumentError, /\AWebMCP requires a root-relative endpoint\z/) { story_tool(endpoint: invalid) }
        end
      end
    end
  end
end

# Each layer emits one schema object and one properties object.
struct WebMCPEnvelope(T)
  include JSON::Serializable
  getter child : T
end

alias WebMCPDepth0 = String
{% for level in 1..47 %}
  alias WebMCPDepth{{level}} = WebMCPEnvelope(WebMCPDepth{{level - 1}})
{% end %}

describe AssetPipeline::FrontLoader do
  describe "#render_web_mcp" do
    it "keeps each render local to one page" do
      loader = AssetPipeline::FrontLoader.new
      html = loader.render_web_mcp([story_tool, story_tool("next")])
      html.should contain("stories.find")
      html.should contain("next")
      loader.render_web_mcp([story_tool]).should_not contain("next")
    end

    context "at the boundary of an empty page" do
      it "emits nothing when tools are missing" do
        AssetPipeline::FrontLoader.new.render_web_mcp([] of AssetPipeline::WebMCP::Tool).should eq("")
      end
    end

    context "just past the boundary of unique page names" do
      it "rejects the first duplicate" do
        loader = AssetPipeline::FrontLoader.new
        expect_raises(ArgumentError, /\ADuplicate WebMCP tool name\z/) { loader.render_web_mcp([story_tool, story_tool]) }
      end
    end

    it "quotes HTML boundaries including metadata, nonce and case-insensitive end tags" do
      html = AssetPipeline::FrontLoader.new.render_web_mcp(
        [story_tool(description: "</ScRiPt><script>alert(1)</script>")], nonce: %(" onload="bad))
      html.should contain(%(<script type="module" nonce="&quot; onload=&quot;bad">))
      html.scan(/<\/script>/i).size.should eq(1)
      html.should_not contain("<script>alert")
    end

    context "at the boundary of declaration nesting" do
      it "renders the string leaf at JSON level 99" do
        tool = AssetPipeline::WebMCP::Tool.new(WebMCPEnvelope(WebMCPDepth47), "deep", "Read nested input", "/deep")
        html = AssetPipeline::FrontLoader.new.render_web_mcp([tool])
        html.scan(/properties\\":/).size.should eq(48)
        html.should contain(%(child\\":{\\"type\\":\\"string\\"}))
      end
    end

    context "just past the boundary of declaration nesting" do
      it "rejects the extra array schema at JSON level 100" do
        tool = AssetPipeline::WebMCP::Tool.new(WebMCPEnvelope(Array(WebMCPDepth47)), "deep", "Read nested input", "/deep")
        expect_raises(JSON::Error, /\ANesting of 100 is too deep\z/) do
          AssetPipeline::FrontLoader.new.render_web_mcp([tool])
        end
      end
    end
  end
end
