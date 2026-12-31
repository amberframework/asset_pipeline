# How the views of a `UI::HStack#natural_widths` row stand in its native stack.
#
# The rule is a function from values to values: the number of children, the
# row's spacing and whether it holds a `UI::Spacer` give every child's
# resistance and the space after it. The UIKit renderer applies it at the first
# mount and again after every change of the children (`UI::MountedScreen`), so a
# changed row looks like a freshly mounted one.

module UI
  module Layout
    # The native stack a `NaturalWidthRow` places its children in.
    module NaturalWidthStack
      # Shows one empty view after the last child, or none.
      abstract def trailing_space=(present : Bool)

      # Gives the child at *index* its resistance and the space after it.
      abstract def place_child(index : Int32, placement : NaturalWidthRow::Placement) : Nil
    end

    # The rule of one row:
    #
    # - every child keeps the width of its own content;
    # - an empty view stands last and takes the spare width, unless the row is
    #   empty or a `UI::Spacer` takes it;
    # - the last child has no space before that empty view, and every other
    #   child has the row's own spacing after it.
    struct NaturalWidthRow
      # The resistance to being narrower than the content. At UIKit's 750 a
      # hosted SwiftUI button wraps its label in a row that still has room for
      # it. 999 keeps it whole, and still gives way in a row that is too narrow.
      CHILD_RESISTANCE = 999

      # What one child gets.
      record Placement, resistance : Int32, space_after : Float64

      getter child_count : Int32
      getter spacing : Float64
      getter? has_a_spacer : Bool

      def initialize(@child_count : Int32, @spacing : Float64, @has_a_spacer : Bool)
      end

      # The rule for *row*, or nil for a row that does not ask for it.
      def self.of(row : UI::HStack) : NaturalWidthRow?
        return unless row.natural_widths? && !row.fill_equally?
        new(row.children.size, row.spacing, row.children.any?(UI::Spacer))
      end

      # Whether an empty view stands after the last child.
      def has_trailing_space? : Bool
        child_count > 0 && !has_a_spacer?
      end

      # What the child at *index* gets.
      def placement(index : Int32) : Placement
        stands_before_the_space = has_trailing_space? && index == child_count - 1
        Placement.new(CHILD_RESISTANCE, stands_before_the_space ? 0.0 : spacing)
      end

      # Places every child of *stack*. Doing it twice changes nothing.
      def arrange(stack : NaturalWidthStack) : Nil
        stack.trailing_space = has_trailing_space?
        child_count.times { |index| stack.place_child(index, placement(index)) }
      end
    end
  end
end
