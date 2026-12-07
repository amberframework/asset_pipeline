# Writes a line to the platform log (NSLog on macOS and iOS) at once, from
# any thread. Crystal's `Log` writes from a fiber on the main thread, which
# gets a turn only between run-loop callbacks, so failures that must show
# while the app runs go here as well.

module UI
  # :nodoc:
  module PlatformLog
    {% if flag?(:macos) || flag?(:ios) %}
      lib LibPlatformLog
        fun ap_ui_log(message : LibC::Char*) : Nil
      end
    {% end %}

    def self.write(message : String) : Nil
      {% if flag?(:macos) || flag?(:ios) %}
        LibPlatformLog.ap_ui_log(message)
      {% end %}
    end
  end
end
