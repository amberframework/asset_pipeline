require "./safe_url"
require "../html_number"

module Components
  # `srcset` is a comma-separated list of `"<url> <descriptor>?"` candidates
  # — a URL *list with descriptors*, not a single URL — so `SafeURL` alone
  # cannot validate it (proposal §3.3 external-examiner caveat: "srcset ...
  # needs its own parser, not plain SafeURL").
  #
  # This parses each candidate, validates its URL component through
  # `SafeURL`, and accepts positive integer widths or positive finite
  # pixel densities. A malformed descriptor invalidates the whole list.
  struct SafeSrcSet
    class UnsafeSrcSetError < ArgumentError
    end

    # HTML §4.8.4.2.1 sets no upper bound on widths. Check the ASCII
    # digits directly to preserve widths larger than a machine integer.
    private WIDTH_DESCRIPTOR = /\A0*[1-9][0-9]*w\z/

    protected def initialize(@value : String)
    end

    # Returns the validated list or nil if any candidate is invalid.
    def self.parse(srcset : String) : SafeSrcSet?
      parse!(srcset)
    rescue UnsafeSrcSetError | SafeURL::UnsafeURLError
      nil
    end

    # Validates every URL and its optional descriptor before joining the list.
    def self.parse!(srcset : String) : SafeSrcSet
      candidates = srcset.split(',').map(&.strip).reject(&.empty?)
      raise UnsafeSrcSetError.new("SafeSrcSet: empty srcset") if candidates.empty?

      validated = candidates.map do |candidate|
        parts = candidate.split(/\s+/, 2)
        url_part = parts[0]
        descriptor = parts[1]?

        safe_url = SafeURL.parse!(url_part)

        if descriptor
          unless valid_descriptor?(descriptor)
            raise UnsafeSrcSetError.new("SafeSrcSet: invalid descriptor #{descriptor.inspect} on candidate #{candidate.inspect} (expected a positive integer with w or a positive finite number with x)")
          end
          "#{safe_url} #{descriptor}"
        else
          safe_url.to_s
        end
      end

      new(validated.join(", "))
    end

    private def self.valid_descriptor?(descriptor : String) : Bool
      return true if descriptor.matches?(WIDTH_DESCRIPTOR)
      return false unless descriptor.ends_with?('x')

      HTMLNumber.positive_float?(descriptor.rchop)
    end

    def to_s : String
      @value
    end

    def to_s(io : IO) : Nil
      io << @value
    end
  end
end
