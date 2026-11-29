# The effect seam on a renderer that draws no effects yet (Android): the
# control keeps its static look, and a debug build says so once.

require "log"

module UI
  abstract struct Effect
    # Skips a view's effects on a renderer with no effect support.
    module UnsupportedHost
      Log = ::Log.for("ui.effect")

      @@has_logged_the_skip = Atomic(Bool).new(false)

      # Leaves *view* in its static look. The first view with effects in a
      # debug build logs one line naming *platform_name*; release builds stay
      # silent.
      def self.skip_effects(view : UI::View, platform_name : String) : Nil
        return if view.list_of_effects.empty?
        {% unless flag?(:release) %}
          unless @@has_logged_the_skip.swap(true)
            Log.debug { "#{platform_name} draws no effects yet; views keep their static look (first skipped: #{view.class})" }
          end
        {% end %}
      end
    end
  end
end
