module UI
  # :nodoc:
  # The characters `UI::CounterStyle` draws with.
  module CounterStyleGlyphs
    CJK_DECIMAL_DIGITS = {'〇', '一', '二', '三', '四', '五', '六', '七', '八', '九'}
    INFORMAL_DIGITS    = {'零', '一', '二', '三', '四', '五', '六', '七', '八', '九'}
    SIMP_FORMAL_DIGITS = {'零', '壹', '贰', '叁', '肆', '伍', '陆', '柒', '捌', '玖'}
    TRAD_FORMAL_DIGITS = {'零', '壹', '貳', '參', '肆', '伍', '陸', '柒', '捌', '玖'}
    INFORMAL_MARKERS   = {'十', '百', '千'}
    FORMAL_MARKERS     = {'拾', '佰', '仟'}
    CHINESE_RANGE      = -9999..9999
  end

  # The marker style of a numbered list, after CSS `list-style-type`. The
  # Chinese formal styles are the "financial" numerals printed on receipts
  # and banknotes (壹 贰 叁), which cannot be altered by adding a stroke.
  #
  # The web uses the browser's own counter style; every other platform draws
  # the marker as text from `#marker`, which follows the same algorithm
  # (CSS Counter Styles Level 3, section 7.1.3).
  #
  # ```
  # UI::CounterStyle::SimpChineseFormal.marker(3)    # => "叁、"
  # UI::CounterStyle::SimpChineseFormal.marker(1010) # => "壹仟零壹拾、"
  # UI::CounterStyle::TradChineseFormal.marker(12)   # => "壹拾貳、"
  # UI::CounterStyle::SimpChineseInformal.marker(12) # => "十二、"
  # ```
  #
  # - Web: `list-style-type: simp-chinese-formal` (utility class
  #   `list-simp-chinese-formal`).
  # - macOS and iOS: `NSTextList` has no Chinese formal format, so the marker
  #   is text from `#marker`.
  # - Linux (GTK 4, documented): GTK draws no list markers; the marker is text
  #   from `#marker`.
  enum CounterStyle
    # 1. 2. 3.
    Decimal
    # 〇 一 二, one character per digit; the Chinese styles' fallback
    # outside -9999 to 9999.
    CjkDecimal
    # 一 二 三 … 十二.
    SimpChineseInformal
    # 壹 贰 叁 … 壹拾贰.
    SimpChineseFormal
    # 一 二 三 … 十二, traditional characters.
    TradChineseInformal
    # 壹 貳 參 … 壹拾貳.
    TradChineseFormal

    # The CSS `list-style-type` keyword, for example `"simp-chinese-formal"`.
    def css_value : String
      to_s.underscore.tr("_", "-")
    end

    # The marker for *value*, with the style's suffix: `"3. "`, `"叁、"`.
    def marker(value : Int) : String
      decimal? ? "#{value}. " : "#{representation(value)}、"
    end

    # The counter representation of *value*, without a suffix.
    def representation(value : Int) : String
      case self
      in .decimal?
        value.to_s
      in .cjk_decimal?
        cjk_decimal(value)
      in .simp_chinese_informal?, .simp_chinese_formal?, .trad_chinese_informal?, .trad_chinese_formal?
        CounterStyleGlyphs::CHINESE_RANGE.includes?(value) ? chinese(value) : cjk_decimal(value)
      end
    end

    private def cjk_decimal(value : Int) : String
      # The digits come from `to_s` with the sign dropped, so the minimum
      # integer (whose `abs` overflows) formats too.
      digits = value.to_s.lchop('-').each_char.join { |digit| CounterStyleGlyphs::CJK_DECIMAL_DIGITS[digit.to_i] }
      value < 0 ? "-#{digits}" : digits
    end

    private def chinese(value : Int) : String
      list_of_digit_characters = chinese_digits
      return list_of_digit_characters[0].to_s if value == 0

      list_of_markers = formal? ? CounterStyleGlyphs::FORMAL_MARKERS : CounterStyleGlyphs::INFORMAL_MARKERS
      magnitude = value.abs.to_i32
      list_of_digits = magnitude.to_s.chars.map(&.to_i)
      # One part per digit from the most significant: a zero digit, or a
      # digit followed by its place marker (十, 百, 千).
      list_of_parts = list_of_digits.map_with_index do |digit, index|
        place = list_of_digits.size - 1 - index
        if digit == 0
          nil
        elsif place == 0
          list_of_digit_characters[digit].to_s
        else
          "#{list_of_digit_characters[digit]}#{list_of_markers[place - 1]}"
        end
      end
      # Trailing zeros are dropped; each run of inner zeros becomes one 零.
      while list_of_parts.size > 0 && list_of_parts.last.nil?
        list_of_parts.pop
      end
      text = String.build do |io|
        previous_was_zero = false
        list_of_parts.each do |part|
          if part
            io << part
            previous_was_zero = false
          else
            io << list_of_digit_characters[0] unless previous_was_zero
            previous_was_zero = true
          end
        end
      end
      # The informal styles say 十二, not 一十二, from 10 to 19.
      text = text.lchop(list_of_digit_characters[1]) if !formal? && (10..19).includes?(magnitude)
      return text unless value < 0
      (simplified? ? "负" : "負") + text
    end

    private def chinese_digits : Tuple(Char, Char, Char, Char, Char, Char, Char, Char, Char, Char)
      case self
      when .simp_chinese_formal? then CounterStyleGlyphs::SIMP_FORMAL_DIGITS
      when .trad_chinese_formal? then CounterStyleGlyphs::TRAD_FORMAL_DIGITS
      else                            CounterStyleGlyphs::INFORMAL_DIGITS
      end
    end

    private def formal? : Bool
      simp_chinese_formal? || trad_chinese_formal?
    end

    private def simplified? : Bool
      simp_chinese_formal? || simp_chinese_informal?
    end
  end
end
