import unittest

from alignment import cut_offset, transition


class AlignmentTests(unittest.TestCase):
    def test_match_and_both_directions(self):
        self.assertEqual(cut_offset([0] * 5), 0)
        self.assertEqual(cut_offset([12, 28, 18, 18, 23]), 20)
        self.assertEqual(cut_offset([-12, -28, -18, -18, -23]), -20)

    def test_refuse_a_missing_beat_and_an_unstable_clock(self):
        self.assertEqual(cut_offset([0, 18, 9, 9, 9]), 9)
        for changes in ([], [0] * 4, [0] * 6, [0, 19, 9, 9, 9]):
            with self.assertRaises(ValueError):
                cut_offset(changes)

    def test_dont_cut_more_than_one_second(self):
        for direction in (-1, 1):
            self.assertEqual(cut_offset([direction * 30] * 5), direction * 30)
            with self.assertRaises(ValueError):
                cut_offset([direction * 31] * 5)

    def test_first_new_frame_and_missing_picture(self):
        self.assertEqual(transition([b'a', b'a', b'c', b'd']), 2)
        for frames in ([], [b'a'], [b'a'] * 4):
            with self.assertRaises(ValueError):
                transition(frames)


if __name__ == '__main__':
    unittest.main()
