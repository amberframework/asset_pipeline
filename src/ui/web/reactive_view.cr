module UI::Web
  # Renders a single retained UI tree inside a reactive component.
  module ReactiveView
    include UI::PatchSource

    getter patch_events = [] of UI::PatchEvent
    @web_mount : MountedScreen?

    # Returns reactive HTML and publishes just this render's changes.
    def render_view(view : UI::View) : String
      if screen = @web_mount
        @patch_events = screen.update(view).events
        @patch_events.each { |event| dispatch_patch(event) }
      else
        screen = @web_mount = Renderer.new.mount(view)
      end
      screen.html
    end
  end
end

# Keep the component-only entry point independent of UI and native apps
# independent of the socket server.
{% unless flag?(:ios) || flag?(:android) %}
  abstract class Components::Reactive::ReactiveComponent
    include UI::Web::ReactiveView
  end
{% end %}
