module Components
  module CSS
    module Engine
      # Parses CSS class names and generates appropriate rules
      class Parser
        # Parse a utility class name into property declarations
        def self.parse_utility(class_name : String, config : Config) : Hash(String, String)?
          # Remove any prefix modifiers (hover:, sm:, etc.)
          base_class = class_name.split(":").last
          parse_spacing(base_class, config) ||
            parse_display_and_position(base_class) ||
            parse_flex(base_class) ||
            parse_alignment_and_gap(base_class, config) ||
            parse_dimensions(base_class, config) ||
            parse_typography(base_class, config) ||
            parse_colors(base_class, config) ||
            parse_borders_and_shadows(base_class, config) ||
            parse_effects(base_class, config) ||
            parse_timing(base_class) ||
            parse_transforms(base_class, config) ||
            parse_accessibility_and_layout(base_class, config)
        end

        private def self.parse_accessibility_and_layout(base_class : String, config : Config) : Hash(String, String)?
          parse_visibility_and_cursor(base_class) ||
            parse_ring(base_class, config) ||
            parse_outline_and_minimum_size(base_class, config) ||
            parse_logical_spacing(base_class, config) ||
            parse_container_and_scroll_padding(base_class, config) ||
            parse_scroll_margin(base_class, config) ||
            parse_interaction(base_class) ||
            parse_control_colors(base_class, config) ||
            parse_layout(base_class) ||
            parse_overflow_and_text(base_class)
        end

        private def self.parse_spacing(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          when /\Am-(.+)\z/
            parse_margin($1, config)
          when /\Amx-(.+)\z/
            parse_margin_x($1, config)
          when /\Amy-(.+)\z/
            parse_margin_y($1, config)
          when /\Amt-(.+)\z/, /\Amr-(.+)\z/, /\Amb-(.+)\z/, /\Aml-(.+)\z/
            parse_margin_side(base_class, config)
          when /\Ap-(.+)\z/
            parse_padding($1, config)
          when /\Apx-(.+)\z/
            parse_padding_x($1, config)
          when /\Apy-(.+)\z/
            parse_padding_y($1, config)
          when /\Apt-(.+)\z/, /\Apr-(.+)\z/, /\Apb-(.+)\z/, /\Apl-(.+)\z/
            parse_padding_side(base_class, config)
          end
        end

        private def self.parse_display_and_position(base_class : String) : Hash(String, String)?
          case base_class
          when "block"
            {"display" => "block"}
          when "inline-block"
            {"display" => "inline-block"}
          when "inline"
            {"display" => "inline"}
          when "flex"
            {"display" => "flex"}
          when "inline-flex"
            {"display" => "inline-flex"}
          when "grid"
            {"display" => "grid"}
          when "hidden"
            {"display" => "none"}
          when "relative"
            {"position" => "relative"}
          when "absolute"
            {"position" => "absolute"}
          when "fixed"
            {"position" => "fixed"}
          when "sticky"
            {"position" => "sticky"}
          end
        end

        private def self.parse_flex(base_class : String) : Hash(String, String)?
          case base_class
          when "flex-row"
            {"flex-direction" => "row"}
          when "flex-col"
            {"flex-direction" => "column"}
          when "flex-wrap"
            {"flex-wrap" => "wrap"}
          when "flex-nowrap"
            {"flex-wrap" => "nowrap"}
          end
        end

        private def self.parse_alignment_and_gap(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          when "items-center"
            {"align-items" => "center"}
          when "items-start"
            {"align-items" => "flex-start"}
          when "items-end"
            {"align-items" => "flex-end"}
          when "justify-center"
            {"justify-content" => "center"}
          when "justify-between"
            {"justify-content" => "space-between"}
          when "justify-around"
            {"justify-content" => "space-around"}
          when "justify-start"
            {"justify-content" => "flex-start"}
          when "justify-end"
            {"justify-content" => "flex-end"}
          when /\Agap-(.+)\z/
            if value = config.spacing[$1]?
              {"gap" => value}
            end
          end
        end

        private def self.parse_dimensions(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          when "w-full"
            {"width" => "100%"}
          when "w-auto"
            {"width" => "auto"}
          when /\Aw-(.+)\z/
            if value = config.spacing[$1]?
              {"width" => value}
            end
          when "h-full"
            {"height" => "100%"}
          when "h-auto"
            {"height" => "auto"}
          when /\Ah-(.+)\z/
            if value = config.spacing[$1]?
              {"height" => value}
            end
          when "min-w-full"
            {"min-width" => "100%"}
          when "max-w-full"
            {"max-width" => "100%"}
          end
        end

        private def self.parse_typography(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          when /\Afont-(.+)\z/
            parse_font($1, config)
          when /\Aleading-(.+)\z/
            if value = config.line_heights[$1]?
              {"line-height" => value}
            end
          when /\Atracking-(.+)\z/
            if value = config.letter_spacing[$1]?
              {"letter-spacing" => value}
            end
          end
        end

        private def self.parse_colors(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          when "bg-gradient-brand"
            {"background-image" => "linear-gradient(135deg, var(--ap-color-brand-primary), var(--ap-color-brand-accent))"}
          when "bg-size-200"
            {"background-size" => "200% 200%"}
            # Colors
          when /\Abg-(.+)\z/
            if color = config.get_color($1)
              {"background-color" => color}
            end
          when /\Atext-(.+)\z/
            parse_text($1, config)
          end
        end

        private def self.parse_borders_and_shadows(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          # Borders. A digit-only suffix is a width, so it is matched before the color lookup.
          when "border"
            {"border-width" => "1px"}
          when /\Aborder-(\d+)\z/
            {"border-width" => "#{$1}px"}
          when /\Aborder-(.+)\z/
            if color = config.get_color($1)
              {"border-color" => color}
            end
          when /\Arounded(?:-(.+))?\z/
            radius = $1? || "DEFAULT"
            if value = config.border_radius[radius]?
              {"border-radius" => value}
            end

            # Shadows
          when /\Ashadow(?:-(.+))?\z/
            size = $1? || "DEFAULT"
            if value = config.shadows[size]?
              {"box-shadow" => value}
            end
          end
        end

        private def self.parse_effects(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          when /\Aopacity-(.+)\z/
            if value = config.opacity[$1]?
              {"opacity" => value}
            end
            # Z-index
          when /\Az-(.+)\z/
            if value = config.z_index[$1]?
              {"z-index" => value}
            end
            # Transitions
          when /\Atransition(?:-(.+))?\z/
            type = $1? || "DEFAULT"
            if value = config.transitions[type]?
              {"transition" => value}
            end
          end
        end

        private def self.parse_timing(base_class : String) : Hash(String, String)?
          case base_class
          when /\Aduration-(.+)\z/
            {
              "transition-duration" => case $1
              when "instant" then "var(--ap-motion-duration-instant)"
              when "fast"    then "var(--ap-motion-duration-fast)"
              when "base"    then "var(--ap-motion-duration-base)"
              when "slow"    then "var(--ap-motion-duration-slow)"
              else                "#{$1}ms"
              end,
            }
          when /\Aease-(.+)\z/
            {
              "transition-timing-function" => case $1
              when "standard"   then "var(--ap-motion-ease-standard)"
              when "emphasized" then "var(--ap-motion-ease-emphasized)"
              when "spring"     then "var(--ap-motion-spring)"
              else                   "var(--ap-motion-ease-standard)"
              end,
            }
          end
        end

        private def self.parse_transforms(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          when "transform"
            {"transform" => "translateZ(0)"}
          when /\Atranslate-y-(.+)\z/
            if value = config.spacing[$1]?
              {"transform" => "translateY(#{value})"}
            end
          when /\A-translate-y-(.+)\z/
            if value = config.spacing[$1]?
              {"transform" => "translateY(calc(#{value} * -1))"}
            end
          when /\Ascale-(\d+)\z/
            {"transform" => "scale(#{$1.to_f / 100})"}
          when /\Arotate-(\-?\d+)\z/
            {"transform" => "rotate(#{$1}deg)"}
          when "animate-row-in"
            {"animation" => "ap-row-enter var(--ap-motion-duration-base) var(--ap-motion-ease-emphasized) both"}
          when "animate-row-out"
            {"animation" => "ap-row-exit var(--ap-motion-duration-fast) var(--ap-motion-ease-standard) both"}
          when "animate-section-in"
            {"animation" => "ap-section-reveal var(--ap-motion-duration-slow) var(--ap-motion-ease-emphasized) both"}
          end
        end

        private def self.parse_visibility_and_cursor(base_class : String) : Hash(String, String)?
          case base_class
          when "overflow-hidden"
            {"overflow" => "hidden"}
          when "overflow-auto"
            {"overflow" => "auto"}
          when "overflow-scroll"
            {"overflow" => "scroll"}
          when "overflow-visible"
            {"overflow" => "visible"}
            # Cursor
          when "cursor-pointer"
            {"cursor" => "pointer"}
          when "cursor-default"
            {"cursor" => "default"}
          when "cursor-not-allowed"
            {"cursor" => "not-allowed"}
            # Screen reader utilities (WCAG 1.1.1)
          when "sr-only"
            {
              "position"     => "absolute",
              "width"        => "1px",
              "height"       => "1px",
              "padding"      => "0",
              "margin"       => "-1px",
              "overflow"     => "hidden",
              "clip"         => "rect(0, 0, 0, 0)",
              "white-space"  => "nowrap",
              "border-width" => "0",
            }
          when "not-sr-only"
            {
              "position"    => "static",
              "width"       => "auto",
              "height"      => "auto",
              "padding"     => "0",
              "margin"      => "0",
              "overflow"    => "visible",
              "clip"        => "auto",
              "white-space" => "normal",
            }
          end
        end

        private def self.parse_ring(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          # Focus ring utilities (WCAG 2.4.7)
          when "ring"
            {"box-shadow" => "0 0 0 3px oklch(0.623 0.214 259.815 / 0.5)"}
          when "ring-0"
            {"box-shadow" => "0 0 0 0px oklch(0.623 0.214 259.815 / 0.5)"}
          when "ring-1"
            {"box-shadow" => "0 0 0 1px oklch(0.623 0.214 259.815 / 0.5)"}
          when "ring-2"
            {"box-shadow" => "0 0 0 2px oklch(0.623 0.214 259.815 / 0.5)"}
          when "ring-4"
            {"box-shadow" => "0 0 0 4px oklch(0.623 0.214 259.815 / 0.5)"}
          when "ring-8"
            {"box-shadow" => "0 0 0 8px oklch(0.623 0.214 259.815 / 0.5)"}
          when "ring-inset"
            {"box-shadow" => "inset 0 0 0 3px oklch(0.623 0.214 259.815 / 0.5)"}
          when /\Aring-(.+)\z/
            if color = config.get_color($1)
              {"box-shadow" => "0 0 0 3px #{color}"}
            end
          end
        end

        private def self.parse_outline_and_minimum_size(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          when /\Aoutline-(\d+)\z/
            {"outline-width" => "#{$1}px"}
          when "outline-none"
            {"outline" => "2px solid transparent", "outline-offset" => "2px"}
          when /\Aoutline-offset-(\d+)\z/
            {"outline-offset" => "#{$1}px"}
            # Min-width / Min-height (WCAG 2.5.8 Target Size)
          when "min-w-0"
            {"min-width" => "0px"}
          when /\Amin-w-(.+)\z/
            if value = config.spacing[$1]?
              {"min-width" => value}
            end
          when "min-h-0"
            {"min-height" => "0px"}
          when /\Amin-h-(.+)\z/
            if value = config.spacing[$1]?
              {"min-height" => value}
            end
          end
        end

        private def self.parse_logical_spacing(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          when /\Ams-(.+)\z/
            if value = config.spacing[$1]?
              {"margin-inline-start" => value}
            end
          when /\Ame-(.+)\z/
            if value = config.spacing[$1]?
              {"margin-inline-end" => value}
            end
          when /\Aps-(.+)\z/
            if value = config.spacing[$1]?
              {"padding-inline-start" => value}
            end
          when /\Ape-(.+)\z/
            if value = config.spacing[$1]?
              {"padding-inline-end" => value}
            end
          end
        end

        private def self.parse_container_and_scroll_padding(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          when "container"
            {"container-type" => "inline-size"}
            # Scroll padding/margin (WCAG 2.4.11 Focus Not Obscured)
          when /\Ascroll-p-(.+)\z/
            if value = config.spacing[$1]?
              {"scroll-padding" => value}
            end
          when /\Ascroll-pt-(.+)\z/
            if value = config.spacing[$1]?
              {"scroll-padding-top" => value}
            end
          when /\Ascroll-pb-(.+)\z/
            if value = config.spacing[$1]?
              {"scroll-padding-bottom" => value}
            end
          end
        end

        private def self.parse_scroll_margin(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          when /\Ascroll-m-(.+)\z/
            if value = config.spacing[$1]?
              {"scroll-margin" => value}
            end
          when /\Ascroll-mt-(.+)\z/
            if value = config.spacing[$1]?
              {"scroll-margin-top" => value}
            end
          when /\Ascroll-mb-(.+)\z/
            if value = config.spacing[$1]?
              {"scroll-margin-bottom" => value}
            end
          end
        end

        private def self.parse_interaction(base_class : String) : Hash(String, String)?
          case base_class
          # Touch action (WCAG 2.5.2)
          when "touch-auto"
            {"touch-action" => "auto"}
          when "touch-none"
            {"touch-action" => "none"}
          when "touch-manipulation"
            {"touch-action" => "manipulation"}
            # User select (WCAG 3.3.8)
          when "select-all"
            {"-webkit-user-select" => "all", "user-select" => "all"}
          when "select-text"
            {"-webkit-user-select" => "text", "user-select" => "text"}
          when "select-none"
            {"-webkit-user-select" => "none", "user-select" => "none"}
          when "select-auto"
            {"-webkit-user-select" => "auto", "user-select" => "auto"}
            # Appearance
          when "appearance-none"
            {"appearance" => "none"}
          when "appearance-auto"
            {"appearance" => "auto"}
            # Forced color adjust
          when "forced-color-adjust-auto"
            {"forced-color-adjust" => "auto"}
          when "forced-color-adjust-none"
            {"forced-color-adjust" => "none"}
          end
        end

        private def self.parse_control_colors(base_class : String, config : Config) : Hash(String, String)?
          case base_class
          when "accent-auto"
            {"accent-color" => "auto"}
          when /\Aaccent-(.+)\z/
            if color = config.get_color($1)
              {"accent-color" => color}
            end
            # Caret color
          when /\Acaret-(.+)\z/
            if color = config.get_color($1)
              {"caret-color" => color}
            end
          end
        end

        private def self.parse_layout(base_class : String) : Hash(String, String)?
          case base_class
          # Center anything: `grid place-items-center`
          when /\Aplace-items-(start|end|center|stretch|baseline)\z/
            {"place-items" => $1}
          when /\Aplace-content-(start|end|center|stretch|between|around|evenly)\z/
            {"place-content" => place_distribution($1)}
          when /\Aplace-self-(auto|start|end|center|stretch)\z/
            {"place-self" => $1}
            # Line clamp: cut text to N lines with an ellipsis
          when /\Aline-clamp-([1-9]\d*)\z/
            {
              "overflow"           => "hidden",
              "display"            => "-webkit-box",
              "-webkit-box-orient" => "vertical",
              "-webkit-line-clamp" => $1,
            }
          when "line-clamp-none"
            {
              "overflow"           => "visible",
              "display"            => "block",
              "-webkit-box-orient" => "horizontal",
              "-webkit-line-clamp" => "unset",
            }
            # Aspect ratio: reserve media space before it loads
          when "aspect-auto"
            {"aspect-ratio" => "auto"}
          when "aspect-square"
            {"aspect-ratio" => "1 / 1"}
          when "aspect-video"
            {"aspect-ratio" => "16 / 9"}
          when /\Aaspect-\[(\d+(?:\.\d+)?)\/(\d+(?:\.\d+)?)\]\z/
            {"aspect-ratio" => "#{$1} / #{$2}"}
          end
        end

        private def self.parse_overflow_and_text(base_class : String) : Hash(String, String)?
          case base_class
          when "scrollbar-gutter-auto"
            {"scrollbar-gutter" => "auto"}
          when "scrollbar-gutter-stable"
            {"scrollbar-gutter" => "stable"}
          when "scrollbar-gutter-both"
            {"scrollbar-gutter" => "stable both-edges"}
            # Pointer events: decorative overlays let clicks through
          when "pointer-events-none"
            {"pointer-events" => "none"}
          when "pointer-events-auto"
            {"pointer-events" => "auto"}
            # Whitespace
          when /\Awhitespace-(normal|nowrap|pre|pre-line|pre-wrap|break-spaces)\z/
            {"white-space" => $1}
          when /\Awhitespace-collapse-(collapse|preserve|preserve-breaks|preserve-spaces)\z/
            {"white-space-collapse" => $1}
            # List counter styles, including the Chinese formal numerals
          when /\Alist-(none|disc|decimal|cjk-decimal|simp-chinese-informal|simp-chinese-formal|trad-chinese-informal|trad-chinese-formal)\z/
            {"list-style-type" => $1}
          end
        end

        # The `place-content` value for a Tailwind distribution word.
        private def self.place_distribution(word : String) : String
          case word
          when "between" then "space-between"
          when "around"  then "space-around"
          when "evenly"  then "space-evenly"
          else                word
          end
        end

        # Parse margin utilities
        private def self.parse_margin(value : String, config : Config) : Hash(String, String)?
          if spacing = config.spacing[value]?
            {"margin" => spacing}
          end
        end

        private def self.parse_margin_x(value : String, config : Config) : Hash(String, String)?
          if spacing = config.spacing[value]?
            {
              "margin-left"  => spacing,
              "margin-right" => spacing,
            }
          end
        end

        private def self.parse_margin_y(value : String, config : Config) : Hash(String, String)?
          if spacing = config.spacing[value]?
            {
              "margin-top"    => spacing,
              "margin-bottom" => spacing,
            }
          end
        end

        private def self.parse_margin_side(class_name : String, config : Config) : Hash(String, String)?
          case class_name
          when /\Amt-(.+)\z/
            if spacing = config.spacing[$1]?
              {"margin-top" => spacing}
            end
          when /\Amr-(.+)\z/
            if spacing = config.spacing[$1]?
              {"margin-right" => spacing}
            end
          when /\Amb-(.+)\z/
            if spacing = config.spacing[$1]?
              {"margin-bottom" => spacing}
            end
          when /\Aml-(.+)\z/
            if spacing = config.spacing[$1]?
              {"margin-left" => spacing}
            end
          end
        end

        # Parse padding utilities
        private def self.parse_padding(value : String, config : Config) : Hash(String, String)?
          if spacing = config.spacing[value]?
            {"padding" => spacing}
          end
        end

        private def self.parse_padding_x(value : String, config : Config) : Hash(String, String)?
          if spacing = config.spacing[value]?
            {
              "padding-left"  => spacing,
              "padding-right" => spacing,
            }
          end
        end

        private def self.parse_padding_y(value : String, config : Config) : Hash(String, String)?
          if spacing = config.spacing[value]?
            {
              "padding-top"    => spacing,
              "padding-bottom" => spacing,
            }
          end
        end

        private def self.parse_padding_side(class_name : String, config : Config) : Hash(String, String)?
          case class_name
          when /\Apt-(.+)\z/
            if spacing = config.spacing[$1]?
              {"padding-top" => spacing}
            end
          when /\Apr-(.+)\z/
            if spacing = config.spacing[$1]?
              {"padding-right" => spacing}
            end
          when /\Apb-(.+)\z/
            if spacing = config.spacing[$1]?
              {"padding-bottom" => spacing}
            end
          when /\Apl-(.+)\z/
            if spacing = config.spacing[$1]?
              {"padding-left" => spacing}
            end
          end
        end

        # Parse text utilities
        private def self.parse_text(value : String, config : Config) : Hash(String, String)?
          # Check if it's a font size
          if size = config.font_sizes[value]?
            {"font-size" => size}
          elsif color = config.get_color(value)
            {"color" => color}
          else
            # Text alignment
            case value
            when "left"
              {"text-align" => "left"}
            when "center"
              {"text-align" => "center"}
            when "right"
              {"text-align" => "right"}
            when "justify"
              {"text-align" => "justify"}
            end
          end
        end

        # Parse font utilities
        private def self.parse_font(value : String, config : Config) : Hash(String, String)?
          # Font weight
          case value
          when "thin"
            {"font-weight" => "100"}
          when "light"
            {"font-weight" => "300"}
          when "normal"
            {"font-weight" => "400"}
          when "medium"
            {"font-weight" => "500"}
          when "semibold"
            {"font-weight" => "600"}
          when "bold"
            {"font-weight" => "700"}
          when "extrabold"
            {"font-weight" => "800"}
          when "black"
            {"font-weight" => "900"}
          else
            # Font family
            if family = config.fonts[value]?
              {"font-family" => family}
            end
          end
        end

        # Extract modifiers from a class name
        def self.extract_modifiers(class_name : String) : {modifiers: Array(String), base: String}
          parts = class_name.split(":")
          if parts.size > 1
            {modifiers: parts[0..-2], base: parts[-1]}
          else
            {modifiers: [] of String, base: class_name}
          end
        end
      end
    end
  end
end
