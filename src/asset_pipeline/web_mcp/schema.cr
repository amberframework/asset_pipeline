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
    @additional_properties : (Bool | Schema)?
    @[JSON::Field(key: "enum")]
    getter list_of_choices : Array(String?)?
    @[JSON::Field(key: "oneOf")]
    getter list_of_alternatives : Array(Schema)?

    # Returns the fixed-object policy, or nil for a typed map or a scalar.
    def additional_properties? : Bool?
      @additional_properties.as?(Bool)
    end

    # Carries the emitted JSON container level through compile-time dispatch.
    private struct Level(N)
    end

    # Derives a finite schema from a concrete JSON input type.
    # Leave *collection_of_parent_types* empty at the root. Each object
    # restores the caller's set on both success and failure.
    # Raises `ArgumentError` for duplicate or reserved keys or a caller's
    # active ancestor. Unsupported types, recursion and declarations deeper
    # than 99 containers fail at compile time.
    # See the [input contract](https://github.com/amberframework/asset_pipeline/blob/main/docs/webmcp.md#declare-the-tool-in-a-view).
    def initialize(type : T.class, collection_of_parent_types : Set(String) = Set(String).new) forall T
      # The enclosing tools array and tool object use the first two levels.
      initialize(type, collection_of_parent_types, Level(3_u8).new)
    end

    # Internal leaves for a flag's items and a nullable union's null branch.
    protected def initialize(*, @json_type : String, @list_of_choices : Array(String?)? = nil)
    end

    protected def initialize(type : T.class, collection_of_parent_types : Set(String), level : Level(N)) forall T, N
      kind : String
      {% begin %}
        {% members = T.union_types.reject { |member| member == Nil } %}
        {% base = members.size == 1 ? members.first : T %}
        {% if N > 99 || (T.nilable? && N + 1 > 99) %}
          {% raise "WebMCP schema exceeds 99 JSON levels" %}
        {% elsif base.union? %}
          # Crystal tries decoders in order. A distinct required enum makes
          # exactly one decoder eligible, including for otherwise equal shapes.
          {% tags = [] of String %}
          {% for member in members %}
            {% unless (member.class? || member.struct?) && !member.abstract? && member < JSON::Serializable %}
              {% raise "Unsupported WebMCP field type #{T}" %}
            {% end %}
            {% tag = nil %}
            {% for field in member.instance_vars %}
              {% ann = field.annotation(JSON::Field) %}
              {% key = ((ann && ann[:key]) || field).id.stringify %}
              {% if key == "kind" && !(ann && (ann[:ignore] || ann[:ignore_deserialize])) && !field.has_default_value? %}
                {% discriminator = field.type %}
                {% if !discriminator.union? && discriminator < Enum && !discriminator.annotation(Flags) && discriminator.constants.size == 1 %}
                  {% tag = discriminator.constants.first.stringify.camelcase.downcase %}
                {% end %}
              {% end %}
            {% end %}
            {% if !tag || tags.includes?(tag) %}
              {% raise "Unsupported WebMCP field type #{T}" %}
            {% end %}
            {% tags << tag %}
          {% end %}
          kind = "object"
          @list_of_alternatives = [
            {% for member in members %}
              Schema.new({{ member }}, collection_of_parent_types, Level({{ N + 2 }}).new),
            {% end %}
            {% if T.nilable? %}
              Schema.new(json_type: "null"),
            {% end %}
          ]
        {% elsif base.abstract? || base.module? || base == Nil || base == JSON::Any %}
          {% raise "Unsupported WebMCP field type #{base}" %}
        {% elsif base == String %}
          kind = "string"
        {% elsif base == Bool %}
          kind = "boolean"
        {% elsif base == Float64 || base == Float32 %}
          kind = "number"
          @minimum = MIN_SAFE_INTEGER
          @maximum = MAX_SAFE_INTEGER
        {% elsif [Int8, Int16, Int32, UInt8, UInt16, UInt32].includes?(base) %}
          kind = "integer"
          @minimum = {{ base }}::MIN.to_i64
          @maximum = {{ base }}::MAX.to_u64
        {% elsif [Int64, Int128, UInt64, UInt128].includes?(base) %}
          kind = "integer"
          @minimum = {{ base }}::MIN < 0 ? MIN_SAFE_INTEGER : 0_i64
          @maximum = MAX_SAFE_INTEGER
        {% elsif base != Array && base.name(generic_args: false) == "Array" && base.type_vars.size == 1 %}
          kind = "array"
          @element_schema = Schema.new({{ base.type_vars.first }}, collection_of_parent_types, Level({{ N + 1 }}).new)
        {% elsif base != Hash && base.name(generic_args: false) == "Hash" && base.type_vars.size == 2 && base.type_vars.first == String %}
          kind = "object"
          @additional_properties = Schema.new({{ base.type_vars[1] }}, collection_of_parent_types, Level({{ N + 1 }}).new)
        {% elsif base < Enum %}
          {% flags = base.annotation(Flags) %}
          {% if N + (flags ? 2 : 1) > 99 %}
            {% raise "WebMCP schema exceeds 99 JSON levels" %}
          {% end %}
          list_of_choices = [
            {% for choice in base.constants %}
              {% unless flags && (choice.stringify == "None" || choice.stringify == "All") %}
                {{ choice.stringify.underscore }},
              {% end %}
            {% end %}
            {% if T.nilable? && !flags %}
              nil,
            {% end %}
          ] of String?
          {% if flags %}
            kind = "array"
            @element_schema = Schema.new(json_type: "string", list_of_choices: list_of_choices)
          {% else %}
            kind = "string"
            @list_of_choices = list_of_choices
          {% end %}
        {% elsif (base.class? || base.struct?) && base < JSON::Serializable %}
          # Even an empty object's properties and required containers count.
          {% if N + 1 > 99 %}
            {% raise "WebMCP schema exceeds 99 JSON levels" %}
          {% end %}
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
                collection_of_properties[{{ key }}] = Schema.new({{ field.type }}, collection_of_parent_types, Level({{ N + 2 }}).new)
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
          {% raise "Unsupported WebMCP field type #{base}" %}
        {% end %}
      {% end %}
      @json_type = {{ T.nilable? }} ? [kind, "null"] : kind
    end
  end
end
