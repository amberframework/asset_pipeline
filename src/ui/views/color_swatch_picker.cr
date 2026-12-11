# Single-selection picker over a named color palette.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "./picker"

module UI
  # A picker whose options are named colors. It keeps `UI::Picker`'s
  # selected-index callback, so `on_change` gets the chosen swatch's index;
  # the swatch names are the picker's options, which is what a platform
  # without a swatch look shows.
  #
  # ```
  # picker = UI::ColorSwatchPicker.new(
  #   list_of_color_swatches: [
  #     UI::ColorSwatch.new(color_name: "Brass", swatch_color: UI::Color.new(r: 0.78, g: 0.6, b: 0.25)),
  #     UI::ColorSwatch.new(color_name: "Blue", swatch_color: UI::Color.new(r: 0.29, g: 0.53, b: 0.85)),
  #   ],
  #   selected_index: 0,
  #   appearance: UI::ColorSwatchPickerStyle::BezelLamp,
  #   label: "Recording color",
  # ) { |index| save_color(index) }
  # ```
  #
  # Raises `UI::SurfaceCraftError` when the palette is empty.
  class ColorSwatchPicker < Picker
    getter list_of_color_swatches : Array(ColorSwatch)
    property appearance : ColorSwatchPickerStyle = ColorSwatchPickerStyle::SwatchButton
    # The ring around the chosen swatch.
    property selection_ring_color : SurfaceColor = ColorRole::TextPrimary

    def initialize(
      @list_of_color_swatches : Array(ColorSwatch),
      selected_index : Int32 = 0,
      @appearance : ColorSwatchPickerStyle = ColorSwatchPickerStyle::SwatchButton,
      label : String = "",
    )
      super(ColorSwatchPicker.names_of(@list_of_color_swatches), selected_index)
      self.label = label
    end

    def initialize(
      @list_of_color_swatches : Array(ColorSwatch),
      selected_index : Int32 = 0,
      @appearance : ColorSwatchPickerStyle = ColorSwatchPickerStyle::SwatchButton,
      label : String = "",
      &block : Int32 -> Nil
    )
      super(ColorSwatchPicker.names_of(@list_of_color_swatches), selected_index, &block)
      self.label = label
    end

    # Sets the palette; the picker's options become the new swatch names.
    def list_of_color_swatches=(list : Array(ColorSwatch)) : Array(ColorSwatch)
      @options = ColorSwatchPicker.names_of(list)
      @list_of_color_swatches = list
    end

    # :nodoc:
    def self.names_of(list_of_color_swatches : Array(ColorSwatch)) : Array(String)
      raise SurfaceCraftError.new("A color swatch picker needs at least one swatch") if list_of_color_swatches.empty?
      list_of_color_swatches.map(&.color_name)
    end

    # The chosen swatch, or nil when the selected index is outside the palette.
    def selected_swatch : ColorSwatch?
      return nil if selected_index < 0
      list_of_color_swatches[selected_index]?
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self.as(Picker))
    end
  end
end
