# Reads one tap-latency probe run (`rows.txt`) and derives, per tap, the
# pressed-state commit, the action start, the first visible change and the
# final view, plus every main-thread stall over 16 ms with its cause and the
# garbage-collection pauses. For rows whose button runs an `action:` off the
# main thread, also the busy look after touch-up and the result after the
# work finished. For the toggle_failure row, after the failed work: when the
# switch's error mark reached the glass, and when its knob started back and
# settled. For effect rows (effect_row_registry.cr): the hover look after
# the pointer arrives, how long busy stays on screen, and how far each motion
# an effect starts is from the nearest motion token. Method: README.md
# beside this file.
#
# Library use:  TapLatencyAnalysis.new(out_dir, label).summary
# Standalone:   /usr/bin/ruby tap_latency_analysis.rb OUT_DIR [label]
require "json"
require_relative "frame_gate"

class TapLatencyAnalysis
  # Row kinds, shared with tap_latency_probe_helper.m and tap_latency_probe.cr.
  ITER_START = 1
  ITER_END = 2
  VSYNC = 3
  ERROR_MARK = 4
  HOVER_POSTED = 5
  HOVER_DISPATCHED = 6
  HOVER_PIXELS = 7
  EFFECT_STATE = 8
  EFFECT_MOTION = 9
  MOUSE_DOWN_POSTED = 10
  MOUSE_DOWN_DISPATCHED = 11
  MOUSE_UP_POSTED = 12
  MOUSE_UP_DISPATCHED = 13
  PRESS_PIXELS = 14
  BUSY_PIXELS = 15
  RESULT_PIXELS = 16
  FIRST_MOUNT_LAID_OUT = 17
  REVERT_FIRST = 18
  REVERT_CHANGE = 19
  ACTION_START = 20
  ACTION_END = 21
  RENDER_START = 22
  RENDER_END = 23
  WORK_START = 25
  WORK_END = 26
  BUILD_START = 27
  BUILD_END = 28
  # An effect row's drive: acted on the first row's added view (value 1) or
  # changed nothing (value 0); tap_latency_probe_app.cr.
  DRIVEN = 29
  GC_START = 30
  GC_END = 35
  # Before each cycle's first event: how long the click thread waited for the
  # main run loop to settle (microseconds; negative when it never settled).
  SETTLE = 40
  # The toggle_failure row: the knob's place (read 450 ms after mouse-up)
  # was read only after this tap's work had ended; the value is how long
  # after, in microseconds. Its place may already be the outcome's, so a
  # missing revert on that tap is a measurement fault. Recorded, not gated.
  REVERT_LATE_READ = 41
  # A mouse-down is in AppKit's event queue: the helper's main-queue block
  # returned from postEvent (mouse-downs only).
  MOUSE_DOWN_QUEUED = 47
  # The same for a mouse-up.
  MOUSE_UP_QUEUED = 48

  # A frame-held click (README "Frame-held clicks"): macOS's update cycle
  # held a click already in AppKit's queue until the next frame. All
  # must hold, with each limit set from the measured distributions:
  # - in AppKit's queue at most FRAME_HELD_QUEUED_MS after the post
  #   (measured: p99 0.21 ms over 6,900 clicks, held clicks at most 0.31);
  # - the main thread slept while the click waited: its passes from the
  #   queueing to the next vsync add up to at most FRAME_HELD_BUSY_MS
  #   (held clicks: at most 0.07 ms in the instrumented runs, 0.78 ms in lane
  #   runs, which time the post instead of the queueing; a main thread busy
  #   with the app's own work ran 1 to 15 ms), and the pass that dispatched
  #   it started after that vsync;
  # - a main-thread pass (the frame's update) started earlier in the click's
  #   frame, at most FRAME_HELD_UPDATE_MS after the frame's vsync and before
  #   the post (held clicks: 0.001 to 2.3 ms; the next values, 4.6 ms and
  #   later, came only with a busy main thread);
  #   That pass is AppKit's, not the app's: it runs at most
  #   FRAME_HELD_UPDATE_PASS_MS (held clicks: p95 0.22 ms, at most 2.0 ms),
  #   as does any pass still running at the frame's vsync, and no render,
  #   build, action, worker perform or collection of the app overlaps the
  #   stretch from that vsync to the dispatch (none did in 82 held clicks), so
  #   app work that makes AppKit hold the click keeps the whole wait;
  # - AppKit dispatched it at most FRAME_HELD_DISPATCH_MS after the first
  #   vsync after the queueing (held clicks: 0.53 to 0.98 ms), and that
  #   vsync is the frame's next one: no more than 1.5 refresh intervals after
  #   the frame's vsync, so a missed tick or a pause is never a frame hold.
  # The press gates then measure the click less the hold (Seth's pick C,
  # 2026-12-02): every millisecond outside AppKit's queue still counts.
  FRAME_HELD_QUEUED_MS = 1.0
  FRAME_HELD_BUSY_MS = 1.0
  FRAME_HELD_UPDATE_MS = 3.0
  FRAME_HELD_UPDATE_PASS_MS = 3.0
  FRAME_HELD_DISPATCH_MS = 1.5
  # The measures timed from the click post: for a frame-held click the press
  # gates take them less the hold.
  LIST_OF_KEYS_FROM_POST = %w[input_queue_ms press_pixels_from_post_ms press_pixels_glass_from_post_ms].freeze
  # The measures timed from the mouse-up post: for a frame-held mouse-up the
  # gates take them less its hold.
  LIST_OF_KEYS_FROM_UP_POST = %w[mouseup_queue_ms action_start_after_up_ms busy_after_up_ms first_change_after_up_ms
                                 final_view_after_up_ms view_change_after_up_ms view_on_glass_after_up_ms].freeze

  STALL_NS = 16_000_000
  FRAME_BUDGET_MS = 16.0
  # The interaction contract (PLAN.md section 2): busy shows about 100 ms
  # after touch-up (gate: 120), and the outcome within 50 ms of the work
  # finishing.
  BUSY_BUDGET_MS = 120.0
  RESULT_BUDGET_MS = 50.0
  # Phase 2 (patch instead of rebuild): the view after a tap is on glass
  # within 33 ms (two frames) of touch-up.
  VIEW_BUDGET_MS = 33.0
  # Stalls are counted from this long before the first click: the passes
  # before it are the probe's start-up (window, first layout), which the
  # mount gates of phase 3 measure, not a tap.
  STALL_WINDOW_LEAD_NS = 100_000_000
  # A long pass is a process pause when, inside it, the display link's ticks
  # stopped for more than PAUSE_MIN_FRAMES refresh intervals, the rest of the
  # pass (when the ticks ran) is at most STALL_NS, and the app did under
  # PAUSE_APP_WORK_NS of its own work in it.
  PAUSE_MIN_FRAMES = 2
  PAUSE_APP_WORK_NS = 1_000_000
  # APSKEffectState raw values (SwiftKit Effects/APSKEffect.swift).
  STATE_PRESSED = 2
  STATE_BUSY = 6
  STATE_REVERT = 9
  # The generated web tokens: the motion durations an effect's motion must
  # match, read from the one generated file so no number is repeated here.
  WEB_TOKENS_PATH = File.expand_path("../../../src/ui/design_tokens/dist/web_tokens.css", __dir__)
  MOTION_TOKEN_PATTERN = /--ap-motion-(?:duration-[a-z-]+|spring-[a-z]+-duration):\s*(\d+(?:\.\d+)?)ms;/

  # The motion durations in ms (durations, the Reduce Motion cross-fade and
  # each spring's settle time), from the light-theme block only.
  def self.motion_token_ms(path = WEB_TOKENS_PATH)
    root_block = File.read(path, encoding: "UTF-8").split("@media").first.to_s
    root_block.scan(MOTION_TOKEN_PATTERN).map { |match| match.first.to_f }.uniq.sort
  end

  attr_reader :out_dir, :label

  def initialize(out_dir, label = File.basename(out_dir))
    @out_dir = out_dir
    @label = label
    rows = File.readlines(File.join(out_dir, "rows.txt")).map { |line| line.split.map(&:to_i) }
    # A row the probe reserved but had not finished writing when it dumped
    # carries t = 0; it is not a measurement.
    rows.reject! { |_kind, time, _value| time.to_i <= 0 }
    rows.sort_by! { |row| row[1] }
    @times_by_kind = Hash.new { |hash, kind| hash[kind] = [] }
    rows.each { |kind, time, _value| @times_by_kind[kind] << time }
    # The effect marks carry a value (the state, or the motion's length).
    @effect_states = rows.select { |kind, _, _| kind == EFFECT_STATE }.map { |_, time, value| [time, value] }
    @effect_motion_ms = rows.select { |kind, _, _| kind == EFFECT_MOTION }.map { |_, _, value| (value / 1000.0).round(2) }
    @driven_taps = rows.count { |kind, _, value| kind == DRIVEN && value == 1 }
    @settle_marks = rows.select { |kind, _, _| kind == SETTLE }.map { |_, time, value| [time, value] }.sort
    @revert_late_reads = rows.select { |kind, _, _| kind == REVERT_LATE_READ }.map { |_, time, value| [time, value] }.sort
    # A press mark's value is negative when a switch's knob read saw it.
    @press_seen_by_knob = rows.select { |kind, _, value| kind == PRESS_PIXELS && value < 0 }.map { |_, time, _| time }.to_h { |time| [time, true] }
  end

  def summary
    @summary ||= build_summary
  end

  def list_of_taps
    @list_of_taps ||= build_taps
  end

  # Main-thread stalls: passes over 16 ms in which the app's main thread ran
  # while the rest of the process kept going.
  def list_of_stalls
    @list_of_stalls ||= list_of_long_passes.reject { |pass| pass["process_pause"] }
  end

  # Process pauses: passes over 16 ms in which the display link's own thread
  # stopped too and the app did no work of its own (see build_long_passes).
  def list_of_process_pauses
    @list_of_process_pauses ||= list_of_long_passes.select { |pass| pass["process_pause"] }
  end

  # When each process pause started (its pass's ITER_START, in nanoseconds):
  # effect_frame_cost.rb leaves these passes out of its work stretches.
  def list_of_process_pause_starts_ns
    list_of_process_pauses.map { |pause| pause["start_ns"] }
  end

  # Nanoseconds of process pauses inside [from, to].
  def pause_overlap_ns(from, to)
    list_of_process_pauses.sum { |pause| [[pause["finish_ns"], to].min - [pause["start_ns"], from].max, 0].max }
  end

  def list_of_long_passes
    @list_of_long_passes ||= build_long_passes
  end

  def write_files
    File.write(File.join(out_dir, "summary.json"), JSON.pretty_generate(summary))
    File.write(File.join(out_dir, "taps.json"), JSON.pretty_generate(list_of_taps))
    File.write(File.join(out_dir, "stalls.json"), JSON.pretty_generate(list_of_long_passes))
  end

  def self.ms(ns)
    (ns / 1e6).round(2)
  end

  # p50 / p95 / max with the nearest-rank method.
  def self.stat(values)
    values = values.compact.sort
    return {} if values.empty?
    rank = ->(fraction) { values[[(values.size * fraction).ceil - 1, 0].max] }
    { "n" => values.size, "p50" => rank.(0.5), "p95" => rank.(0.95), "max" => values.last }
  end

  def self.mean(values)
    values = values.compact
    return 0.0 if values.empty?
    (values.sum / values.size).round(3)
  end

  private

  def times(kind)
    @times_by_kind[kind]
  end

  def first_after(kind, time)
    times(kind).bsearch { |candidate| candidate >= time }
  end

  def ms(ns)
    self.class.ms(ns)
  end

  # Pairs each start mark with the first end mark at or after it, so one
  # missing mark cannot shift every later pair.
  def spans(start_kind, end_kind)
    times(start_kind).map do |start|
      finish = first_after(end_kind, start)
      [start, finish] if finish
    end.compact
  end

  def last_at_or_before(kind, time)
    list = times(kind)
    index = list.bsearch_index { |candidate| candidate > time }
    return list.last if index.nil?
    index.zero? ? nil : list[index - 1]
  end

  # The main run loop's passes, [start, end], in time order.
  def main_passes
    @main_passes ||= spans(ITER_START, ITER_END)
  end

  # How long the main thread spent in passes inside [from, to], ns.
  def main_busy_ns(from, to)
    first = main_passes.bsearch_index { |_, finish| finish > from } or return 0
    main_passes[first..-1].take_while { |start, _| start < to }
                          .sum { |start, finish| [[finish, to].min - [start, from].max, 0].max }
  end

  def vsync_interval_ns
    return @vsync_interval_ns if defined?(@vsync_interval_ns)
    @vsync_interval_ns = FrameGate.refresh_interval_ns(times(VSYNC))
  end

  # Whether any render, build, action, worker perform or collection of the
  # app overlaps
  # [from, to].
  def app_work_overlaps?(from, to)
    @builds ||= spans(BUILD_START, BUILD_END)
    [renders, @builds, actions, works, collections].any? do |list|
      list.any? { |start, finish| start < to && finish > from }
    end
  end

  # A frame-held click's hold in AppKit's queue (dispatch less queueing), in
  # ns; nil when the click does not meet every condition of the rule above
  # FRAME_HELD_QUEUED_MS.
  def frame_hold_ns(posted, queued, dispatched)
    return nil unless queued && queued >= posted && queued - posted <= FRAME_HELD_QUEUED_MS * 1e6
    next_vsync = times(VSYNC).bsearch { |tick| tick > queued } or return nil
    after_vsync = dispatched - next_vsync
    return nil unless after_vsync >= 0 && after_vsync <= FRAME_HELD_DISPATCH_MS * 1e6
    frame_vsync = last_at_or_before(VSYNC, posted) or return nil
    interval = vsync_interval_ns or return nil
    return nil if next_vsync - frame_vsync > 1.5 * interval
    update = first_after(ITER_START, frame_vsync)
    return nil unless update && update < posted && update - frame_vsync <= FRAME_HELD_UPDATE_MS * 1e6
    update_end = first_after(ITER_END, update)
    return nil unless update_end && update_end - update <= FRAME_HELD_UPDATE_PASS_MS * 1e6
    # App work anywhere from the frame's vsync to the dispatch, or a pass
    # running at that vsync longer than an update pass may, made the frame's
    # update the app's.
    return nil if app_work_overlaps?(frame_vsync, dispatched)
    straddling = last_at_or_before(ITER_START, frame_vsync)
    straddling_end = straddling && (first_after(ITER_END, straddling) || Float::INFINITY)
    return nil if straddling_end && straddling_end > frame_vsync && straddling_end - straddling > FRAME_HELD_UPDATE_PASS_MS * 1e6
    dispatch_pass = last_at_or_before(ITER_START, dispatched)
    return nil unless dispatch_pass && dispatch_pass >= next_vsync
    return nil if main_busy_ns(queued, next_vsync) > FRAME_HELD_BUSY_MS * 1e6
    dispatched - queued
  end

  # The value the press gates take: a frame-held click's measures from the
  # post less its hold, every other value as measured.
  def gated_value(tap, key)
    value = tap[key]
    return value unless value
    return (value - tap["frame_hold_ms"]).round(2) if tap["frame_held"] && LIST_OF_KEYS_FROM_POST.include?(key)
    return (value - tap["mouseup_frame_hold_ms"]).round(2) if tap["mouseup_frame_held"] && LIST_OF_KEYS_FROM_UP_POST.include?(key)
    value
  end

  def collections
    @collections ||= times(GC_START).map do |start|
      finish = first_after(GC_END, start)
      [start, finish] if finish
    end.compact
  end

  def renders
    @renders ||= spans(RENDER_START, RENDER_END)
  end

  def actions
    @actions ||= spans(ACTION_START, ACTION_END)
  end

  # The first mount: the first render's start to the end of the window's
  # first layout and draw; 0.0 when the probe did not mark it.
  def first_mount_ms
    start = renders.first&.first
    laid_out = times(FIRST_MOUNT_LAID_OUT).first
    return 0.0 unless start && laid_out
    ms(laid_out - start)
  end

  # Each tap's render start to the end of the main-thread pass after it.
  def render_to_commit_durations
    tap_renders.map do |start, finish|
      commit = first_after(ITER_END, finish)
      commit && ms(commit - start)
    end.compact
  end

  # The renders after the first click: each tap's change.
  def tap_renders
    first_click = times(MOUSE_DOWN_POSTED).first
    return [] unless first_click
    renders.select { |start, _| start >= first_click }
  end

  # An `action:` runs on a worker thread: its perform is the work span.
  def works
    @works ||= spans(WORK_START, WORK_END)
  end

  # What answers a tap: the main-thread handler, or for action rows (no
  # handler marks) the worker's perform.
  def tap_handlers
    @tap_handlers ||= actions.empty? ? works : actions
  end

  # Each click is a mouse-down and a mouse-up. AppKit dispatches events in the
  # order they were posted, so the k-th dispatch belongs to the k-th post; if
  # the counts differ, an event was lost and no tap can be trusted. A tap's
  # action runs while its own mouse-up is handled, so it starts between that
  # mouse-up's dispatch and the next one; a tap with no action there never
  # reached the handler. Its pressed pixels appear between its mouse-down and
  # mouse-up dispatch (the helper stops watching at mouse-up), or, on a switch,
  # before the next mouse-down (the knob watch runs past mouse-up).
  def build_taps
    downs_posted = times(MOUSE_DOWN_POSTED)
    downs_dispatched = times(MOUSE_DOWN_DISPATCHED)
    ups_posted = times(MOUSE_UP_POSTED)
    ups_dispatched = times(MOUSE_UP_DISPATCHED)
    counts = [downs_posted, downs_dispatched, ups_posted, ups_dispatched].map(&:size)
    return [] unless counts.uniq.size == 1
    # Each mouse-down's queueing mark; a probe without the mark (or a run
    # that lost one) classifies no click as frame-held.
    downs_queued = times(MOUSE_DOWN_QUEUED)
    downs_queued = [] unless downs_queued.size == downs_posted.size
    ups_queued = times(MOUSE_UP_QUEUED)
    ups_queued = [] unless ups_queued.size == ups_posted.size
    downs_posted.each_index.map do |index|
      down_posted = downs_posted[index]
      down_dispatched = downs_dispatched[index]
      up_posted = ups_posted[index]
      up_dispatched = ups_dispatched[index]
      next_up_dispatched = ups_dispatched[index + 1]
      action = tap_handlers.find { |start, _| start >= up_dispatched && (next_up_dispatched.nil? || start < next_up_dispatched) }
      tap = { "tap" => index + 1, "reached_handler" => !action.nil?,
              "input_queue_ms" => ms(down_dispatched - down_posted), "mouseup_queue_ms" => ms(up_dispatched - up_posted) }
      hold = frame_hold_ns(down_posted, downs_queued[index], down_dispatched)
      tap["frame_held"] = !hold.nil?
      tap["frame_hold_ms"] = ms(hold) if hold
      up_hold = frame_hold_ns(up_posted, ups_queued[index], up_dispatched)
      tap["mouseup_frame_held"] = !up_hold.nil?
      tap["mouseup_frame_hold_ms"] = ms(up_hold) if up_hold
      # The settle wait before this click, when it started a cycle (a second
      # click in the same cycle has none): it is not part of the input latency.
      previous_down_posted = index.zero? ? 0 : downs_posted[index - 1]
      settle = @settle_marks.reverse.find { |time, _| time <= down_posted && time > previous_down_posted }
      if settle
        tap["settle_wait_ms"] = ((settle[1] < 0 ? -settle[1] - 1 : settle[1]) / 1000.0).round(2)
        tap["settled"] = settle[1] >= 0
      end
      next tap unless action
      press_commit = first_after(ITER_END, down_dispatched)
      # A switch's press watch runs past mouse-up until its knob changes, so
      # its mark can come before the next mouse-down; other rows stop at
      # mouse-up.
      next_down_dispatched_for_press = downs_dispatched[index + 1]
      press_pixels = times(PRESS_PIXELS).find { |time| time >= down_dispatched && (next_down_dispatched_for_press.nil? || time < next_down_dispatched_for_press) }
      press_pixels_vsync = press_pixels && first_after(VSYNC, press_pixels)
      render_after = first_after(RENDER_END, action[0])
      next_down = downs_posted[index + 1]
      render_after = nil if render_after && next_down && render_after > next_down
      final_commit = first_after(ITER_END, [render_after || action[1], action[1]].max)
      first_commit = first_after(ITER_END, action[0])
      first_vsync = first_commit && first_after(VSYNC, first_commit)
      final_vsync = final_commit && first_after(VSYNC, final_commit)
      next_down_dispatched = downs_dispatched[index + 1]
      busy = times(BUSY_PIXELS).find { |time| time >= up_dispatched && (next_down_dispatched.nil? || time < next_down_dispatched) }
      work = works.find { |start, _| start == action[0] }
      result = work && times(RESULT_PIXELS).find { |time| time >= work[1] }
      later_work = work && works.find { |start, _| start > work[0] }
      result = nil if result && later_work && result > later_work[0]
      # Screen-changing rows (no action): the first pass after mouse-up whose
      # result label changed, and the refresh that shows it.
      view_change = work ? nil : times(RESULT_PIXELS).find { |time| time >= up_dispatched && (next_down_dispatched.nil? || time < next_down_dispatched) }
      view_glass = view_change && first_after(VSYNC, view_change)
      revert_first, revert_last = revert_after(work, downs_posted[index + 1])
      error_mark = work && times(ERROR_MARK).find { |time| time >= work[1] && (downs_posted[index + 1].nil? || time < downs_posted[index + 1]) }
      on_glass = ->(time) { time && first_after(VSYNC, time) }
      late_read = work && @revert_late_reads.find { |time, _| time >= up_dispatched && (downs_posted[index + 1].nil? || time < downs_posted[index + 1]) }
      error_glass, revert_first_glass, revert_last_glass = [error_mark, revert_first, revert_last].map(&on_glass)
      # The press window runs from the click post to the pressed look (past
      # mouse-up for a switch), or to the mouse-up's dispatch when no pressed
      # look showed; the action window from the mouse-up post to the action
      # start. A window that overlaps a process pause waited out the Mac, not
      # the app, when what is left of it after the pause fits in one frame
      # (16 ms): app work in the rest still fails the gates. A press window
      # with no pressed look counts on any overlap.
      press_overlap = pause_overlap_ns(down_posted, press_pixels || up_dispatched)
      press_in_pause = press_overlap > 0 && (press_pixels.nil? || press_pixels - down_posted - press_overlap <= FRAME_BUDGET_MS * 1_000_000)
      action_overlap = pause_overlap_ns(up_posted, action[0])
      # A mouse-up posted before a paused press showed also waits behind that
      # press's delayed pass, when its action starts within two frames (32 ms)
      # of the pressed look.
      action_in_pause = (action_overlap > 0 && action[0] - up_posted - action_overlap <= FRAME_BUDGET_MS * 1_000_000) ||
                        (press_in_pause && press_pixels && up_posted < press_pixels &&
                         action[0] - press_pixels <= 2 * FRAME_BUDGET_MS * 1_000_000)
      tap.merge(
        "in_process_pause" => press_in_pause,
        "action_in_process_pause" => action_in_pause,
        "error_visible_after_work_ms" => error_glass && ms(error_glass - work[1]),
        "revert_visible_after_work_ms" => revert_first_glass && ms(revert_first_glass - work[1]),
        "revert_settled_after_work_ms" => revert_last_glass && ms(revert_last_glass - work[1]),
        "revert_motion_ms" => revert_first && ms(revert_last - revert_first),
        "revert_late_read_ms" => late_read && (late_read[1] / 1000.0).round(2),
        "busy_after_up_ms" => busy && ms(busy - up_posted),
        "busy_after_up_dispatch_ms" => busy && ms(busy - up_dispatched),
        "result_after_work_ms" => result && ms(result - work[1]),
        "press_commit_from_dispatch_ms" => press_commit && ms(press_commit - down_dispatched),
        "press_pixels_from_dispatch_ms" => press_pixels && ms(press_pixels - down_dispatched),
        # Recorded, not gated: which read saw the press, and whether it came
        # after the click's mouse-up (a switch's watch runs past it).
        "press_seen_by" => press_pixels && (@press_seen_by_knob[press_pixels] ? "knob" : "luma"),
        "press_after_mouse_up" => press_pixels && press_pixels > up_dispatched,
        "press_pixels_from_post_ms" => press_pixels && ms(press_pixels - down_posted),
        "press_pixels_glass_from_post_ms" => press_pixels_vsync && ms(press_pixels_vsync - down_posted),
        "action_start_after_up_ms" => ms(action[0] - up_posted),
        "action_start_after_up_dispatch_ms" => ms(action[0] - up_dispatched),
        "action_ms" => ms(action[1] - action[0]),
        "first_change_after_up_ms" => first_vsync && ms(first_vsync - up_posted),
        "final_view_after_up_ms" => final_vsync && ms(final_vsync - up_posted),
        "view_change_after_up_ms" => view_change && ms(view_change - up_posted),
        "view_on_glass_after_up_ms" => view_glass && ms(view_glass - up_posted),
      )
    end
  end
  
  # The toggle_failure row: the first pass after the work ended whose knob
  # left its place (the revert started), and the last pass that moved it
  # before the next click (its motion settled). [nil, nil] when the knob
  # never moved.
  def revert_after(work, next_down_posted)
    return [nil, nil] unless work
    first = times(REVERT_FIRST).find { |time| time >= work[1] && (next_down_posted.nil? || time < next_down_posted) }
    return [nil, nil] unless first
    later = times(REVERT_CHANGE).select { |time| time > first && (next_down_posted.nil? || time < next_down_posted) }
    [first, later.last || first]
  end

  # Hover rows: for each tap, the first pass after the pointer's arrival
  # (its posted enter event) whose target pixels changed, before the
  # mouse-down. nil when the look never changed.
  def hover_changes
    @hover_changes ||= begin
      posts = times(HOVER_POSTED)
      downs = times(MOUSE_DOWN_DISPATCHED)
      posts.map do |posted|
        down = downs.bsearch { |time| time >= posted }
        change = times(HOVER_PIXELS).find { |time| time >= posted && (down.nil? || time <= down) }
        change && ms(change - posted)
      end
    end
  end

  # How long busy stayed on screen each time it showed: the end of the pass
  # that delivered busy to the tapped control's effects to the end of the
  # pass that delivered the next state.
  def busy_holds
    @busy_holds ||= @effect_states.each_with_index.map do |(time, state), index|
      next unless state == STATE_BUSY
      following = @effect_states[(index + 1)..-1].find { |_, later_state| later_state != STATE_BUSY }
      next unless following
      shown = first_after(ITER_END, time)
      ended = first_after(ITER_END, following.first)
      shown && ended && ms(ended - shown)
    end.compact
  end

  # Taps whose tapped control's effects were not sent pressed between the
  # tap's mouse-down and the next one (rows whose tapped control carries an
  # effect): proves the press reaches the effects, not only that AppKit drew
  # it (hover and the action phases arrive on their own).
  def effect_state_missing_taps
    downs = times(MOUSE_DOWN_DISPATCHED)
    downs.each_with_index.count do |down, index|
      following = downs[index + 1]
      @effect_states.none? { |time, state| state == STATE_PRESSED && time >= down && (following.nil? || time < following) }
    end
  end

  # Each motion an effect started, against the nearest motion token: the
  # largest distance in ms, or nil when no effect started a motion.
  def motion_duration_error_ms
    return nil if @effect_motion_ms.empty?
    tokens = self.class.motion_token_ms
    @effect_motion_ms.map { |motion| tokens.map { |token| (motion - token).abs }.min }.max.round(2)
  end

  # A long pass is a main run-loop pass over 16 ms, split by overlap into
  # collection, render (the asset_pipeline rebuild), synchronous action work,
  # and other (AppKit/SwiftUI layout and commit). It is a process pause, not
  # a main-thread stall, when the display link's own thread stopped inside it
  # for more than two refresh intervals (the longest tick gap, clipped to the
  # pass), the rest of the pass is no longer than a stall's floor (16 ms), and
  # the app did no work in it (under 1 ms of collection, render or action):
  # the process, or the display it draws to, stopped, as when the Mac
  # launches a burst of processes (lane-investigation-2026-11-30,
  # toggle_failure-fix/pr68-stall).
  def build_long_passes
    ticks = times(VSYNC)
    gaps = ticks.each_cons(2).map { |earlier, later| later - earlier }
    frame = gaps.empty? ? 16_666_667 : gaps.sort[gaps.size / 2]
    first_click = times(MOUSE_DOWN_POSTED).first
    window_start = first_click ? first_click - STALL_WINDOW_LEAD_NS : 0
    times(ITER_START).select { |start| start >= window_start }.map do |start|
      finish = first_after(ITER_END, start) or next
      duration = finish - start
      next unless duration > STALL_NS
      overlap = ->(pairs) { pairs.sum { |span_start, span_finish| [[finish, span_finish].min - [start, span_start].max, 0].max } }
      collection = overlap.(collections)
      render = overlap.(renders)
      action = overlap.(actions)
      sync_work = [action - render - collection, 0].max
      render_only = [render - collection, 0].max
      other = [duration - collection - render_only - sync_work, 0].max
      # The longest stretch of the pass with no tick, clipped to the pass;
      # with no tick before or after the pass, its ends count as ticking.
      tick_gap = ticks.each_cons(2).map { |earlier, later| [[later, finish].min - [earlier, start].max, 0].max }.max || 0
      paused = tick_gap > PAUSE_MIN_FRAMES * frame && duration - tick_gap <= STALL_NS && collection + render + action < PAUSE_APP_WORK_NS
      { "ms" => ms(duration), "gc_ms" => ms(collection), "render_ms" => ms(render_only),
        "sync_work_ms" => ms(sync_work), "other_ms" => ms(other), "tick_gap_ms" => ms(tick_gap), "process_pause" => paused,
        "start_ns" => start, "finish_ns" => finish }
    end.compact
  end

  # The display link runs on its own thread, so it ticks every refresh; the
  # median gap between its ticks is the display's refresh interval. With
  # fewer than two ticks both the interval and the dropped-frame count are
  # nil (not measured). A frame is dropped when a stretch of main-thread
  # work (passes less than 1 ms apart, frame_gate.rb) runs longer than one
  # refresh interval: each such stretch counts the refreshes it covers tick to
  # tick, and at least one.
  def dropped_frames
    ticks = times(VSYNC)
    interval = FrameGate.refresh_interval_ns(ticks)
    return [nil, nil] unless interval
    passes = times(ITER_START).map do |start|
      finish = first_after(ITER_END, start)
      [start, finish] if finish
    end.compact
    dropped = FrameGate.stretches_over(passes, interval).sum do |start, finish|
      inside = ticks.count { |tick| tick >= start && tick <= finish }
      [inside - 1, 1].max
    end
    [ms(interval), dropped]
  end

  def build_summary
    taps = list_of_taps.select { |tap| tap["reached_handler"] }
    stalls = list_of_stalls
    frame_ms, dropped = dropped_frames
    pick = ->(key) { taps.map { |tap| gated_value(tap, key) } }
    # The press gates (pressed look and input queue) leave out a tap whose
    # press waited out a process pause, and the action-start gates one whose
    # mouse-up did; taps_in_process_pause counts the taps either way.
    press_taps = taps.reject { |tap| tap["in_process_pause"] }
    # A frame-held click stays in the press gates, measured less its hold in
    # AppKit's queue (gated_value); frame_held_clicks reports the holds.
    press_pick = ->(key) { press_taps.map { |tap| gated_value(tap, key) } }
    frame_held = press_taps.select { |tap| tap["frame_held"] }
    action_taps = taps.reject { |tap| tap["action_in_process_pause"] }
    action_pick = ->(key) { action_taps.map { |tap| gated_value(tap, key) } }
    up_held = action_taps.select { |tap| tap["mouseup_frame_held"] }
    p95 = ->(values) { self.class.stat(values).fetch("p95", 0.0) }
    within_budget = ->(key) { press_taps.count { |tap| (gated_value(tap, key) || Float::INFINITY) <= FRAME_BUDGET_MS } }
    # The contract: the pressed look is committed (the target button's pixels
    # changed at the end of a main-thread pass) within 16 ms of the click being
    # posted. A tap whose pressed look never appeared fails it.
    pressed_within = within_budget.("press_pixels_from_post_ms")
    within = ->(key, budget) { taps.count { |tap| (gated_value(tap, key) || Float::INFINITY) <= budget } }
    percent = ->(count) { taps.empty? ? 0.0 : (100.0 * count / taps.size).round(1) }
    {
      "label" => label,
      "taps" => taps.size,
      "taps_posted" => list_of_taps.size,
      # Click numbers (1-based) whose mouse-up started work; a row that clicks
      # twice per cycle must see only odd numbers here.
      "clicks_that_started_work" => taps.map { |tap| tap["tap"] },
      # The display's refresh interval, measured from the display link.
      "refresh_interval_ms" => frame_ms,
      "input_queue_ms" => self.class.stat(press_pick.("input_queue_ms")),
      "input_queue_p50_ms" => self.class.stat(press_pick.("input_queue_ms")).fetch("p50", 0.0),
      # The mean moves with main-thread work that holds a click for part of
      # each frame, which the p50 can miss.
      "input_queue_mean_ms" => self.class.mean(press_pick.("input_queue_ms")),
      # Recorded, not gated: how long each cycle waited for the main run loop
      # to settle before its first event, and the cycles that never settled.
      "settle_wait_ms" => self.class.stat(list_of_taps.map { |tap| tap["settle_wait_ms"] }),
      # Reported, not gated: the press-gate clicks macOS's update cycle held
      # in AppKit's queue for the next frame, each with its hold, its whole
      # wait before dispatch and its pressed look after dispatch.
      "frame_held_taps" => frame_held.size,
      "frame_hold_ms" => self.class.stat(frame_held.map { |tap| tap["frame_hold_ms"] }),
      "frame_held_mouse_ups" => up_held.size,
      "mouseup_frame_hold_ms" => self.class.stat(up_held.map { |tap| tap["mouseup_frame_hold_ms"] }),
      "frame_held_clicks" => frame_held.map do |tap|
        { "tap" => tap["tap"], "hold_ms" => tap["frame_hold_ms"], "input_queue_ms" => tap["input_queue_ms"],
          "pressed_from_dispatch_ms" => tap["press_pixels_from_dispatch_ms"] }
      end,
      "unsettled_cycles" => list_of_taps.count { |tap| tap["settled"] == false },
      "press_commit_from_dispatch_ms" => self.class.stat(press_pick.("press_commit_from_dispatch_ms")),
      "press_pixels_from_dispatch_ms" => self.class.stat(press_pick.("press_pixels_from_dispatch_ms")),
      "press_pixels_from_post_ms" => self.class.stat(press_pick.("press_pixels_from_post_ms")),
      "press_pixels_glass_from_post_ms" => self.class.stat(press_pick.("press_pixels_glass_from_post_ms")),
      "pressed_within_16ms_taps" => pressed_within,
      "pressed_within_16ms_percent" => press_taps.empty? ? 0.0 : (100.0 * pressed_within / press_taps.size).round(1),
      "taps_in_process_pause" => taps.count { |tap| tap["in_process_pause"] || tap["action_in_process_pause"] },
      # The taps the press gates count (the lane's one-event check for the
      # press share divides by this).
      "press_taps" => press_taps.size,
      "pressed_on_glass_within_16ms_taps" => within_budget.("press_pixels_glass_from_post_ms"),
      "pressed_missing_taps" => taps.count { |tap| tap["press_pixels_from_post_ms"].nil? },
      # p95 over the presses that showed; a press that never showed is counted
      # by pressed_missing_taps instead.
      "pressed_p95_ms" => p95.(press_pick.("press_pixels_from_post_ms")),
      "pressed_from_dispatch_p95_ms" => p95.(press_pick.("press_pixels_from_dispatch_ms")),
      "action_start_after_up_ms" => self.class.stat(action_pick.("action_start_after_up_ms")),
      "action_start_p95_ms" => p95.(action_pick.("action_start_after_up_ms")),
      "action_start_from_dispatch_p95_ms" => p95.(action_pick.("action_start_after_up_dispatch_ms")),
      "action_ms" => self.class.stat(pick.("action_ms")),
      "first_change_after_up_ms" => self.class.stat(pick.("first_change_after_up_ms")),
      "final_view_after_up_ms" => self.class.stat(pick.("final_view_after_up_ms")),
      "render_ms" => self.class.stat(renders.map { |start, finish| ms(finish - start) }),
      # Main-thread time to apply a tap's change (patch or rebuild), from the
      # first click on: the mount before it is start-up.
      "apply_ms" => self.class.stat(tap_renders.map { |start, finish| ms(finish - start) }),
      "apply_p95_ms" => p95.(tap_renders.map { |start, finish| ms(finish - start) }),
      # Phase 3: from the start of a tap's render to the end of the pass that
      # commits it (its layout and draw included). With PROBE_UPDATE=rebuild
      # each tap mounts the whole screen again, so this is the re-mount.
      "render_to_commit_ms" => self.class.stat(render_to_commit_durations),
      "render_to_commit_p95_ms" => p95.(render_to_commit_durations),
      # Phase 3: the first mount, from the start of the render to the end of
      # its first layout and draw (forced at once, so the cost lands in one
      # place, as in phase2-evidence/BACKING.md).
      "first_mount_ms" => first_mount_ms,
      # The app's own work before a patch: building the view tree again.
      "build_ms" => self.class.stat(spans(BUILD_START, BUILD_END).map { |start, finish| ms(finish - start) }),
      "view_change_after_up_ms" => self.class.stat(pick.("view_change_after_up_ms").compact),
      "view_on_glass_after_up_ms" => self.class.stat(pick.("view_on_glass_after_up_ms").compact),
      "view_on_glass_p95_ms" => p95.(pick.("view_on_glass_after_up_ms").compact),
      "view_on_glass_within_33ms_percent" => percent.(within.("view_on_glass_after_up_ms", VIEW_BUDGET_MS)),
      "view_missing_taps" => taps.count { |tap| tap["view_on_glass_after_up_ms"].nil? },
      "stall_count" => stalls.size,
      "stall_ms" => self.class.stat(stalls.map { |stall| stall["ms"] }),
      "stall_p95_ms" => p95.(stalls.map { |stall| stall["ms"] }),
      "longest_stall_ms" => stalls.map { |stall| stall["ms"] }.max || 0.0,
      "stall_cause_totals_ms" => %w[gc_ms render_ms sync_work_ms other_ms].to_h { |key| [key, stalls.sum { |stall| stall[key] }.round(1)] },
      "process_pause_count" => list_of_process_pauses.size,
      "process_pause_ms" => list_of_process_pauses.map { |pause| pause["ms"] },
      # Action rows (an `action:` off the main thread). Zero taps with work
      # means the row has no action, and these read as passing.
      "work_starts" => works.size,
      "busy_after_up_ms" => self.class.stat(pick.("busy_after_up_ms")),
      "busy_after_up_dispatch_ms" => self.class.stat(pick.("busy_after_up_dispatch_ms")),
      "busy_within_120ms_taps" => within.("busy_after_up_ms", BUSY_BUDGET_MS),
      "busy_within_120ms_percent" => percent.(within.("busy_after_up_ms", BUSY_BUDGET_MS)),
      "busy_missing_taps" => taps.count { |tap| tap["busy_after_up_ms"].nil? },
      "result_after_work_ms" => self.class.stat(pick.("result_after_work_ms")),
      "result_within_50ms_taps" => within.("result_after_work_ms", RESULT_BUDGET_MS),
      "result_within_50ms_percent" => percent.(within.("result_after_work_ms", RESULT_BUDGET_MS)),
      "result_missing_taps" => taps.count { |tap| tap["result_after_work_ms"].nil? },
      # The toggle_failure row: the switch's revert after the failed work.
      # Only that row has a revert watch, so only it carries these gates.
      "revert_taps" => taps.count { |tap| tap["revert_visible_after_work_ms"] || tap["error_visible_after_work_ms"] },
      "error_visible_after_work_ms" => self.class.stat(pick.("error_visible_after_work_ms")),
      "error_visible_p95_ms" => p95.(pick.("error_visible_after_work_ms").compact),
      "error_missing_taps" => taps.count { |tap| tap["error_visible_after_work_ms"].nil? },
      "revert_visible_after_work_ms" => self.class.stat(pick.("revert_visible_after_work_ms")),
      "revert_visible_p95_ms" => p95.(pick.("revert_visible_after_work_ms").compact),
      "revert_settled_after_work_ms" => self.class.stat(pick.("revert_settled_after_work_ms")),
      "revert_settled_p95_ms" => p95.(pick.("revert_settled_after_work_ms").compact),
      "revert_motion_ms" => self.class.stat(pick.("revert_motion_ms")),
      # The shortest motion: one revert that jumped instead of moving fails
      # the floor.
      "revert_motion_min_ms" => pick.("revert_motion_ms").compact.min || 0.0,
      "revert_missing_taps" => taps.count { |tap| tap["revert_visible_after_work_ms"].nil? },
      # Recorded, not gated: taps whose knob place was read after the work
      # ended (the helper's timer ran late), so their revert read is suspect.
      "revert_late_read_taps" => taps.count { |tap| tap["revert_late_read_ms"] },
      # Effect rows: hover, the busy floor, motion against the tokens.
      "hover_taps" => hover_changes.size,
      "hover_first_change_ms" => self.class.stat(hover_changes),
      "hover_first_change_p95_ms" => p95.(hover_changes.compact),
      "hover_missing_taps" => hover_changes.empty? ? taps.size : hover_changes.count(&:nil?) + [taps.size - hover_changes.size, 0].max,
      # Rows whose taps act on an added view (`drive:`): the taps that did
      # not change it, so a row that drives nothing cannot stay green.
      "driven_taps" => @driven_taps,
      "undriven_taps" => [taps.size - @driven_taps, 0].max,
      "effect_states_received" => @effect_states.size,
      "effect_state_missing_taps" => effect_state_missing_taps,
      "busy_holds_ms" => self.class.stat(busy_holds),
      "busy_min_hold_ms" => busy_holds.min || 0.0,
      "effect_motion_ms" => self.class.stat(@effect_motion_ms),
      "motion_duration_error_ms" => motion_duration_error_ms,
      "gc_collections" => collections.size,
      "gc_pause_ms" => self.class.stat(collections.map { |start, finish| ms(finish - start) }),
      "collection_pause_p95_ms" => p95.(collections.map { |start, finish| ms(finish - start) }),
      "dropped_frames" => dropped,
      # The values behind each p95, p50 and mean gate, so the lane can tell a
      # miss one event explains (the gate holds without that event) from a
      # slower row.
      "gate_samples" => {
        "pressed_p95_ms" => press_pick.("press_pixels_from_post_ms").compact,
        "pressed_from_dispatch_p95_ms" => press_pick.("press_pixels_from_dispatch_ms").compact,
        "action_start_p95_ms" => action_pick.("action_start_after_up_ms").compact,
        "action_start_from_dispatch_p95_ms" => action_pick.("action_start_after_up_dispatch_ms").compact,
        "input_queue_p50_ms" => press_pick.("input_queue_ms").compact,
        "input_queue_mean_ms" => press_pick.("input_queue_ms").compact,
        "apply_p95_ms" => tap_renders.map { |start, finish| ms(finish - start) },
        "view_on_glass_p95_ms" => pick.("view_on_glass_after_up_ms").compact,
        "stall_p95_ms" => stalls.map { |stall| stall["ms"] },
        "collection_pause_p95_ms" => collections.map { |start, finish| ms(finish - start) },
        "hover_first_change_p95_ms" => hover_changes.compact,
      },
    }
  end
end

if $PROGRAM_NAME == __FILE__
  dir = ARGV[0] or abort "usage: tap_latency_analysis.rb OUT_DIR [label]"
  analysis = TapLatencyAnalysis.new(dir, ARGV[1] || File.basename(dir))
  analysis.write_files
  puts JSON.generate(analysis.summary)
end
