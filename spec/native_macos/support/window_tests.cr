# Whether a spec run may put windows on screen. A window on screen
# interrupts whoever is using the Mac, so a native spec that opens one (or
# launches an app that does) runs only where AP_WINDOW_TESTS=1 says windows
# may open, on a test Mac, and reports pending anywhere else.
module WindowTests
  # Why a window-opening example is pending.
  PENDING_REASON = "it opens a window; set AP_WINDOW_TESTS=1 on a test Mac to run it"

  # True when *setting* (AP_WINDOW_TESTS) is "1".
  def self.may_open?(setting : String? = ENV["AP_WINDOW_TESTS"]?) : Bool
    setting == "1"
  end
end
