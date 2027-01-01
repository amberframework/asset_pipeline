require "../../spec_helper"
require "../../../../src/ui"

# The rule behind `UI::HStack#natural_widths` (`UI::Layout::NaturalWidthRow`),
# walked in memory: a model of the native stack goes through every change of a
# small row the way `UI::MountedScreen` makes it, and must end as a freshly
# mounted row of the same children. The iPhone's own stack is checked in
# samples/initiative-cross-platform-ui-demo/ios/UnitTests/CascadeRowTests.swift.

private alias Rule = UI::Layout::NaturalWidthRow

# One child of the row: a button, which a new *version* mounts again, or the
# spacer.
private record Child, name : Char, version : Int32 = 0 do
  def view : UI::View
    name == 'S' ? UI::Spacer.new : UI::Button.new(name.to_s)
  end
end

private def row_of(list_of_children : Array(Child), natural : Bool = true) : UI::HStack
  row = UI::HStack.new(spacing: 12.0)
  row.natural_widths = natural
  list_of_children.each { |child| row << child.view }
  row
end

module NaturalWidthRowSpec
  # Ways to get the rule wrong; the walk must see each one.
  enum Fault
    None
    NeverAppliedAgain
    NewChildSkipped
    OldGapKept
    SpaceInAnEmptyRow
    SpacerOverlooked
    EqualResistance
  end
end

private alias Fault = NaturalWidthRowSpec::Fault

# What a `UIStackView` holds: its views with the settings each one was given
# last. UIKit gives a view that enters the stack a resistance of 750 and the
# row's own spacing.
private class ModelStack
  include UI::Layout::NaturalWidthStack

  UIKIT = Rule::Placement.new(750_u16, 12.0)

  getter list_of_children = [] of Child
  getter? trailing_space : Bool = false
  @placements = {} of Child => Rule::Placement
  @is_mounted = false

  def initialize(list_of_children : Array(Child), @natural : Bool = true, @fault : Fault = Fault::None)
    list_of_children.each { |child| insert(@list_of_children.size, child) }
    settle
    @is_mounted = true
  end

  # Changes the children as `MountedScreen#arrange_children` does.
  def change_to(list_of_children : Array(Child)) : self
    (@list_of_children - list_of_children).each { |child| remove(child) }
    list_of_children.each_with_index do |child, index|
      next if @list_of_children[index]? == child
      remove(child) if @list_of_children.includes?(child)
      insert(index, child)
    end
    settle
    self
  end

  def trailing_space=(present : Bool)
    present ||= @fault.space_in_an_empty_row? && @is_mounted && trailing_space?
    present ||= @fault.spacer_overlooked? && @is_mounted && !list_of_children.empty?
    @trailing_space = present
  end

  def place_child(index : UInt32, placement : Rule::Placement) : Nil
    child = @list_of_children[index]
    return if @fault.new_child_skipped? && @is_mounted && @placements[child] == UIKIT
    if @fault.old_gap_kept? && @placements[child].space_after.zero?
      placement = placement.copy_with(space_after: 0.0)
    end
    placement = placement.copy_with(resistance: 999_u16) if @fault.equal_resistance?
    @placements[child] = placement
  end

  def placements : Array(Rule::Placement)
    list_of_children.map { |child| @placements[child] }
  end

  def looks_like?(other : ModelStack) : Bool
    list_of_children == other.list_of_children && placements == other.placements && trailing_space? == other.trailing_space?
  end

  private def insert(index : Int32, child : Child) : Nil
    @list_of_children.insert(index, child)
    @placements[child] = UIKIT
  end

  private def remove(child : Child) : Nil
    @list_of_children.delete(child)
    @placements.delete(child)
  end

  private def settle : Nil
    return if @fault.never_applied_again? && @is_mounted
    if rule = Rule.of(row_of(list_of_children, @natural))
      rule.arrange(self)
    end
  end
end

private NAMES = ['A', 'B', 'C', 'S']

# Every row one change away: append or insert a child anywhere, remove one,
# replace one, move one.
private def rows_after_one_change(row : Array(Child)) : Array(Array(Child))
  rows = [] of Array(Child)
  (NAMES - row.map(&.name)).each do |name|
    (0..row.size).each { |index| rows << row.dup.insert(index, Child.new(name)) }
  end
  row.each_with_index do |child, index|
    without = row.dup.tap(&.delete_at(index))
    rows << without
    rows << row.dup.tap { |changed| changed[index] = child.copy_with(version: child.version + 1) } unless child.name == 'S'
    row.each_index { |target| rows << without.dup.insert(target, child) unless target == index }
  end
  rows
end

# Walks every sequence of up to *steps* changes and gives each row's stack to
# the block.
private def walk(row : Array(Child), steps : Int32, history : Array(Array(Child)), &block : Array(Array(Child)) ->) : Nil
  history.push(row)
  block.call(history)
  if steps > 0
    rows_after_one_change(row).each { |changed| walk(changed, steps - 1, history, &block) }
  end
  history.pop
end

