module Components
  # :nodoc:
  module HTMLNumber
    # HTML §2.3.4.3 permits a sign on the exponent and an omitted integer part.
    # Check the spelling before conversion so Crystal extensions stay out of HTML.
    private UNSIGNED_FLOAT = /\A(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?\z/

    # Returns whether *value* is an HTML number that parses to a positive finite Float64.
    def self.positive_float?(value : String) : Bool
      return false unless number = finite_unsigned(value)

      number > 0.0
    end

    # Returns whether *value* is an HTML number that parses to a finite Float64 of zero or more.
    def self.non_negative_float?(value : String) : Bool
      !finite_unsigned(value).nil?
    end

    private def self.finite_unsigned(value : String) : Float64?
      return nil unless value.matches?(UNSIGNED_FLOAT)
      return nil unless number = value.to_f64?

      number if number.finite?
    end
  end
end
