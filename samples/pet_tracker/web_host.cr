require "http/server"
require "json"
require "log"
require "random/secure"
require "./screens"

# Live web host for the same `PetTracker::Screens` tree the Mac and iPhone
# apps mount. Each browser keeps one `Store` behind a session cookie. The page
# script posts an event naming a rendered view; the host finds that view in
# the last render, runs its own callback (the block the screen gave it, which
# sends the action to the store), renders the tree again and returns the new
# body for the script to patch in place.
module PetTracker::WebHost
  Log = ::Log.for(self)

  # The largest event body the host reads. A note holds 400 characters.
  EVENT_BYTE_LIMIT = 16_384

  # Delay before a session on the loading page receives `loaded`, as the
  # native host does after sign-in.
  LOADING_DELAY_MS = 900_u16

  # One browser event, as `web_live.js` posts it. `target` is a rendered
  # view's id (or `dialog`, or a `host:` event); `control_value` is what the control
  # now holds.
  struct Event
    include JSON::Serializable

    getter target : String = ""
    getter control_value : String = ""
    getter viewport_width : UInt16 = 1440_u16
    getter? prefers_dark : Bool = false
  end

  # The patch the page script applies: the new body, the appearance and
  # layout on the root element, and an optional event to post later.
  struct Patch
    include JSON::Serializable

    getter body : String
    getter theme : String
    getter layout : String
    getter page : String
    getter follow_up : String
    getter follow_up_delay_ms : UInt16

    def initialize(@body : String, @theme : String, @layout : String, @page : String, @follow_up : String, @follow_up_delay_ms : UInt16)
    end
  end

  enum Appearance : UInt8
    System
    Light
    Dark

    # The value written to `data-ap-theme` on the root, empty for System.
    def theme_attribute : String
      system? ? "" : to_s.downcase
    end
  end

  # The records as an atomic JSON file, the same archive the Apple hosts
  # keep under Application Support.
  class RecordsFile
    getter path : String

    def initialize(@path : String)
      Dir.mkdir_p(File.dirname(@path))
    end

    def read : String
      File.exists?(@path) ? File.read(@path) : ""
    end

    def write(archive : String) : Nil
      temporary_path = "#{@path}.#{Random::Secure.hex(4)}.tmp"
      File.write(temporary_path, archive)
      File.rename(temporary_path, @path)
    end
  end

  # Runs the callback a rendered view carries with the value the browser
  # sent. Values outside the control's own range are ignored.
  struct RunViewCallback
    def initialize(@view : UI::View, @value : String)
    end

    def perform : Nil
      view = @view
      if view.is_a?(UI::Button) || view.is_a?(UI::IconButton) || view.is_a?(UI::Card)
        if tap = view.on_tap
          tap.call
        end
      elsif view.is_a?(UI::TextField) || view.is_a?(UI::SecureField) || view.is_a?(UI::SearchField) || view.is_a?(UI::TextArea)
        if change = view.on_change
          change.call(@value)
        end
      elsif view.is_a?(UI::Toggle)
        if change = view.on_change
          change.call(@value == "true")
        end
      elsif view.is_a?(UI::SegmentedControl)
        choose(view.on_change, view.segments.size)
      elsif view.is_a?(UI::TabView)
        choose(view.on_change, view.tabs.size)
      elsif view.is_a?(UI::Slider)
        slide(view)
      elsif view.is_a?(UI::Stepper)
        step(view)
      elsif view.is_a?(UI::ConfirmationDialog)
        answer(view)
      end
    end

    private def choose(change : Proc(Int32, Nil)?, count : Int32) : Nil
      index = @value.to_i32?
      return unless change && index && 0 <= index < count
      change.call(index)
    end

    private def slide(slider : UI::Slider) : Nil
      number = @value.to_f64?
      change = slider.on_change
      return unless change && number && number.finite?
      return unless slider.minimum <= number <= slider.maximum
      change.call(number)
    end

    private def step(stepper : UI::Stepper) : Nil
      change = stepper.on_change
      return unless change
      direction = case @value
                  when "increment" then 1.0
                  when "decrement" then -1.0
                  else                  return
                  end
      number = (stepper.value + direction * stepper.step_value).clamp(stepper.minimum, stepper.maximum)
      change.call(number) unless number == stepper.value
    end

    private def answer(dialog : UI::ConfirmationDialog) : Nil
      callback = case @value
                 when "confirm" then dialog.on_confirm
                 when "cancel"  then dialog.on_cancel
                 end
      callback.call if callback
    end
  end

  # One browser's store, appearance and layout, and the views of its last
  # render keyed by the id the page script posts back.
  class Session
    getter store : Store
    getter appearance = Appearance::System
    getter last_used : Time::Instant = Time.instant
    @compact = false
    @narrow = false
    @prefers_dark = false
    @saved_revision : UInt64
    @list_of_controls = {} of String => UI::View

    def initialize(@records : RecordsFile, design_tokens : UI::DesignTokens::Tokens)
      @store = Store.new("07a", @records.read)
      @saved_revision = @store.revision
      @renderer = UI::Web::Renderer.new
      @renderer.design_tokens = design_tokens
      @renderer.on_view_rendered = ->(view : UI::View, element : Components::Elements::HTMLElement) do
        register(view, element)
        nil
      end
    end

    def layout : String
      @compact ? "compact" : @narrow ? "narrow" : "wide"
    end

    def handle(event : Event) : Nil
      @last_used = Time.instant
      @prefers_dark = event.prefers_dark?
      fit(event.viewport_width)
      case event.target
      when "host:loaded" then @store.dispatch("loaded")
      when "host:layout" then nil
      else
        if view = @list_of_controls[event.target]?
          RunViewCallback.new(view, event.control_value).perform
        end
      end
      save_if_changed
    end

    # Fits the layout to the browser's measure with the brand breakpoints,
    # as the Apple hosts do with their window.
    def fit(viewport_width : UInt16) : Nil
      breakpoints = @renderer.design_tokens.breakpoints
      @compact = viewport_width < breakpoints.md
      @narrow = viewport_width < breakpoints.lg
    end

    def render_body : String
      @list_of_controls.clear
      screen = Screens.new(@store, @compact, ->(action : String, value : String) { receive(action, value) }, narrow: @narrow)
      @renderer.render(screen.build)
    end

    def patch : Patch
      body = render_body
      loading = @store.page == "loading"
      Patch.new(body, @appearance.theme_attribute, layout, @store.page, loading ? "host:loaded" : "", loading ? LOADING_DELAY_MS : 0_u16)
    end

    def document : String
      body = render_body
      breakpoints = @renderer.design_tokens.breakpoints
      String.build do |html|
        html << %(<!doctype html>\n<html lang="en")
        theme = @appearance.theme_attribute
        html << %( data-ap-theme=") << theme << '"' unless theme.empty?
        html << %( data-pt-layout=") << layout << %(" data-pt-page=") << @store.page
        html << %(" data-pt-compact-below=") << breakpoints.md.to_i << %(" data-pt-narrow-below=") << breakpoints.lg.to_i << %(">\n)
        html << "<head>\n" << Components::Elements::Meta.charset("utf-8").render << '\n'
        html << Components::Elements::Meta.viewport.render << '\n'
        html << "<title>Pet Tracker</title>\n"
        html << @renderer.inject_theme_css
        html << %(<link rel="stylesheet" href="web_live.css">\n<script src="web_live.js" defer></script>\n)
        html << "</head>\n<body>\n" << body << "\n</body>\n</html>\n"
      end
    end

    # The screens' theme button belongs to the host, as on the Apple
    # platforms; every other action goes to the store.
    private def receive(action : String, value : String) : Nil
      if action == "theme"
        @appearance = case @appearance
                      when .light? then Appearance::Dark
                      when .dark?  then Appearance::Light
                      else              @prefers_dark ? Appearance::Light : Appearance::Dark
                      end
      else
        @store.dispatch(action, value)
      end
    end

    private def save_if_changed : Nil
      return if @store.revision == @saved_revision
      @records.write(@store.archive)
      @saved_revision = @store.revision
    end

    private def register(view : UI::View, element : Components::Elements::HTMLElement) : Nil
      key = if view.is_a?(UI::ConfirmationDialog)
              "dialog"
            elsif (id = view.id) && element["id"] == id
              id
            end
      return unless key
      kind = event_kind(view)
      return unless kind
      @list_of_controls[key] = view
      element.set_attribute("data-live", kind)
      element.set_attribute("data-live-key", key)
      if view.is_a?(UI::Card)
        element.set_attribute("role", "button")
        element.set_attribute("tabindex", "0")
      end
    end

    private def event_kind(view : UI::View) : String?
      if view.is_a?(UI::Button) || view.is_a?(UI::IconButton)
        "tap"
      elsif view.is_a?(UI::Card)
        view.on_tap ? "tap" : nil
      elsif view.is_a?(UI::TextField) || view.is_a?(UI::SecureField) || view.is_a?(UI::SearchField) || view.is_a?(UI::TextArea)
        "text"
      elsif view.is_a?(UI::Toggle)
        "toggle"
      elsif view.is_a?(UI::SegmentedControl)
        "segments"
      elsif view.is_a?(UI::TabView)
        "tabs"
      elsif view.is_a?(UI::Slider)
        "slider"
      elsif view.is_a?(UI::Stepper)
        "stepper"
      elsif view.is_a?(UI::ConfirmationDialog)
        "dialog"
      end
    end
  end

  # Sessions by cookie token. The oldest idle session leaves first once the
  # list is full, so the host's memory stays bounded.
  class SessionList
    LIMIT = 64

    @list_of_sessions = {} of String => Session

    def initialize(@records : RecordsFile, @design_tokens : UI::DesignTokens::Tokens)
    end

    def fetch(token : String?) : {String, Session}
      if token && (session = @list_of_sessions[token]?)
        return {token, session}
      end
      if @list_of_sessions.size >= LIMIT
        oldest = @list_of_sessions.min_by { |_, candidate| candidate.last_used }
        @list_of_sessions.delete(oldest.first)
      end
      fresh_token = Random::Secure.hex(16)
      session = Session.new(@records, @design_tokens)
      @list_of_sessions[fresh_token] = session
      {fresh_token, session}
    end
  end

  # Serves the page, the events endpoint, the page script and the sample's
  # own fonts and vectors.
  class Handler
    include HTTP::Handler

    COOKIE          = "pet_tracker_session"
    VIEWPORT_COOKIE = "pet_tracker_viewport"
    VIEWPORT_HINT   = "Sec-CH-Viewport-Width"

    # Records the window's measure, then loads the page again.
    MEASURE_FIRST = <<-HTML
      <!doctype html>
      <html lang="en"><head><meta charset="utf-8">#{Components::Elements::Meta.viewport.render}<title>Pet Tracker</title>
      <script>document.cookie = "#{VIEWPORT_COOKIE}=" + Math.round(innerWidth) + "; path=/; SameSite=Strict"; location.replace("/?fit=1");</script>
      </head><body></body></html>
      HTML

    TYPES = {".svg" => "image/svg+xml", ".woff2" => "font/woff2", ".txt" => "text/plain; charset=utf-8",
             ".js" => "text/javascript; charset=utf-8", ".css" => "text/css; charset=utf-8"}

    @mutex = Mutex.new

    def initialize(@sessions : SessionList, @list_of_assets : Hash(String, String))
    end

    def call(context : HTTP::Server::Context) : Nil
      request = context.request
      if request.path == "/" && request.method == "GET"
        page(context)
      elsif request.path == "/events" && request.method == "POST"
        event(context)
      elsif request.method == "GET" && (path = @list_of_assets[request.path.lchop('/')]?)
        asset(context, path)
      else
        context.response.respond_with_status(:not_found)
      end
    rescue error : JSON::ParseException
      Log.warn { "Refused an event: #{error.message}" }
      context.response.respond_with_status(:bad_request)
    end

    # The first paint already has the layout the window needs: the measure
    # comes from the viewport client hint or the cookie the page script
    # keeps. Without either, a one-line page records the measure and asks
    # again before anything paints; `?fit=1` stops a browser that refuses
    # the cookie from asking twice.
    private def page(context : HTTP::Server::Context) : Nil
      request = context.request
      response = context.response
      response.headers["Accept-CH"] = VIEWPORT_HINT
      response.headers["Critical-CH"] = VIEWPORT_HINT
      response.headers["Vary"] = VIEWPORT_HINT
      response.headers["Cache-Control"] = "no-store"
      response.content_type = "text/html; charset=utf-8"
      measure = viewport_measure(request)
      if measure.nil? && request.query_params["fit"]? != "1"
        return response.print(MEASURE_FIRST)
      end
      html = @mutex.synchronize do
        token, session = @sessions.fetch(request.cookies[COOKIE]?.try(&.value))
        remember(context, token)
        session.fit(measure) if measure
        session.document
      end
      response.print(html)
    end

    private def viewport_measure(request : HTTP::Request) : UInt16?
      hint = request.headers[VIEWPORT_HINT]?.try(&.to_u16?)
      return hint if hint && hint > 0
      cookie = request.cookies[VIEWPORT_COOKIE]?.try(&.value.to_u16?)
      cookie if cookie && cookie > 0
    end

    private def event(context : HTTP::Server::Context) : Nil
      request = context.request
      unless request.headers["Content-Type"]?.try(&.starts_with?("application/json"))
        return context.response.respond_with_status(:unsupported_media_type)
      end
      body = request.body
      return context.response.respond_with_status(:bad_request) unless body
      payload = String.build { |text| IO.copy(body, text, EVENT_BYTE_LIMIT + 1) }
      return context.response.respond_with_status(:payload_too_large) if payload.bytesize > EVENT_BYTE_LIMIT
      event = Event.from_json(payload)
      patch = @mutex.synchronize do
        token, session = @sessions.fetch(request.cookies[COOKIE]?.try(&.value))
        remember(context, token)
        session.handle(event)
        session.patch
      end
      context.response.content_type = "application/json"
      context.response.headers["Cache-Control"] = "no-store"
      patch.to_json(context.response)
    end

    private def asset(context : HTTP::Server::Context, path : String) : Nil
      context.response.content_type = TYPES[File.extname(path)]? || "application/octet-stream"
      File.open(path) { |file| IO.copy(file, context.response) }
    end

    private def remember(context : HTTP::Server::Context, token : String) : Nil
      cookie = HTTP::Cookie.new(COOKIE, token, path: "/", http_only: true, samesite: :strict)
      context.response.cookies << cookie
    end
  end

  # The served files by name: the sample's art, the shared fonts and their
  # licenses, the icon sprite, and the page script and styles.
  def self.list_of_assets(root : String) : Hash(String, String)
    list_of_patterns = ["samples/pet_tracker/Art/*.{woff2,svg}", "samples/cross_platform/fonts/*.{woff2,txt}",
                        "public/icons/ap-icons.svg", "samples/pet_tracker/web_live.{js,css}"]
    list_of_assets = {} of String => String
    list_of_patterns.each do |pattern|
      Dir.glob(File.join(root, pattern)).each { |path| list_of_assets[File.basename(path)] = path }
    end
    list_of_assets
  end
end
