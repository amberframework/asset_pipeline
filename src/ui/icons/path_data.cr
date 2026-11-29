# Parses SVG path data (`d="..."`) into absolute move, line, curve and close
# segments, so the icon generator can write each icon as a Core Graphics path.
# Elliptical arcs become cubic curves here, at build time.

require "./errors"

module UI
  module Icons
    # A point on the icon's 24-unit grid (y grows downward, as in SVG).
    record Point, x : Float64, y : Float64

    # Starts a new subpath at `to`.
    record MoveTo, to : Point

    # A straight line from the current point to `to`.
    record LineTo, to : Point

    # A cubic Bezier curve from the current point to `to`.
    record CurveTo, first_control : Point, second_control : Point, to : Point

    # A quadratic Bezier curve from the current point to `to`.
    record QuadTo, control : Point, to : Point

    # Closes the current subpath back to its start.
    record ClosePath

    # One absolute drawing step of a path.
    alias Segment = MoveTo | LineTo | CurveTo | QuadTo | ClosePath

    # Turns SVG path data into a list of absolute `Segment`s.
    #
    # It reads every SVG 1.1 command (M L H V C S Q T A Z, absolute and
    # relative), with compact number forms such as `1.5-1.4`, `.7.3` and
    # packed arc flags (`0 011 1`).
    #
    # ```
    # UI::Icons::PathData.parse("M12 5v14") # => [MoveTo(12, 5), LineTo(12, 19)]
    # ```
    class PathData
      # Parses *path_text* and returns its segments in absolute coordinates.
      def self.parse(path_text : String) : Array(Segment)
        new(path_text).segments_in_absolute_coordinates
      end

      @reader : Char::Reader
      @list_of_segments = [] of Segment
      @current = Point.new(0.0, 0.0)
      @subpath_start = Point.new(0.0, 0.0)
      @last_cubic_control : Point? = nil
      @last_quad_control : Point? = nil

      def initialize(@path_text : String)
        @reader = Char::Reader.new(@path_text)
      end

      # Reads the whole path text, command by command.
      def segments_in_absolute_coordinates : Array(Segment) # :nodoc:
        command : Char? = nil
        loop do
          skip_separators
          break unless @reader.has_next?
          char = @reader.current_char
          if char.ascii_letter?
            command = char
            @reader.next_char
          end
          current_command = command
          unless current_command
            message = @list_of_segments.empty? ? "path data must start with a command" : "a number follows Z without a command"
            raise PathDataError.new("#{message}: #{@path_text.inspect}")
          end
          read_command(current_command)
          # After a move, further coordinate pairs are implicit line-tos;
          # Z takes no numbers, so the next pair needs its own command.
          command = case current_command
                    when 'M'      then 'L'
                    when 'm'      then 'l'
                    when 'Z', 'z' then nil
                    else               current_command
                    end
        end
        @list_of_segments
      end

      private def read_command(command : Char) : Nil
        relative = command.ascii_lowercase?
        case command.upcase
        when 'M'
          point = read_point(relative)
          add MoveTo.new(point)
          @subpath_start = point
        when 'L'
          add LineTo.new(read_point(relative))
        when 'H'
          x = read_number
          add LineTo.new(Point.new(relative ? @current.x + x : x, @current.y))
        when 'V'
          y = read_number
          add LineTo.new(Point.new(@current.x, relative ? @current.y + y : y))
        when 'C'
          first_control = read_point(relative)
          second_control = read_point(relative)
          add CurveTo.new(first_control, second_control, read_point(relative))
        when 'S'
          first_control = reflected(@last_cubic_control)
          second_control = read_point(relative)
          add CurveTo.new(first_control, second_control, read_point(relative))
        when 'Q'
          control = read_point(relative)
          add QuadTo.new(control, read_point(relative))
        when 'T'
          control = reflected(@last_quad_control)
          add QuadTo.new(control, read_point(relative))
        when 'A'
          read_arc(relative)
        when 'Z'
          add ClosePath.new
        else
          raise PathDataError.new("unknown path command #{command.inspect} in #{@path_text.inspect}")
        end
      end

      private def add(segment : Segment) : Nil
        @list_of_segments << segment
        @last_cubic_control = nil
        @last_quad_control = nil
        if segment.is_a?(ClosePath)
          @current = @subpath_start
        else
          @current = segment.to
          @last_cubic_control = segment.second_control if segment.is_a?(CurveTo)
          @last_quad_control = segment.control if segment.is_a?(QuadTo)
        end
      end

      # The control point mirrored through the current point (S and T).
      private def reflected(control : Point?) : Point
        if control
          Point.new(2 * @current.x - control.x, 2 * @current.y - control.y)
        else
          @current
        end
      end

      private def read_arc(relative : Bool) : Nil
        radius_x = read_number.abs
        radius_y = read_number.abs
        rotation_degrees = read_number
        large_arc = read_flag
        sweep = read_flag
        to = read_point(relative)
        ArcConversion.cubic_segments(@current, to, radius_x, radius_y, rotation_degrees, large_arc, sweep)
          .each { |segment| add segment }
        # S after an arc has no control point to mirror.
        @last_cubic_control = nil
      end

      private def read_point(relative : Bool) : Point
        x = read_number
        y = read_number
        relative ? Point.new(@current.x + x, @current.y + y) : Point.new(x, y)
      end

      private def read_flag : Bool
        skip_separators
        char = @reader.current_char
        unless char == '0' || char == '1'
          raise PathDataError.new("arc flag must be 0 or 1 in #{@path_text.inspect}")
        end
        @reader.next_char
        char == '1'
      end

      private def read_number : Float64
        skip_separators
        start = @reader.pos
        @reader.next_char if sign?(@reader.current_char)
        seen_dot = false
        seen_exponent = false
        while @reader.has_next?
          char = @reader.current_char
          if char.ascii_number?
            @reader.next_char
          elsif char == '.' && !seen_dot && !seen_exponent
            seen_dot = true
            @reader.next_char
          elsif (char == 'e' || char == 'E') && !seen_exponent
            seen_exponent = true
            @reader.next_char
            @reader.next_char if sign?(@reader.current_char)
          else
            break
          end
        end
        text = @path_text.byte_slice(start, @reader.pos - start)
        text.to_f? || raise PathDataError.new("expected a number at byte #{start} in #{@path_text.inspect}")
      end

      private def sign?(char : Char) : Bool
        char == '-' || char == '+'
      end

      private def skip_separators : Nil
        while @reader.has_next? && (@reader.current_char.ascii_whitespace? || @reader.current_char == ',')
          @reader.next_char
        end
      end
    end

    # Converts one SVG elliptical arc into cubic curves (SVG 1.1 appendix
    # F.6), splitting it into pieces of at most 90 degrees.
    module ArcConversion
      extend self

      # The cubic curves (or one line, for a zero radius) that draw the arc
      # from *from* to *to*.
      def cubic_segments(from : Point, to : Point, radius_x : Float64, radius_y : Float64,
                         rotation_degrees : Float64, large_arc : Bool, sweep : Bool) : Array(Segment)
        list_of_segments = [] of Segment
        return [LineTo.new(to)] of Segment if radius_x == 0 || radius_y == 0
        return list_of_segments if from == to

        phi = rotation_degrees * Math::PI / 180
        cos_phi = Math.cos(phi)
        sin_phi = Math.sin(phi)

        # Step 1: the midpoint in the ellipse's own frame.
        half_dx = (from.x - to.x) / 2
        half_dy = (from.y - to.y) / 2
        x1p = cos_phi * half_dx + sin_phi * half_dy
        y1p = -sin_phi * half_dx + cos_phi * half_dy

        # Radii too small to reach the end point are scaled up.
        lambda = (x1p * x1p) / (radius_x * radius_x) + (y1p * y1p) / (radius_y * radius_y)
        if lambda > 1
          scale = Math.sqrt(lambda)
          radius_x *= scale
          radius_y *= scale
        end

        # Step 2: the center in the ellipse's frame.
        rx2 = radius_x * radius_x
        ry2 = radius_y * radius_y
        numerator = rx2 * ry2 - rx2 * y1p * y1p - ry2 * x1p * x1p
        denominator = rx2 * y1p * y1p + ry2 * x1p * x1p
        coefficient = Math.sqrt({numerator / denominator, 0.0}.max)
        coefficient = -coefficient if large_arc == sweep
        cxp = coefficient * radius_x * y1p / radius_y
        cyp = -coefficient * radius_y * x1p / radius_x

        # Step 3: the center in user space.
        center_x = cos_phi * cxp - sin_phi * cyp + (from.x + to.x) / 2
        center_y = sin_phi * cxp + cos_phi * cyp + (from.y + to.y) / 2

        # Step 4: the start angle and the sweep.
        start_angle = vector_angle(1.0, 0.0, (x1p - cxp) / radius_x, (y1p - cyp) / radius_y)
        sweep_angle = vector_angle((x1p - cxp) / radius_x, (y1p - cyp) / radius_y,
          (-x1p - cxp) / radius_x, (-y1p - cyp) / radius_y)
        sweep_angle -= 2 * Math::PI if !sweep && sweep_angle > 0
        sweep_angle += 2 * Math::PI if sweep && sweep_angle < 0

        piece_count = (sweep_angle.abs / (Math::PI / 2)).ceil.to_i
        piece_count = 1 if piece_count < 1
        piece_angle = sweep_angle / piece_count
        handle = 4.0 / 3.0 * Math.tan(piece_angle / 4)

        angle = start_angle
        piece_count.times do |index|
          next_angle = angle + piece_angle
          cos_a = Math.cos(angle)
          sin_a = Math.sin(angle)
          cos_b = Math.cos(next_angle)
          sin_b = Math.sin(next_angle)
          first = ellipse_point(center_x, center_y, radius_x, radius_y, cos_phi, sin_phi,
            cos_a - handle * sin_a, sin_a + handle * cos_a)
          second = ellipse_point(center_x, center_y, radius_x, radius_y, cos_phi, sin_phi,
            cos_b + handle * sin_b, sin_b - handle * cos_b)
          # The last piece ends exactly on the arc's end point.
          end_point = index == piece_count - 1 ? to : ellipse_point(center_x, center_y, radius_x, radius_y, cos_phi, sin_phi, cos_b, sin_b)
          list_of_segments << CurveTo.new(first, second, end_point)
          angle = next_angle
        end
        list_of_segments
      end

      private def ellipse_point(center_x : Float64, center_y : Float64, radius_x : Float64, radius_y : Float64,
                                cos_phi : Float64, sin_phi : Float64, unit_x : Float64, unit_y : Float64) : Point
        x = radius_x * unit_x
        y = radius_y * unit_y
        Point.new(cos_phi * x - sin_phi * y + center_x, sin_phi * x + cos_phi * y + center_y)
      end

      private def vector_angle(ux : Float64, uy : Float64, vx : Float64, vy : Float64) : Float64
        Math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)
      end
    end
  end
end
