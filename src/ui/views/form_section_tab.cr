# The folder tab and panel a `UI::Form` section with a `tab_shape` draws as
# on native platforms, built from plain stacks, labels and images.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "./form"
require "./hstack"
require "./vstack"
require "./label"
require "./image"
require "./divider"

module UI
  class Form < View
    # The tab of a section with a `tab_shape`: an `HStack` of the tab icon
    # and the header, which the AppKit renderer cuts to the tab's silhouette.
    # The form builds it (`#tabbed_sections_view`); it is not for app code.
    class SectionTab < HStack
      getter tab_shape : TabShape

      def initialize(@tab_shape : TabShape)
        super(SPACING_PT, Alignment::Center)
      end

      SPACING_PT = 7.0
    end

    # Points between two tabbed sections.
    TABBED_SECTION_SPACING_PT = 16.0
    # Padding inside a tabbed section's panel.
    PANEL_PADDING_PT = 8.0
    # Corner radius of a tabbed section's panel and tab.
    PANEL_CORNER_RADIUS_PT = 8.0
    TAB_CORNER_RADIUS_PT   = 7.0
    # The tab's text size; native forms draw section headers at 12 pt.
    TAB_FONT_SIZE_PT = 12.0
    # Extra trailing padding an `Angled` tab keeps clear of its slanted edge.
    ANGLED_TAB_TRAILING_PADDING_PT = 24.0
    TAB_PADDING_PT                 = 13.0

    # The sections as plain views, for a native renderer to mount when the
    # form has a tabbed section (`#has_tabbed_sections?`): one column per
    # section holding its tab, its panel of rows, and its footer. A section
    # without a `tab_shape` keeps a plain header over a panel with no
    # surface. The column takes the form's padding, background, frame
    # limits, visibility and accessibility names. Built on first use and kept: the renderer mounts this
    # column, and a screen update patches it against the next form's.
    def tabbed_sections_view : VStack
      @tabbed_sections_view ||= build_tabbed_sections_view
    end

    @[RuntimeState]
    @tabbed_sections_view : VStack? = nil

    private def build_tabbed_sections_view : VStack
      column = VStack.new(TABBED_SECTION_SPACING_PT, Alignment::Leading)
      column.fill_horizontal = true
      # The form's own frame and name carry over to the column it mounts as.
      column.padding = padding
      column.background = background
      column.accessibility_identifier = accessibility_identifier
      column.accessibility_label = accessibility_label
      column.test_id = test_id
      column.hidden = hidden
      column.minimum_width = minimum_width
      column.maximum_width = maximum_width
      column.minimum_height = minimum_height
      column.maximum_height = maximum_height
      sections.each { |section| column << tabbed_section_view(section) }
      column
    end

    private def tabbed_section_view(section : FormSection) : VStack
      section_column = VStack.new(0.0, Alignment::Leading)
      section_column.fill_horizontal = true
      tab_shape = section.tab_shape
      header = section.header

      panel = VStack.new(0.0, Alignment::Leading)
      panel.fill_horizontal = true
      panel.padding = EdgeInsets.new(top: PANEL_PADDING_PT, leading: PANEL_PADDING_PT, bottom: PANEL_PADDING_PT, trailing: PANEL_PADDING_PT)
      panel.corner_radius = PANEL_CORNER_RADIUS_PT
      if tab_shape
        panel.surface_style = section.panel_style
        panel.accessibility_label = header if header
      end

      if header
        if tab_shape
          tab = section_tab(section, tab_shape, header)
          if tab_shape.flush?
            panel << tab
          else
            section_column << tab
          end
        else
          section_column << plain_header(header)
        end
      end

      section.fields.each_with_index do |field, index|
        panel << Divider.new if index > 0
        panel << section_row(field)
      end
      section_column << panel

      if footer = section.footer
        footer_label = Label.new(footer)
        footer_label.font = Font.new(size: 11.0)
        footer_label.text_color_role = LabelRole::Secondary
        footer_label.padding = EdgeInsets.new(top: 4.0, leading: PANEL_PADDING_PT)
        section_column << footer_label
      end
      section_column
    end

    private def section_tab(section : FormSection, tab_shape : TabShape, header : String) : SectionTab
      tab = SectionTab.new(tab_shape)
      if icon = section.tab_icon
        image = Image.new(icon)
        image.accessibility_hidden = true
        tab << image
      end
      title = Label.new(header)
      title.font = Font.new(size: TAB_FONT_SIZE_PT, weight: :semibold)
      tab << title
      tab.accessibility_role = :header
      if tab_shape.flush?
        tab.padding = EdgeInsets.new(top: 6.0, bottom: 6.0)
        tab.fill_horizontal = true
      else
        trailing = tab_shape.angled? ? ANGLED_TAB_TRAILING_PADDING_PT : TAB_PADDING_PT
        tab.padding = EdgeInsets.new(top: 7.0, leading: TAB_PADDING_PT, bottom: 7.0, trailing: trailing)
        tab.corner_radius = TAB_CORNER_RADIUS_PT
        tab.surface_style = section.tab_style
      end
      tab
    end

    private def plain_header(header : String) : Label
      label = Label.new(header)
      label.font = Font.new(size: TAB_FONT_SIZE_PT, weight: :semibold)
      label.text_color_role = LabelRole::Secondary
      label.padding = EdgeInsets.new(bottom: 4.0, leading: PANEL_PADDING_PT)
      label.accessibility_role = :header
      label
    end

    private def section_row(field : Field) : HStack
      row = HStack.new(12.0, Alignment::Center)
      row.fill_horizontal = true
      row.padding = EdgeInsets.new(top: 8.0, bottom: 8.0)
      unless field.label.empty?
        row << Label.new(field.label)
      end
      if content = field.content
        row << content
      end
      row
    end
  end
end
