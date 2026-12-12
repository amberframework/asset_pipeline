require "../../asset_pipeline"
require "html"
require "./tool"

module AssetPipeline
  # Adds opt-in, request-scoped tool rendering to the asset loader.
  class FrontLoader
    private WEB_MCP_MODULE = {{ read_file("#{__DIR__}/register.js") }}

    # Renders one page's WebMCP declarations as a self-contained ES module.
    # The optional nonce belongs to the current response's CSP.
    def render_web_mcp(list_of_tools : Array(WebMCP::Tool), *, nonce : String? = nil) : String
      return "" if list_of_tools.empty?
      if list_of_tools.map(&.tool_name).uniq!.size != list_of_tools.size
        raise ArgumentError.new("Duplicate WebMCP tool name")
      end

      attribute = nonce ? %( nonce="#{HTML.escape(nonce)}") : ""
      # Escape the HTML raw-text terminator. JSON.parse also preserves keys
      # such as __proto__ as data instead of object literal syntax.
      declarations = list_of_tools.to_json.to_json.gsub("<", "\\u003c")
      %(<script type="module"#{attribute}>\n#{WEB_MCP_MODULE}\nregisterPageTools(JSON.parse(#{declarations}));\n</script>)
    end
  end
end
