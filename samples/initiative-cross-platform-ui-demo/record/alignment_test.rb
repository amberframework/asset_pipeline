require "minitest/autorun"
require_relative "alignment"

class AlignmentTest < Minitest::Test
  def test_offsets
    assert_equal 0, Alignment.offset([0] * 5)
    assert_equal 20, Alignment.offset([12, 28, 18, 18, 23])
    assert_equal(-20, Alignment.offset([-12, -28, -18, -18, -23]))
  end

  def test_missing_and_unstable
    assert_equal 9, Alignment.offset([0, 18, 9, 9, 9])
    [[], [0] * 4, [0] * 6, [0, 19, 9, 9, 9]].each do |changes|
      error = assert_raises(ArgumentError) { Alignment.offset(changes) }
      expected = changes.size == 5 ? "Cannot align with one trim: #{changes}" : "Expected five changes"
      assert_equal expected, error.message
    end
  end

  def test_trim_limit
    [-1, 1].each do |direction|
      assert_equal direction * 30, Alignment.offset([direction * 30] * 5)
      changes = [direction * 31] * 5
      error = assert_raises(ArgumentError) { Alignment.offset(changes) }
      assert_equal "Cannot align with one trim: #{changes}", error.message
    end
  end

  def test_transition
    assert_equal 2, Alignment.transition(%w[a a c d])
    [[], ["a"], ["a"] * 4].each do |frames|
      error = assert_raises(ArgumentError) { Alignment.transition(frames) }
      assert_equal "Missing picture change", error.message
    end
  end
end