# How many sequences of changes were walked, and how many ended in a row that
# differs from a fresh one.
private def count_differences(steps : Int32, natural : Bool = true, fault : Fault = Fault::None) : {Int32, Int32}
  cases = 0
  differences = 0
  starts = (0..NAMES.size).flat_map { |size| NAMES.map { |name| Child.new(name) }.permutations(size) }
  starts.each do |start|
    walk(start, steps, [] of Array(Child)) do |history|
      cases += 1
      stack = ModelStack.new(history.first, natural, fault)
      history.skip(1).each { |row| stack.change_to(row) }
      differences += 1 unless stack.looks_like?(ModelStack.new(history.last, natural))
    end
  end
  {cases, differences}
end

describe UI::Layout::NaturalWidthRow do
  describe ".of" do
    it "is nil for a row that does not ask, and for equal widths" do
      Rule.of(UI::HStack.new).should be_nil
      equal = UI::HStack.new
      equal.natural_widths = true
      equal.fill_equally = true
      Rule.of(equal).should be_nil
    end

    it "takes its values from the row" do
      Rule.of(row_of([Child.new('A'), Child.new('S')])).should eq(Rule.new(2, 12.0, true))
      Rule.of(row_of([] of Child)).should eq(Rule.new(0, 12.0, false))
    end
  end

  describe "#has_trailing_space?" do
    it "leaves the spare width after the last child, unless a spacer takes it" do
      Rule.new(0, 12.0, false).has_trailing_space?.should be_false
      Rule.new(1, 12.0, false).has_trailing_space?.should be_true
      Rule.new(3, 12.0, false).has_trailing_space?.should be_true
      Rule.new(1, 12.0, true).has_trailing_space?.should be_false
      Rule.new(3, 12.0, true).has_trailing_space?.should be_false
    end
  end

  describe "#list_of_placements" do
    it "has nothing to place in an empty row" do
      Rule.new(0, 12.0, false).list_of_placements.should be_empty
    end

    it "keeps every child whole and closes the space after the last one only" do
      Rule.new(1, 12.0, false).list_of_placements.should eq([Rule::Placement.new(999, 0.0)])
      Rule.new(3, 12.0, false).list_of_placements.should eq([
        Rule::Placement.new(997, 12.0), Rule::Placement.new(998, 12.0), Rule::Placement.new(999, 0.0),
      ])
    end

    {0, 1, 2, 3, 47, 48, 49, 50, 1000}.each do |child_count|
      it "lets the first of #{child_count} children give way first, between 952 and 999" do
        resistances = Rule.new(child_count.to_u32, 12.0, false).list_of_placements.map(&.resistance)
        list_of_expected = (0...child_count).map { |index| {1000 - child_count + index, 952}.max }
        resistances.should eq(list_of_expected)
      end
    end

    it "keeps every child stronger than the row's pull, and the pull stronger than UIKit's 950" do
      Rule::PULL.should eq(951)
      {1, 47, 48, 49, 1000}.each do |child_count|
        Rule.new(child_count.to_u32, 12.0, false).list_of_placements.min_of(&.resistance).should be > Rule::PULL
      end
    end

    it "reaches 952 with 48 children, and shares it among the leading ones of a longer row" do
      {47 => 0, 48 => 1, 49 => 2, 50 => 3}.each do |child_count, at_the_lowest|
        resistances = Rule.new(child_count.to_u32, 12.0, false).list_of_placements.map(&.resistance)
        resistances.count(952).should eq(at_the_lowest)
        resistances.min.should eq(at_the_lowest.zero? ? 953 : 952)
        resistances.last.should eq(999)
        resistances.skip(at_the_lowest).each_cons_pair { |first, second| second.should eq(first + 1) }
      end
    end

    it "gives every child of a row with a spacer the row's own spacing" do
      Rule.new(2, 8.0, true).list_of_placements.should eq([Rule::Placement.new(998, 8.0), Rule::Placement.new(999, 8.0)])
    end
  end

  describe "#arrange" do
    it "makes a changed row look like a fresh one after every short sequence of changes" do
      cases = differences = 0
      seconds = Time.measure { cases, differences = count_differences(steps: 2) }.total_seconds
      puts "natural_widths walk: #{cases} sequences of up to 2 changes, #{differences} differences, #{seconds.round(2)} s"
      differences.should eq(0)
      cases.should be > 10_000
    end

    it "gives the same row whatever row it was before" do
      rows = (0..NAMES.size).flat_map { |size| NAMES.map { |name| Child.new(name) }.permutations(size) }
      rows += rows.map { |row| row.map { |child| child.name == 'B' ? child.copy_with(version: 1) : child } }
      cases = 0
      rows.each do |before|
        rows.each do |after|
          cases += 1
          ModelStack.new(before).change_to(after).looks_like?(ModelStack.new(after)).should be_true
        end
      end
      puts "natural_widths walk: #{cases} changes from any row to any other"
    end

    it "leaves a row that does not ask for it alone" do
      count_differences(steps: 1, natural: false)[1].should eq(0)
      stack = ModelStack.new([Child.new('A')], natural: false).change_to([Child.new('B'), Child.new('A')])
      stack.placements.should eq([ModelStack::UIKIT] * 2)
      stack.trailing_space?.should be_false
    end

    Fault.values.reject(&.none?).each do |fault|
      it "is caught when it is broken: #{fault.to_s.underscore.tr("_", " ")}" do
        count_differences(steps: 1, fault: fault)[1].should be > 0
      end
    end
  end
end
