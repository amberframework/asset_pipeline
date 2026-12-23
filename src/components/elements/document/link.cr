require "../base/void_element"
require "../base/url_attribute_validation"

module Components
  module Elements
    # Represents the <link> element - specifies relationships between current document and external resource
    class Link < VoidElement
      # SafeHTML v1 (docs/SAFE_HTML_V1.md §3.2): `href` on `<link>` loads a
      # stylesheet/manifest/icon — a script-executing scheme here is just as
      # much a sink as `<a href>`.
      include UrlAttributeValidation

      def initialize(**attrs)
        super("link", **attrs)
      end

      protected def url_bearing_attribute?(name : String) : Bool
        name == "href"
      end

      # Convenience constructors for common link types
      def self.stylesheet(href : String)
        new(rel: "stylesheet", href: href)
      end

      def self.icon(href : String, type : String = "image/x-icon")
        new(rel: "icon", href: href, type: type)
      end

      def self.favicon(href : String)
        icon(href)
      end

      def self.apple_touch_icon(href : String, sizes : String? = nil)
        if sizes
          new(rel: "apple-touch-icon", href: href, sizes: sizes)
        else
          new(rel: "apple-touch-icon", href: href)
        end
      end

      def self.manifest(href : String)
        new(rel: "manifest", href: href)
      end

      def self.preconnect(href : String)
        new(rel: "preconnect", href: href)
      end

      def self.prefetch(href : String)
        new(rel: "prefetch", href: href)
      end

      def self.preload(href : String, as_type : String)
        new(rel: "preload", href: href, as: as_type)
      end

      # HTML §§4.2.4 and 4.6.8.20 define a separate set for rel=preload.
      private PRELOAD_DESTINATIONS = %w[fetch font image script style track]

      private def preload?(rel : String) : Bool
        rel.downcase(:ascii).matches?(/(?:\A|[\t\n\f\r ])preload(?:\z|[\t\n\f\r ])/)
      end

      private def validate_destination!(value : String) : Nil
        unless keyword?(value, PRELOAD_DESTINATIONS)
          raise ArgumentError.new("Invalid 'as' value for preload: #{value}")
        end
      end

      # Elements can be assembled in either order. Require as at render time.
      protected def render_attributes : String
        if preload?(@attributes["rel"]?.to_s)
          validate_destination!(@attributes["as"]?.to_s)
        end
        super
      end

      # Validate link-specific attributes
      protected def validate_attribute(name : String, value : String?)
        super

        case name
        when "rel"
          if destination = @attributes["as"]?
            validate_destination!(destination) if preload?(value.to_s)
          end
        when "as"
          validate_destination!(value.to_s) if preload?(@attributes["rel"]?.to_s)
        when "type"
          validate_mime_type!(value.to_s)
        end
      end
    end
  end
end
