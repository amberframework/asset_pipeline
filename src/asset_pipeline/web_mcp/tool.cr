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
    def initialize(input : JSON::Serializable.class, @tool_name : String, @description : String, @endpoint : String)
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
