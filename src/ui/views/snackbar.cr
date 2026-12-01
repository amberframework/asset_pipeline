# Transient toast / snackbar notification anchored to the bottom of the screen.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # Snackbar: a short message (a toast) at the bottom of the screen, with an
  # optional action and a close button.
  #
  # Timing (design guide, section 4; Seth's catalog review, 2026-11-29):
  #
  # - it comes in on `spring-snappy` (opacity and an 8-point rise);
  # - it leaves on `ease-in` over `duration-fast` (150 ms), whether the
  #   person closes it, takes its action, or its time runs out;
  # - it closes itself after `dismiss_after` (4 s by default; nil keeps it
  #   until the person closes it), and the countdown pauses while the
  #   pointer rests on it or the keyboard focus is inside it;
  # - under Reduce Motion both moves become a 100 ms cross-fade.
  #
  # The close button is an X with a 44-point hit area, labeled
  # `close_button_label` for assistive technology.
  #
  # ```
  # toast = UI::Snackbar.new("Invoice sent", action_label: "Undo")
  # toast.is_presented = true
  # toast.on_action = -> { undo_send }
  # toast.on_close = -> { Log.info { "toast closed" } }
  # ```
  class Snackbar < View
    property message : String
    property action_label : String? = nil
    property is_presented : Bool = false
    property on_action : Proc(Nil)? = nil
    property on_dismiss : Proc(Nil)? = nil

    # How long the toast stays before it closes itself; nil keeps it until
    # the person closes it.
    property dismiss_after : Time::Span? = 4.seconds

    # Whether the toast shows its X button. A toast that never closes itself
    # (`dismiss_after` nil) should keep it.
    property? has_close_button : Bool = true

    # The close button's accessible name.
    property close_button_label : String = "Close"

    # Whether the countdown pauses while the pointer rests on the toast or
    # the keyboard focus is inside it.
    property? pauses_on_hover : Bool = true

    # Called after the person closes the toast with its X button, once its
    # exit motion has finished. `on_dismiss` is called for every way the
    # toast leaves (close, action, timeout).
    property on_close : Proc(Nil)? = nil

    def initialize(@message : String, @action_label : String? = nil)
    end

    # The countdown in seconds (0 when the toast stays until closed). Kept
    # for apps written against the earlier Float64 property.
    def duration : Float64
      if span = dismiss_after
        span.total_seconds
      else
        0.0
      end
    end

    # Sets the countdown in seconds; 0 or less keeps the toast until closed.
    def duration=(seconds : Float64) : Float64
      @dismiss_after = seconds > 0 ? seconds.seconds : nil
      seconds
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end

  # Presentation state for a Snackbar (is_presenting flag + the underlying view).
  class SnackbarPresenter
    property snackbar : Snackbar
    property is_presenting : Bool = false

    def initialize(@snackbar : Snackbar)
    end

    def show
      @is_presenting = true
      @snackbar.is_presented = true
    end

    def dismiss
      @is_presenting = false
      @snackbar.is_presented = false
      @snackbar.on_dismiss.try(&.call)
    end
  end
end
