# Container that groups input controls into sections with HIG-conformant spacing.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "../action"
require "./button"

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # A form view. Two usage modes co-exist:
  #
  # 1. **Sectioned form (existing iOS-style grouped semantics)** — built via
  #    `add_section` + adding `Field`s. Renders as grouped `<fieldset>`s on
  #    web; native renderers wrap each section in NSBox / iOS Form-section
  #    chrome.
  #
  # 2. **Flat form (Phase 8A)** — built with `form << child` for simple
  #    sign-in / contact forms. Renders as inline flex-column children
  #    on web. Native renderers fall through to the section-rendering
  #    path unchanged; flat-children mode is web-only in Phase 8A.
  #
  # # Web POST semantics (Phase 8A)
  #
  # When `action` is non-nil, the web renderer wraps the form's children
  # in `<form action="..." method="POST">` and injects a hidden
  # `<input type="hidden" name="_csrf" value="...">` field. The CSRF
  # token resolves in this order:
  #
  # 1. `Form#csrf_token` explicit constructor arg (set once at build time).
  # 2. `UI::RenderContext.csrf_token` threaded into
  #    `UI::Web::Renderer#render(view, render_context:)`.
  # 3. nil — the form still renders, but no hidden CSRF input is emitted.
  #
  # # Submit-button auto-promotion
  #
  # On web, if `action` is non-nil and the form contains exactly ONE
  # `UI::Button` child whose `type` is the default `Type::Button`, the
  # renderer promotes that single button to `Type::Submit` so a browser
  # can submit the form. Multi-button forms do NOT auto-promote — set
  # `type: UI::Button::Type::Submit` explicitly on the intended submitter.
  #
  # Property mutation note: `csrf_token` is read once by the web visit
  # method on the live `Form` instance. Threading via the renderer's
  # `RenderContext` is the supported API for shared trees. Direct
  # post-build mutation of `csrf_token` on a tree that may be re-rendered
  # across requests is unsupported.
  class Form < View
    record Field,
      label : String = "",
      content : View? = nil

    # One group of fields. A section with a *tab_shape* draws as a folder
    # tab over a panel: the tab holds the *tab_icon* (an SF Symbol name on
    # Apple platforms) and the header, and wears *tab_style*; the panel holds
    # the rows and wears *panel_style*. Without a *tab_shape* the section
    # keeps the platform's grouped look and the styles are not drawn.
    record FormSection,
      header : String? = nil,
      fields : Array(Field) = [] of Field,
      footer : String? = nil,
      tab_shape : TabShape? = nil,
      tab_icon : String? = nil,
      panel_style : SurfaceStyle = SurfaceStyle.new,
      tab_style : SurfaceStyle = SurfaceStyle.new

    property sections : Array(FormSection) = [] of FormSection

    # Flat (non-sectioned) children appended via `<<`. Web visit renders
    # these inline after the section chrome. Native visit (Phase 8A
    # scope) ignores `children` — only sections render natively.
    property children : Array(View) = [] of View

    # Web POST target. When nil (default) the web visit does NOT wrap
    # children in a `<form>` element and the form renders identically
    # to its previous sectioned-only behavior. When non-nil the wrapper
    # `<form action="..." method="...">` emits and CSRF + submit-button
    # plumbing engages.
    property action : String? = nil

    # HTTP method for the form wrapper. Defaults to POST. The web
    # renderer normalizes to uppercase.
    property method : String = "POST"

    # CSRF token written to the hidden `<input name="_csrf">` field.
    # Set via the constructor at screen-build time. If left nil the
    # renderer falls back to `UI::RenderContext.csrf_token` threaded
    # through `UI::Web::Renderer#render(view, render_context:)`. If both
    # are nil no hidden CSRF input is emitted.
    property csrf_token : String? = nil

    def initialize(
      *,
      @action : String? = nil,
      @method : String = "POST",
      @csrf_token : String? = nil,
    )
      # Default container-query root so `@container form (...)` rules and
      # the per-element render output both pick up `container-type:
      # inline-size; container-name: form;` without needing the registered
      # class CSS to be loaded.
      @container_query_name = "form"
    end

    # Appends a section and returns it. Give a *tab_shape* to draw the
    # section as a folder tab over a panel (see `FormSection`):
    #
    # ```
    # form.add_section("Storage", tab_shape: UI::TabShape::Angled, tab_icon: "folder",
    #   panel_style: UI::SurfaceStyle.new(background_fill_color: UI::ColorRole::SurfacePanel),
    #   tab_style: UI::SurfaceStyle.new(background_fill_color: UI::ColorRole::SurfaceElevated))
    # ```
    def add_section(
      header : String? = nil,
      footer : String? = nil,
      *,
      tab_shape : TabShape? = nil,
      tab_icon : String? = nil,
      panel_style : SurfaceStyle = SurfaceStyle.new,
      tab_style : SurfaceStyle = SurfaceStyle.new,
    ) : FormSection
      section = FormSection.new(
        header: header,
        footer: footer,
        tab_shape: tab_shape,
        tab_icon: tab_icon,
        panel_style: panel_style,
        tab_style: tab_style,
      )
      @sections << section
      # A column built before this section would leave it out.
      @tabbed_sections_view = nil
      section
    end

    # Whether any section draws as a folder tab over a panel.
    def has_tabbed_sections? : Bool
      sections.any? { |section| !section.tab_shape.nil? }
    end

    # Append a flat (non-sectioned) child. Used by the screen author
    # for simple sign-in / contact forms where iOS-style section
    # grouping isn't needed. Returns the form for chaining.
    def <<(child : View) : self
      @children << child
      self
    end

    # A prominent submit button for this form. Its tap copies *form_state*'s
    # values on the main thread, and the block builds the action that saves
    # them, which runs off the main thread; the button shows pressed, busy
    # after 100 ms, then the outcome (see `UI::Button`). Place it in a
    # section field or after the form: native forms render sections only.
    #
    # ```
    # form.submit_button("Save", form_state) { |values| Drafts::SaveDraft.new(values) }
    # ```
    def submit_button(label : String, form_state : FormState, &build_action : Hash(String, String) -> Action) : Button
      Button.new(label, action: SubmitForm.new(form_state, &build_action),
        style: ButtonStyle::Prominent, type: Button::Type::Submit)
    end

    def field_count : Int32
      sections.sum(&.fields.size)
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
