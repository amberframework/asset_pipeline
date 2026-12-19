module Components
  # :nodoc:
  module HTMLNumber
    # HTML §2.3.4.3 permits a sign on the exponent and an omitted integer part.
    # Check the spelling before conversion so Crystal extensions stay out of HTML.
    private POSITIVE_FLOAT = /\A(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?\z/

    # Returns whether *value* is an HTML number that parses to a positive finite Float64.
    def self.positive_float?(value : String) : Bool
      return false unless value.matches?(POSITIVE_FLOAT)
      return false unless number = value.to_f64?

      number.finite? && number > 0.0
    end
  end
end
