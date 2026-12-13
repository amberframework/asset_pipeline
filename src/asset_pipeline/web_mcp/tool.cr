require "./schema"

module AssetPipeline::WebMCP
  # Declares a tool backed by one existing session-protected JSON POST route.
  struct Tool
    include JSON::Serializable

    @[JSON::Field(key: "name")]
    getter tool_name : String
    getter description : String
    getter endpoint : String
    @[JSON::Field(key: "inputSchema")]
    getter input_schema : Schema

    # Derives the input contract and checks the name and route at declaration time.
    # Raises `ArgumentError` for a name outside 1–128 ASCII letters, digits,
    # underscores, periods or hyphens, an empty description, or an invalid
    # root-relative endpoint. `Schema` also raises `ArgumentError` for duplicate or reserved
    # JSON keys. Unsupported types, recursion, excessive nesting, converters
    # and rooted fields fail at compile time. See the [tool declaration example](https://github.com/amberframework/asset_pipeline/blob/main/docs/webmcp.md#declare-the-tool-in-a-view).
    def initialize(input : T.class, @tool_name : String, @description : String, @endpoint : String) forall T
      {% unless !T.union? && !T.abstract? && (T.class? || T.struct?) && T < JSON::Serializable %}
        {% raise "Unsupported WebMCP tool input #{T}" %}
      {% end %}
      if !@tool_name.matches?(/\A[a-zA-Z0-9_.-]{1,128}\z/) || @description.empty?
        raise ArgumentError.new("Invalid WebMCP tool name or description")
      end
      if !@endpoint.matches?(/\A\/[^\\#\x00-\x20\x7f]*\z/) || @endpoint.starts_with?("//")
        raise ArgumentError.new("WebMCP requires a root-relative endpoint")
      end
      @input_schema = Schema.new(input)
    end
  end
end
