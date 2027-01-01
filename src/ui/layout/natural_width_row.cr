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
      abstract def place_child(index : UInt32, placement : NaturalWidthRow::Placement) : Nil
    end

    # The rule of one row:
    #
    # - every child keeps the width of its own content;
    # - in a row that is too narrow, the first child gives way first;
    # - an empty view stands last and takes the spare width, unless the row is
    #   empty or a `UI::Spacer` takes it;
    # - the last child has no space before that empty view, and every other
    #   child has the row's own spacing after it.
    struct NaturalWidthRow
      # The last child's resistance to being narrower than its content. 999
      # still gives way in a row that is too narrow. Each child before it has
      # one less, so the row alone decides who gives way: among equal children
      # UIKit takes the widths nearest to the ones they had before a change.
      HIGHEST_RESISTANCE = 999_u16

      # How strongly a row inside another such row pulls itself to the width of
      # its children: one more than the 950 of UIKit's own constraint, which
      # makes a row wider than its children.
      PULL = 951_u16

      # The leading children share this one in a row of more than 48, and every
      # hosted view deeper below the row has at least this one. Each of them
      # resists more than a row pulls, so the pull cuts none of them.
      LOWEST_RESISTANCE = PULL + 1

      # What one child gets.
      record Placement, resistance : UInt16, space_after : Float64

      getter child_count : UInt32
      getter spacing : Float64
      getter? has_a_spacer : Bool

      def initialize(@child_count : UInt32, @spacing : Float64, @has_a_spacer : Bool)
      end

      # The rule for *row*, or nil for a row that does not ask for it.
      def self.of(row : UI::HStack) : NaturalWidthRow?
        return unless row.natural_widths? && !row.fill_equally?
        new(row.children.size.to_u32, row.spacing, row.children.any?(UI::Spacer))
      end

      # Whether an empty view stands after the last child.
      def has_trailing_space? : Bool
        child_count > 0 && !has_a_spacer?
      end

      # What each child gets, from the leading edge.
      def list_of_placements : Array(Placement)
        Array.new(child_count) do |index|
          stands_before_the_space = has_trailing_space? && index + 1 == child_count
          Placement.new(resistance_of(index.to_u32), stands_before_the_space ? 0.0 : spacing)
        end
      end

      # The resistance of the child at *index*: one more than the child before
      # it, and never below the lowest.
      private def resistance_of(index : UInt32) : UInt16
        children_behind = child_count - 1 - index
        steps_down = Math.min(children_behind, (HIGHEST_RESISTANCE - LOWEST_RESISTANCE).to_u32)
        HIGHEST_RESISTANCE - steps_down
      end

      # Places every child of *stack*. Doing it twice changes nothing.
      def arrange(stack : NaturalWidthStack) : Nil
        stack.trailing_space = has_trailing_space?
        list_of_placements.each_with_index { |placement, index| stack.place_child(index.to_u32, placement) }
      end
    end
  end
end
