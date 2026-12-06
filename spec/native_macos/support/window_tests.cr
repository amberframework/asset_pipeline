# Whether a spec run may put windows on screen or send input to the
# frontmost app. Either interrupts whoever is using the Mac, so a native spec
# that opens a window, launches an app that does, or posts synthetic key
# events runs only where AP_WINDOW_TESTS=1 allows it, on a test Mac, and
# reports pending anywhere else.
module WindowTests
  # Why such an example is pending.
  PENDING_REASON = "it opens windows or sends input to the frontmost app; set AP_WINDOW_TESTS=1 on a test Mac to run it"

  # True when *setting* (AP_WINDOW_TESTS) is "1".
  def self.may_open?(setting : String? = ENV["AP_WINDOW_TESTS"]?) : Bool
    setting == "1"
  end
end
