# Reads the shipped icon sprite (public/icons/ap-icons.svg) into typed
# symbols at build time. The sprite is our own file in a fixed shape, so a
# small tag scanner reads it; anything outside that shape raises
# `UI::Icons::SpriteError` instead of being skipped.

require "./errors"
require "./path_data"
require "../icon"

module UI
  module Icons
    # How one element of an icon is drawn. The sprite names it with a class
    # (`ap-i-line`, `ap-i-body`, ...), and the Swift generator keeps it, so
    # web and native paint each part the same way.
    enum DrawingRole
      # Stroke only.
      Line
      # Stroke; fills in for the filled variant.
      Body
      # Stroke drawn on a body; switches to the on-fill color when filled.
      Inner
      # Accent fill plus stroke.
      Ring
      # Accent fill, no stroke.
      Dot
      # Fill in the inner color, no stroke.
      InnerDot
      # Stroke plus a fill that is always on.
      Solid

      # The class name the sprite uses for this role, for example `ap-i-inner-dot`.
      def css_class : String
        "ap-i-#{to_s.underscore.gsub('_', '-')}"
      end

      # Whether the element carries a stroke.
      def stroked? : Bool
        !dot? && !inner_dot?
      end

      # Finds the role for a sprite class name.
      def self.from_css_class(css_class : String) : DrawingRole
        values.find { |role| role.css_class == css_class } ||
          raise SpriteError.new("unknown drawing role class #{css_class.inspect}")
      end
    end

    # A `<path>` element: its segments in absolute coordinates.
    record PathShape, list_of_segments : Array(Segment)

    # A `<circle>` element.
    record CircleShape, center : Point, radius : Float64

    # A `<rect>` element, with an optional corner radius.
    record RectShape, origin : Point, width : Float64, height : Float64, corner_radius : Float64

    # The geometry of one sprite element.
    alias Shape = PathShape | CircleShape | RectShape

    # One drawn element of an icon: its geometry and how it is painted.
    record SpriteElement, shape : Shape, drawing_role : DrawingRole

    # One icon of the sprite: `<symbol id="ap-icon-NAME">`.
    record SpriteSymbol, icon_name : String, list_of_elements : Array(SpriteElement) do
      # The symbol's id in the sprite, for example `ap-icon-chevron-down`.
      def sprite_id : String
        "#{Sprite::ID_PREFIX}#{icon_name}"
      end

      # Whether any element fills in for the filled variant.
      def has_a_fillable_body? : Bool
        list_of_elements.any? { |element| element.drawing_role.body? || element.drawing_role.solid? }
      end
    end

    # The icon sprite, read from its SVG text.
    #
    # ```
    # sprite = UI::Icons::Sprite.parse(File.read("public/icons/ap-icons.svg"))
    # sprite.list_of_symbols.size # => 60
    # ```
    class Sprite
      ID_PREFIX = UI::Icon::SPRITE_ID_PREFIX

      # The sprite file inside this shard.
      SOURCE_PATH = File.expand_path("../../../public/icons/ap-icons.svg", __DIR__)

      VIEW_BOX = "0 0 24 24"

      getter list_of_symbols : Array(SpriteSymbol)

      def initialize(@list_of_symbols : Array(SpriteSymbol))
      end

      # Reads the sprite shipped in this shard.
      def self.shipped : Sprite
        parse(File.read(SOURCE_PATH))
      end

      # Parses sprite text.
      def self.parse(svg_text : String) : Sprite
        new(SpriteScanner.new(svg_text).list_of_symbols)
      end

      # Every icon name, in sprite order.
      def list_of_icon_names : Array(String)
        list_of_symbols.map(&.icon_name)
      end
    end

    # Walks the sprite's tags in order. Comments and the `<style>` block are
    # passed over; `<symbol>` opens an icon and each `<path>`, `<circle>` or
    # `<rect>` inside it becomes one element.
    private class SpriteScanner
      CONTAINER_TAGS = {"svg", "defs"}

      # Every attribute an element may carry; anything else is an error, so
      # nothing the browser would draw is silently left out of the Swift paths.
      ALLOWED_ATTRIBUTES = {
        "path"   => {"class", "pathLength", "d"},
        "circle" => {"class", "pathLength", "cx", "cy", "r"},
        "rect"   => {"class", "pathLength", "x", "y", "width", "height", "rx"},
      }

      getter list_of_symbols = [] of SpriteSymbol

      @open_symbol_name : String? = nil
      @open_symbol_elements = [] of SpriteElement

      def initialize(@svg_text : String)
        @position = 0
        scan_every_tag
      end

      private def scan_every_tag : Nil
        while tag_start = @svg_text.index('<', @position)
          if @svg_text[tag_start, 4]? == "<!--"
            comment_end = @svg_text.index("-->", tag_start) || raise SpriteError.new("unclosed comment")
            @position = comment_end + 3
            next
          end
          tag_end = @svg_text.index('>', tag_start) || raise SpriteError.new("unclosed tag at #{tag_start}")
          # Move past the tag first, so a tag that skips its content (style)
          # can move the position further.
          @position = tag_end + 1
          read_tag(@svg_text[(tag_start + 1)...tag_end])
        end
        raise SpriteError.new("symbol #{@open_symbol_name} is never closed") if @open_symbol_name
      end

      private def read_tag(tag_text : String) : Nil
        if tag_text.starts_with?('/')
          close_tag(tag_text[1..].strip)
          return
        end
        self_closing = tag_text.ends_with?('/')
        body = self_closing ? tag_text[0...-1] : tag_text
        tag_name, attributes = split_tag(body)
        case tag_name
        when "style"
          style_end = @svg_text.index("</style>", @position) || raise SpriteError.new("unclosed <style>")
          @position = style_end
        when "symbol"
          open_symbol(attributes)
        when "path", "circle", "rect"
          add_element(tag_name, attributes)
        else
          raise SpriteError.new("unexpected <#{tag_name}> in the sprite") unless CONTAINER_TAGS.includes?(tag_name)
        end
      end

      private def close_tag(tag_name : String) : Nil
        return unless tag_name == "symbol"
        symbol_name = @open_symbol_name || raise SpriteError.new("</symbol> without <symbol>")
        @list_of_symbols << SpriteSymbol.new(symbol_name, @open_symbol_elements)
        @open_symbol_name = nil
        @open_symbol_elements = [] of SpriteElement
      end

      private def open_symbol(attributes : Hash(String, String)) : Nil
        raise SpriteError.new("nested <symbol>") if @open_symbol_name
        symbol_id = attributes["id"]? || raise SpriteError.new("<symbol> without an id")
        unless symbol_id.starts_with?(Sprite::ID_PREFIX)
          raise SpriteError.new("symbol id #{symbol_id.inspect} must start with #{Sprite::ID_PREFIX}")
        end
        unless attributes["viewBox"]? == Sprite::VIEW_BOX
          raise SpriteError.new("symbol #{symbol_id} must use viewBox=\"#{Sprite::VIEW_BOX}\"")
        end
        @open_symbol_name = symbol_id.lchop(Sprite::ID_PREFIX)
      end

      private def add_element(tag_name : String, attributes : Hash(String, String)) : Nil
        symbol_name = @open_symbol_name || raise SpriteError.new("<#{tag_name}> outside a symbol")
        role_class = attributes["class"]? || raise SpriteError.new("<#{tag_name}> in #{symbol_name} has no role class")
        role = DrawingRole.from_css_class(role_class)
        unknown = attributes.keys.reject { |key| ALLOWED_ATTRIBUTES[tag_name].includes?(key) }
        unless unknown.empty?
          raise SpriteError.new("<#{tag_name}> in #{symbol_name} has attributes the generator does not draw: #{unknown.join(", ")}")
        end
        if role.stroked? && attributes["pathLength"]? != "1"
          raise SpriteError.new("stroked <#{tag_name}> in #{symbol_name} needs pathLength=\"1\" for draw-in")
        end
        shape = shape_for(tag_name, attributes, symbol_name)
        if role.stroked? && shape.is_a?(PathShape) && shape.list_of_segments.count(&.is_a?(MoveTo)) > 1
          raise SpriteError.new("stroked <path> in #{symbol_name} has more than one subpath; draw-in needs one element per subpath")
        end
        @open_symbol_elements << SpriteElement.new(shape, role)
      end

      private def shape_for(tag_name : String, attributes : Hash(String, String), symbol_name : String) : Shape
        case tag_name
        when "path"
          path_text = attributes["d"]? || raise SpriteError.new("<path> in #{symbol_name} has no d")
          PathShape.new(PathData.parse(path_text))
        when "circle"
          CircleShape.new(Point.new(number(attributes, "cx", symbol_name), number(attributes, "cy", symbol_name)),
            number(attributes, "r", symbol_name))
        else
          corner_radius = attributes.has_key?("rx") ? number(attributes, "rx", symbol_name) : 0.0
          RectShape.new(Point.new(number(attributes, "x", symbol_name), number(attributes, "y", symbol_name)),
            number(attributes, "width", symbol_name), number(attributes, "height", symbol_name), corner_radius)
        end
      end

      private def number(attributes : Hash(String, String), key : String, symbol_name : String) : Float64
        text = attributes[key]? || raise SpriteError.new("missing #{key} in #{symbol_name}")
        text.to_f? || raise SpriteError.new("#{key}=#{text.inspect} in #{symbol_name} is not a number")
      end

      # Splits `path class="x" d="y"` into the tag name and its attributes.
      private def split_tag(body : String) : {String, Hash(String, String)}
        attributes = {} of String => String
        name_end = body.each_char.index(&.ascii_whitespace?) || body.size
        tag_name = body[0...name_end]
        cursor = name_end
        while equals = body.index('=', cursor)
          key = body[cursor...equals].strip
          quote_open = body.index('"', equals) || raise SpriteError.new("unquoted attribute in <#{tag_name}>")
          quote_close = body.index('"', quote_open + 1) || raise SpriteError.new("unclosed attribute in <#{tag_name}>")
          attributes[key] = body[(quote_open + 1)...quote_close]
          cursor = quote_close + 1
        end
        {tag_name, attributes}
      end
    end
  end
end
