require "json"
require "set"

# Exposes typed page tools with `require "asset_pipeline/web_mcp"`.
# Each `Tool` derives a `Schema` from the action's JSON input type.
# `AssetPipeline::FrontLoader#render_web_mcp` registers the page's tools in the browser.
module AssetPipeline::WebMCP
  # The JSON Schema subset generated for a tool's deserialization contract.
  class Schema
    include JSON::Serializable

    # JSON.stringify can emit a floating input as an integer token, which
    # Crystal reads through Int64 even when the target is a float.
    private MAX_SAFE_INTEGER = 9_007_199_254_740_991_u64
    private MIN_SAFE_INTEGER = -MAX_SAFE_INTEGER.to_i64

    @[JSON::Field(key: "type")]
    getter json_type : String | Array(String)
    getter minimum : Int64?
    getter maximum : UInt64?
    @[JSON::Field(key: "items")]
    getter element_schema : Schema?
    @[JSON::Field(key: "properties")]
    getter collection_of_properties : Hash(String, Schema)?
    @[JSON::Field(key: "required")]
    getter list_of_required_keys : Array(String)?
    @[JSON::Field(key: "additionalProperties")]
    getter? additional_properties : Bool?

    # Derives a finite schema from the fields Crystal reads from JSON.
    # *collection_of_parent_types* contains the active ancestor type names. Leave it empty
    # for a root input. A nonempty set describes a nested object, where
    # `_json` is an ordinary field. Each frame removes only its own entry
    # on success or failure, preserving the caller's original set.
    # Raises `ArgumentError` for recursive inputs, duplicate JSON keys, or
    # keys named `_method` or `_csrf`, or a root key named `_json`.
    # Unsupported types, abstract types, classes with subclasses, modules, multi-type unions
    # other than a single type plus Nil, converters and rooted fields cause
    # compile-time errors. See the [supported input example](https://github.com/amberframework/asset_pipeline/blob/main/docs/webmcp.md#declare-the-tool-in-a-view).
    def initialize(type : T.class, collection_of_parent_types : Set(String) = Set(String).new) forall T
      kind : String
      {% begin %}
        {% base = T.nilable? && T.union_types.size == 2 ? T.union_types.reject { |member| member == Nil }.first : T %}
        # A union of serializable objects satisfies the same subtype check
        # as each member, but its instance variable list can be empty.
        {% if base.union? %}
          {% raise "Unsupported WebMCP field type #{T}" %}
        {% elsif base.abstract? || base.module? || !base.all_subclasses.empty? %}
          # A base class, abstract or concrete, can decode into subclasses whose
          # required fields it does not declare, for example through
          # `use_json_discriminator`, so its own fields are incomplete. Inside a
          # nullable union the base is a virtual type, where `class?` is false.
          {% raise "Unsupported WebMCP field type #{base}" %}
        {% elsif base == String %}
          kind = "string"
        {% elsif base == Bool %}
          kind = "boolean"
        {% elsif base == Float64 || base == Float32 %}
          kind = "number"
          @minimum = MIN_SAFE_INTEGER
          @maximum = MAX_SAFE_INTEGER
        {% elsif base < Int %}
          kind = "integer"
          # A JavaScript Number cannot transport wider integer IDs exactly.
          {% if [Int8, Int16, Int32, UInt8, UInt16, UInt32].includes?(base) %}
            @minimum = {{ base }}::MIN.to_i64
            @maximum = {{ base }}::MAX.to_u64
          {% else %}
            @minimum = {{ base }}::MIN < 0 ? MIN_SAFE_INTEGER : 0_i64
            @maximum = MAX_SAFE_INTEGER
          {% end %}
        {% elsif base < Array %}
          kind = "array"
          @element_schema = Schema.new({{ base.type_vars.first }}, collection_of_parent_types)
        {% elsif base < JSON::Serializable %}
          kind = "object"
          type_name = {{ base.stringify }}
          collection_of_properties = {} of String => Schema
          list_of_required_keys = [] of String
          # Only the frame that inserted a type owns its removal.
          raise ArgumentError.new("Recursive WebMCP input: #{type_name}") unless collection_of_parent_types.add?(type_name)
          begin
            {% for field in base.instance_vars %}
              {% ann = field.annotation(JSON::Field) %}
              {% unless ann && (ann[:ignore] || ann[:ignore_deserialize]) %}
                {% if ann && (ann[:converter] || ann[:root]) %}
                  {% raise "WebMCP requires a plain JSON field for #{T}.#{field}" %}
                {% end %}
                {% key = ((ann && ann[:key]) || field).id.stringify %}
                {% if key == "_method" || key == "_csrf" %}
                  raise ArgumentError.new("Reserved Amber request parameter: " + {{ key }})
                {% elsif key == "_json" %}
                  # Amber copies only top-level fields into the parameter cache.
                  raise ArgumentError.new("Reserved Amber request parameter: _json") if collection_of_parent_types.size == 1
                {% end %}
                if collection_of_properties.has_key?({{ key }})
                  raise ArgumentError.new("Duplicate WebMCP input key: " + {{ key }})
                end
                collection_of_properties[{{ key }}] = Schema.new({{ field.type }}, collection_of_parent_types)
                {% unless field.type.nilable? || field.has_default_value? %}
                  list_of_required_keys << {{ key }}
                {% end %}
              {% end %}
            {% end %}
          ensure
            collection_of_parent_types.delete(type_name)
          end
          @collection_of_properties = collection_of_properties
          @list_of_required_keys = list_of_required_keys
          @additional_properties = false
        {% else %}
          {% raise "Unsupported WebMCP field type #{T}" %}
        {% end %}
      {% end %}
      @json_type = {{ T.nilable? }} ? [kind, "null"] : kind
    end
  end
end
