require "../base/container_element"
require "../base/void_element"

module Components
  module Elements
    # Represents the <table> element - table
    class Table < ContainerElement
      def initialize(**attrs)
        super("table", **attrs)
      end
    end

    # Represents the <thead> element - table header
    class Thead < ContainerElement
      def initialize(**attrs)
        super("thead", **attrs)
      end
    end

    # Represents the <tbody> element - table body
    class Tbody < ContainerElement
      def initialize(**attrs)
        super("tbody", **attrs)
      end
    end

    # Represents the <tfoot> element - table footer
    class Tfoot < ContainerElement
      def initialize(**attrs)
        super("tfoot", **attrs)
      end
    end

    # Represents the <tr> element - table row
    class Tr < ContainerElement
      def initialize(**attrs)
        super("tr", **attrs)
      end
    end

    # HTML §§4.9.3, 4.9.4 and 4.9.11 share the same column limit.
    private module TableSpan
      # Validates a span before storing it so overflow gets the element's error.
      def self.validate!(tag : String, attribute : String, value : String?) : Nil
        span = value.to_u16? if value && value.matches?(/\A[0-9]+\z/)

        if attribute == "rowspan"
          # Zero spans the remaining rows in this row group.
          return if span && span <= 65_534_u16
          raise ArgumentError.new("<#{tag}> rowspan must be an integer from 0 to 65534")
        end

        return if span && (1_u16..1000_u16).includes?(span)
        raise ArgumentError.new("<#{tag}> #{attribute} must be a positive integer from 1 to 1000")
      end
    end

    # Represents the <th> element - table header cell
    class Th < ContainerElement
      def initialize(**attrs)
        super("th", **attrs)
      end

      # Validate th-specific attributes
      protected def validate_attribute(name : String, value : String?) : Nil
        super

        attribute = name.downcase
        if name == "scope"
          valid_scopes = ["row", "col", "rowgroup", "colgroup"]
          if value && !valid_scopes.includes?(value)
            raise ArgumentError.new("Invalid scope value: #{value}")
          end
        elsif attribute == "colspan" || attribute == "rowspan"
          TableSpan.validate!(@tag_name, attribute, value)
        end
      end
    end

    # Represents the <td> element - table data cell
    class Td < ContainerElement
      def initialize(**attrs)
        super("td", **attrs)
      end

      # Validate td-specific attributes
      protected def validate_attribute(name : String, value : String?) : Nil
        super

        attribute = name.downcase
        if attribute == "colspan" || attribute == "rowspan"
          TableSpan.validate!(@tag_name, attribute, value)
        end
      end
    end

    # Represents the <caption> element - table caption
    class Caption < ContainerElement
      def initialize(**attrs)
        super("caption", **attrs)
      end
    end

    # Represents the <colgroup> element - column group
    class Colgroup < ContainerElement
      def initialize(**attrs)
        super("colgroup", **attrs)
      end

      # Validate colgroup-specific attributes
      protected def validate_attribute(name : String, value : String?) : Nil
        super

        TableSpan.validate!(@tag_name, "span", value) if name.downcase == "span"
      end
    end

    # Represents the <col> element - column
    class Col < VoidElement
      def initialize(**attrs)
        super("col", **attrs)
      end

      # Validate col-specific attributes
      protected def validate_attribute(name : String, value : String?) : Nil
        super

        TableSpan.validate!(@tag_name, "span", value) if name.downcase == "span"
      end
    end
  end
end
