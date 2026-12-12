require "json"

module AssetPipeline::WebMCP
  # The JSON Schema subset generated for a tool's deserialization contract.
  class Schema
    include JSON::Serializable

    @[JSON::Field(key: "type")]
    getter json_type : String | Array(String)
    getter minimum : Int64?
    getter maximum : Int64?
    getter items : Schema?
    getter properties : Hash(String, Schema)?
    @[JSON::Field(key: "required")]
    getter list_of_required_keys : Array(String)?
    @[JSON::Field(key: "additionalProperties")]
    getter? additional_properties : Bool?

    private def initialize(kind : String, nullable : Bool, @minimum : Int64? = nil, @maximum : Int64? = nil,
                           @items : Schema? = nil, @properties : Hash(String, Schema)? = nil,
                           @list_of_required_keys : Array(String)? = nil, @additional_properties : Bool? = nil)
      @json_type = nullable ? [kind, "null"] : kind
    end

    # :nodoc:
    def self.for_type(type : T.class, nullable = false, parents = [] of String) : Schema forall T
      {% if T.nilable? && T.union_types.size == 2 %}
        for_type({{T.union_types.reject { |t| t == Nil }.first}}, true, parents)
      {% elsif T == String %}
        new("string", nullable)
      {% elsif T == Bool %}
        new("boolean", nullable)
      {% elsif T == Float64 || T == Float32 %}
        new("number", nullable)
      {% elsif T < Int %}
        # A JavaScript Number cannot transport wider integer IDs exactly.
        {% if T == Int8 || T == Int16 || T == Int32 || T == UInt8 || T == UInt16 || T == UInt32 %}
          new("integer", nullable, T::MIN.to_i64, T::MAX.to_i64)
        {% else %}
          new("integer", nullable, T::MIN < 0 ? -9007199254740991_i64 : 0_i64, 9007199254740991_i64)
        {% end %}
      {% elsif T < Array %}
        new("array", nullable, items: for_type({{T.type_vars.first}}, false, parents))
      {% elsif T < JSON::Serializable %}
        raise ArgumentError.new("Recursive WebMCP input: #{T}") if parents.includes?(T.to_s)
        ancestors = parents + [T.to_s]
        properties = {} of String => Schema
        required = [] of String
        {% for field in T.instance_vars %}
          {% ann = field.annotation(JSON::Field) %}
          {% unless ann && (ann[:ignore] || ann[:ignore_deserialize]) %}
            {% if ann && (ann[:converter] || ann[:root]) %}
              {% raise "WebMCP requires a plain JSON field for #{T}.#{field}" %}
            {% end %}
            {% key = ((ann && ann[:key]) || field).id.stringify %}
            properties[{{key}}] = for_type({{field.type}}, false, ancestors)
            {% unless field.type.nilable? || field.has_default_value? %}
              required << {{key}}
            {% end %}
          {% end %}
        {% end %}
        new("object", nullable, properties: properties, list_of_required_keys: required, additional_properties: false)
      {% else %}
        {% raise "Unsupported WebMCP field type #{T}" %}
      {% end %}
    end
  end
end
