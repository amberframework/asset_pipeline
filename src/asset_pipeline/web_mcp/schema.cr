require "json"

module AssetPipeline::WebMCP
  # The JSON Schema subset generated for a tool's deserialization contract.
  class Schema
    include JSON::Serializable

    @[JSON::Field(key: "type")]
    getter json_type : String | Array(String)
    getter minimum : Int64?
    getter maximum : Int64?
    @[JSON::Field(key: "items")]
    getter element_schema : Schema?
    getter properties : Hash(String, Schema)?
    @[JSON::Field(key: "required")]
    getter list_of_required_keys : Array(String)?
    @[JSON::Field(key: "additionalProperties")]
    getter? additional_properties : Bool?

    # Derives a finite schema from the fields Crystal reads from JSON.
    def initialize(type : T.class, parents : Array(String) = [] of String) forall T
      kind : String
      {% begin %}
        {% base = T.nilable? && T.union_types.size == 2 ? T.union_types.reject { |member| member == Nil }.first : T %}
        {% if base == String %}
          kind = "string"
        {% elsif base == Bool %}
          kind = "boolean"
        {% elsif base == Float64 || base == Float32 %}
          kind = "number"
        {% elsif base < Int %}
          kind = "integer"
          # A JavaScript Number cannot transport wider integer IDs exactly.
          {% if [Int8, Int16, Int32, UInt8, UInt16, UInt32].includes?(base) %}
            @minimum = {{ base }}::MIN.to_i64
            @maximum = {{ base }}::MAX.to_i64
          {% else %}
            @minimum = {{ base }}::MIN < 0 ? -9007199254740991_i64 : 0_i64
            @maximum = 9007199254740991_i64
          {% end %}
        {% elsif base < Array %}
          kind = "array"
          @element_schema = Schema.new({{ base.type_vars.first }}, parents)
        {% elsif base < JSON::Serializable %}
          kind = "object"
          type_name = {{ base.stringify }}
          raise ArgumentError.new("Recursive WebMCP input: #{type_name}") if parents.includes?(type_name)
          ancestors = parents + [type_name]
          properties = {} of String => Schema
          required = [] of String
          {% for field in base.instance_vars %}
            {% ann = field.annotation(JSON::Field) %}
            {% unless ann && (ann[:ignore] || ann[:ignore_deserialize]) %}
              {% if ann && (ann[:converter] || ann[:root]) %}
                {% raise "WebMCP requires a plain JSON field for #{T}.#{field}" %}
              {% end %}
              {% key = ((ann && ann[:key]) || field).id.stringify %}
              {% if key == "_method" || key == "_csrf" %}
                raise ArgumentError.new("Reserved Amber request parameter: " + {{ key }})
              {% end %}
              if properties.has_key?({{ key }})
                raise ArgumentError.new("Duplicate WebMCP input key: " + {{ key }})
              end
              properties[{{ key }}] = Schema.new({{ field.type }}, ancestors)
              {% unless field.type.nilable? || field.has_default_value? %}
                required << {{ key }}
              {% end %}
            {% end %}
          {% end %}
          @properties = properties
          @list_of_required_keys = required
          @additional_properties = false
        {% else %}
          {% raise "Unsupported WebMCP field type #{T}" %}
        {% end %}
      {% end %}
      @json_type = {{ T.nilable? }} ? [kind, "null"] : kind
    end
  end
end
