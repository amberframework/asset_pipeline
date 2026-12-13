require "http/server"
require "../../src/asset_pipeline/web_mcp"

# Exercise numeric conversions without adding test fields to the sample action.
struct TransportFilter
  include JSON::Serializable

  @[JSON::Field(key: "tags")]
  getter list_of_tags : Array(String)
end

enum TransportStage
  FirstDraft
  Published
end

@[Flags]
enum TransportAccess
  Read
  Write
end

enum TransportDraftTag
  Draft
end

enum TransportPostTag
  Post
end

struct TransportDraft
  include JSON::Serializable
  getter kind : TransportDraftTag
  getter text : String
end

struct TransportPost
  include JSON::Serializable
  getter kind : TransportPostTag
  getter? visible : Bool
end

struct TransportInput
  include JSON::Serializable
  include JSON::Serializable::Strict

  getter int8 : Int8
  getter int16 : Int16
  getter int32 : Int32
  getter byte : UInt8
  getter uint16 : UInt16
  getter uint32 : UInt32
  getter signed : Int64
  getter unsigned : UInt64
  getter int128 : Int128
  getter uint128 : UInt128
  getter single : Float32
  getter double : Float64
  getter filter : TransportFilter?
  @[JSON::Field(key: "stages")]
  getter collection_of_stages : Hash(String, TransportStage?)?
  getter access : TransportAccess?
  getter entry : (TransportDraft | TransportPost)?
  getter weight : Float64?
  getter? archived : Bool = false
end

tool = AssetPipeline::WebMCP::Tool.new(TransportInput, "transport.echo", "Return the decoded input.", "/echo")
scripts = AssetPipeline::FrontLoader.new.render_web_mcp([tool])
server = HTTP::Server.new do |context|
  request = context.request
  response = context.response
  if request.method == "GET" && request.path == "/"
    response.content_type = "text/html"
    response.print(%(<meta name="_csrf" content="fixture">#{scripts}))
  elsif request.method == "POST" && request.path == "/echo" && (body = request.body)
    begin
      input = TransportInput.from_json(body)
      response.content_type = "application/json"
      response.print(input.to_json)
    rescue JSON::ParseException
      response.respond_with_status(400)
    end
  else
    response.respond_with_status(404)
  end
end
address = server.bind_tcp("127.0.0.1", 0)
STDOUT.print("http://127.0.0.1:#{address.port}/\n")
STDOUT.flush
server.listen
