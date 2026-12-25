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
      assert_raises(ArgumentError) { Alignment.offset(changes) }
    end
  end

  def test_trim_limit
    [-1, 1].each do |direction|
      assert_equal direction * 30, Alignment.offset([direction * 30] * 5)
      assert_raises(ArgumentError) { Alignment.offset([direction * 31] * 5) }
    end
  end

  def test_transition
    assert_equal 2, Alignment.transition(%w[a a c d])
    [[], ["a"], ["a"] * 4].each do |frames|
      assert_raises(ArgumentError) { Alignment.transition(frames) }
    end
  end
end
