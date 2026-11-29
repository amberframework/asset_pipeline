# `UI::ActionOutcome`: what an action's work produced, handed back to the
# main thread. See `UI::Action`.

module UI
  # The result of `UI::Action#perform`. The control that ran the action
  # shows it at once (the native facade draws success and error), then the
  # control's `on_outcome` runs on the main thread.
  abstract struct ActionOutcome
    # The value `apsk_action_finish` takes (`APSKActionOutcomeKind` in
    # Facades/ActionPhase.swift).
    abstract def native_kind : Int32

    # The short text the control shows or announces, if any.
    abstract def message : String?

    # The work finished. The control shows its success look (a check mark in
    # place of the label) for a moment, then returns to idle; *message*, when
    # given, is announced to assistive technology.
    struct Success < ActionOutcome
      getter message : String?

      def initialize(@message : String? = nil)
      end

      def native_kind : Int32
        0
      end
    end

    # The work failed. The control shows *message* under itself, announces
    # it, and takes taps again.
    struct Failure < ActionOutcome
      getter message : String

      def initialize(@message : String)
      end

      def native_kind : Int32
        1
      end
    end

    # The work changed app state. The control returns to idle and *apply*
    # runs on the main thread to patch what the screen shows (a reactive
    # setter such as `UI::Label#text=`), keeping within the 8 ms budget of
    # the interaction contract.
    struct Changed < ActionOutcome
      getter apply : Proc(Nil)

      def initialize(&@apply : -> Nil)
      end

      def message : String?
        nil
      end

      def native_kind : Int32
        2
      end
    end
  end
end
