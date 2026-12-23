require "../base/container_element"

module Components
  module Elements
    # Represents the <html> element - the root element of an HTML document
    class Html < ContainerElement
      def initialize(**attrs)
        super("html", **attrs)
      end

      # Override render to include DOCTYPE
      def render : String
        "<!DOCTYPE html>#{super}"
      end

      # RFC 5646 §2.1, matched on ASCII lowercase text. The regular
      # grandfathered forms already fit langtag. The other 17 are explicit.
      private LANGUAGE_TAG = /\A(?:
        (?:[a-z]{2,3}(?:-[a-z]{3}){0,3}|[a-z]{4,8})
        (?:-[a-z]{4})?
        (?:-[a-z]{2}|-[0-9]{3})?
        (?:-(?:[a-z0-9]{5,8}|[0-9][a-z0-9]{3}))*
        (?:-[0-9a-wy-z](?:-[a-z0-9]{2,8})+)*
        (?:-x(?:-[a-z0-9]{1,8})+)?
        |x(?:-[a-z0-9]{1,8})+
        |en-gb-oed
        |i-(?:ami|bnn|default|enochian|hak|klingon|lux|mingo|navajo|pwn|tao|tay|tsu)
        |sgn-(?:be-fr|be-nl|ch-de)
      )\z/x

      # Validate HTML-specific attributes
      protected def validate_attribute(name : String, value : String?)
        super

        case name
        when "lang"
          # HTML §3.2.6.2 uses the empty string for an unknown language.
          tag = value.to_s
          unless tag.empty? || tag.downcase(:ascii).matches?(LANGUAGE_TAG)
            raise ArgumentError.new("Invalid language tag format: #{value}")
          end
        when "xmlns"
          # Should be the standard XHTML namespace if specified
          if value && value != "http://www.w3.org/1999/xhtml"
            raise ArgumentError.new("Invalid xmlns value. Use 'http://www.w3.org/1999/xhtml' for XHTML")
          end
        end
      end
    end
  end
end
