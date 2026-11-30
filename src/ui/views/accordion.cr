# A stack of disclosure sections where opening one closes the others.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "./disclosure_group"
require "./vstack"

module UI
  # Accordion groups `UI::DisclosureGroup` sections so that one section is
  # open at a time (survey row 48, and the accordion on the catalog vision
  # page). Opening a section closes the one that was open; opening the open
  # section's header again closes it, so every section can be closed.
  #
  # The height of a section and its chevron move on `spring-smooth`
  # (`UI::DesignTokens::MotionScale`); under Reduce Motion they cross-fade
  # in 100 ms.
  #
  # - Web: every section is a `<details name="...">` sharing one name, so the
  #   browser keeps one open with no script. The height moves through
  #   `::details-content` with `interpolate-size: allow-keywords`.
  # - macOS and iOS: one native stack holds every section and the one open
  #   index. A click on a header is answered on the main thread at once; the
  #   height and chevron move in Core Animation's render server.
  # - Android, and any renderer without its own visit, draws the sections
  #   through `fallback_view` with their `expanded` flags set.
  #
  # ```
  # faq = UI::Accordion.new(group_name: "billing-faq", open_index: 0)
  # faq.add_section("What does it cost?") { |section| section.content << UI::Label.new("$12 a month.") }
  # faq.add_section("Can I cancel?") { |section| section.content << UI::Label.new("Any time.") }
  # faq.on_open_change = ->(index : Int32?) { Log.info { "open section: #{index}" } }
  # ```
  class Accordion < View
    # Raised when `open_index` names a section the accordion does not have.
    class SectionOutOfRangeError < ArgumentError
    end

    # The name every section shares: the web's `<details name>` and the
    # native group. Two accordions on one page need two names.
    property group_name : String

    # The sections, in order.
    getter list_of_sections : Array(DisclosureGroup) = [] of DisclosureGroup

    # The index of the open section, or nil when every section is closed. An
    # index given to `new` before its section is added reads nil until that
    # section arrives, and then opens it.
    def open_index : Int32?
      index = @open_index
      index if index && index < @list_of_sections.size
    end

    # Called with the new open index (nil when the person closes the open
    # section) after a click on a header. Native renderers call it from the
    # main thread; the web leaves it to the page's own script, which reads
    # the `toggle` event of each `<details>`.
    property on_open_change : Proc(Int32?, Nil)? = nil

    def initialize(@group_name : String = "ap-accordion", @open_index : Int32? = nil)
    end

    # Adds a section titled *title* and yields it so its content can be
    # filled. Returns the section.
    def add_section(title : String, & : DisclosureGroup ->) : DisclosureGroup
      section = add_section(DisclosureGroup.new(title))
      yield section
      section
    end

    # Adds *section* as the last section. Its `group_name` becomes the
    # accordion's, and its `expanded` flag follows `open_index`.
    def add_section(section : DisclosureGroup) : DisclosureGroup
      @list_of_sections << section
      sync_sections
      section
    end

    # Opens the section at *index* and closes the others; nil closes every
    # section.
    def open_index=(index : Int32?) : Int32?
      if index && !(0...@list_of_sections.size).includes?(index)
        raise SectionOutOfRangeError.new("open_index #{index} is outside the accordion's #{@list_of_sections.size} sections")
      end
      @open_index = index
      sync_sections
      index
    end

    # The open index after a click on the header of section *index*: that
    # section, or nil when it was already open. Native renderers and specs
    # use it so the rule lives in one place.
    def open_index_after_header_click(index : Int32) : Int32?
      index == open_index ? nil : index
    end

    # The sections stacked in a `UI::VStack`, for renderers with no visit of
    # their own.
    def fallback_view : View
      stack = VStack.new(spacing: 0.0, alignment: Alignment::Leading)
      @list_of_sections.each { |section| stack << section.as(View) }
      stack.id = id
      stack.adopt_effects_from(self)
      stack
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end

    private def sync_sections : Nil
      opening = @open_index
      @list_of_sections.each_with_index do |section, index|
        section.group_name = @group_name
        section.expanded = index == opening
      end
    end
  end
end
