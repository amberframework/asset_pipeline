require "../../asset_pipeline"
require "html"
require "./tool"

module AssetPipeline
  # Adds opt-in, request-scoped tool rendering to the asset loader.
  class FrontLoader
    private WEB_MCP_MODULE            = {{ read_file("#{__DIR__}/register.js") }}
    private DECLARATION_NESTING_LIMIT = 99_u8

    # Renders one page's WebMCP declarations as a self-contained ES module.
    # The optional nonce belongs to the current response's CSP.
    # Raises `ArgumentError` for duplicate tool names on the same page.
    # The declarations allow 99 nested JSON containers, including the tools
    # array and each tool object. Level 100 raises `JSON::Error`.
    def render_web_mcp(list_of_tools : Array(WebMCP::Tool), *, nonce : String? = nil) : String
      return "" if list_of_tools.empty?
      if list_of_tools.map(&.tool_name).uniq!.size != list_of_tools.size
        raise ArgumentError.new("Duplicate WebMCP tool name")
      end

      attribute = nonce ? %( nonce="#{HTML.escape(nonce)}") : ""
      # Count the complete declaration, including generated schema containers.
      payload = JSON.build do |json|
        json.max_nesting = DECLARATION_NESTING_LIMIT.to_i32
        list_of_tools.to_json(json)
      end
      # Escape the HTML raw-text terminator. JSON.parse also preserves keys
      # such as __proto__ as data instead of object literal syntax.
      declarations = payload.to_json.gsub("<", "\\u003c")
      <<-HTML
        <script type="module"#{attribute}>
        #{WEB_MCP_MODULE}
        registerPageTools(JSON.parse(#{declarations})).catch(error => {
          console.warn("WebMCP registration failed", error);
        });
        </script>
        HTML
    end
  end
end
