require "csv"
require "digest"
require "fileutils"
require "tmpdir"
require_relative "frame_gate"

# The actual sample emits display callbacks and main-run-loop passes on
# one monotonic clock. Keep delayed commits (sign-in, loading and save) in
# the preceding action's budget, including a pass straddling the next cue.
module PetTrackerLatency
  STORY = [
    [0, "ready", "signin"], [0.95, "signin", "signin"], [3.2, "loading", "loading"],
    [6.2, "open", "list"], [9.6, "back", "edit"], [12, "add", "list"],
    [12.9, "name", "add"], [13.08, "name", "add"], [13.26, "name", "add"],
    [13.9, "species", "add"], [14.55, "age", "add"], [15.1, "age", "add"],
    [15.73, "group", "add"], [16.4, "person", "add"], [16.8, "person", "add"],
    [17.1, "notes", "add"], [17.65, "notes", "add"], [18.8, "save", "add"],
    [21, "land", "list"], [24, "toggle", "list"], [26.4, "filter", "list"],
    [28.2, "theme", "list"]
  ].freeze
  MS = 1_000_000
  SECOND = 1000 * MS
  END_TIME = 30 * SECOND
  module_function

  def ns(value)
    (Float(value) * SECOND).round
  end

  def in_sync?(mac, phone)
    (mac - phone).abs <= 100 * MS
  end

  def rows(path, name, width)
    CSV.read("#{path}-#{name}.csv").map.with_index do |row, index|
      width.times do |column|
        value = row[column]
        unless value.is_a?(String) && !value.strip.empty?
          raise ArgumentError, "missing #{name} value at row #{index + 1}, column #{column + 1}"
        end
      end
      raise ArgumentError, "extra #{name} value at row #{index + 1}" unless row.size == width
      row
    end
  end

  def read(folder, platform = "mac")
    path = File.join(folder, "profile-#{platform}")
    ticks = rows(path, "display", 1).map { |row| ns(row.first) }
    passes = rows(path, "passes", 2).map { |pair| pair.map { |time| ns(time) } }
    actions = rows(path, "actions", 4).map.with_index do |row, index|
      planned, actual, action, page = row
      unless STORY[index] == [Float(planned), action, page]
        raise ArgumentError, "unexpected action or page at #{index + 1}"
      end
      ns(actual)
    end
    measure(ticks, actions, passes, platform)
  end

  def measure(ticks, actions, passes, platform = "mac")
    unless ticks.size >= 2 && ticks.first.between?(0, 50 * MS) && ticks.last.between?(END_TIME - 50 * MS, END_TIME) &&
           ticks.each_cons(2).all? { |a, b| a < b }
      raise ArgumentError, "missing, incomplete or nonmonotonic display clock"
    end
    interval = FrameGate.refresh_interval_ns(ticks)
    unless actions.size == STORY.size && actions.each_cons(2).all? { |a, b| a < b } &&
           actions.each_with_index.all? { |at, i| at.between?(ns(STORY[i][0]), ns(STORY[i][0]) + 100 * MS) }
      raise ArgumentError, "missing, late or out-of-order story actions"
    end
    unless passes.all? { |pair| pair.size == 2 && pair[0] < pair[1] } &&
           passes.each_cons(2).all? { |a, b| a.last <= b.first }
      raise ArgumentError, "malformed main-thread pass"
    end
    spans = FrameGate.stretches(passes)
    actions.map.with_index do |at, index|
      stop = actions[index + 1] || END_TIME
      key = format("%02d_%s", index + 1, STORY[index][1])
      unless passes.any? { |a, b| a <= at && b >= at }
        raise ArgumentError, "missing dispatch pass for #{key}"
      end
      work = spans.select { |a, b| a < stop && b >= at }.map { |a, b| b - a }.max
      gaps = ticks.each_cons(2).select { |a, b| a < stop && b >= at }.map { |a, b| b - a }
      raise ArgumentError, "missing main-thread or display data for #{key}" if work.nil? || gaps.empty?
      { key: key, at: at, platform: platform, work: work, interval: interval, gap: gaps.max, fps: gaps.size * SECOND.to_f / gaps.sum }
    end
  end

  # Compare integer nanoseconds before formatting. The display threshold is
  # stated in whole milliseconds. The work threshold uses the exact median.
  def gates(samples)
    samples.flat_map do |sample|
      interval = sample.fetch(:interval)
      limit_ms = (interval.to_f / MS).ceil
      limit_ms = [limit_ms, 17].min if sample[:platform] == "iphone"
      [["work", sample[:work], interval], ["display", sample[:gap], limit_ms * MS],
       ["fps", sample[:fps], 58]].map do |metric, value, limit|
        higher = metric == "fps"
        divisor = higher ? 1.0 : MS.to_f
        ok = higher ? value >= limit : value <= limit
        { row: "pet_tracker", gate: "#{sample[:key]}_#{metric}", higher_is_better: higher,
          measured: value / divisor, limit: limit / divisor, status: ok ? "PASS" : "FAIL",
          reason: "#{metric} #{higher ? 'minimum' : 'maximum'} #{limit / divisor}#{higher ? '' : ' ms'}" }
      end
    end
  end

  def failures(samples)
    gates(samples).select { |result| result[:status] == "FAIL" }.map { |result| result[:gate] }
  end

  def run(executable, out)
    raise ArgumentError, "missing Pet Tracker executable" unless executable && File.executable?(executable)
    dir = Dir.mktmpdir("pet_tracker-", out)
    film = File.expand_path("../../../samples/pet_tracker/film.sh", __dir__)
    puts "Pet Tracker sha256 #{Digest::SHA256.file(executable).hexdigest}, evidence #{dir}"
    unless system({ "RUNNER_TEMP" => dir }, "bash", film, "mac-only", executable, dir, "profile")
      take = Dir.glob(File.join(dir, "take.*")).first
      stage = if !take || !File.file?(File.join(take, "ready"))
                "before ready"
              elsif !File.file?(File.join(take, "done"))
                "before done"
              elsif File.read(File.join(take, "done")).strip != "ok"
                "with a capture error"
              else
                "while collecting traces"
              end
      raise ArgumentError, "Pet Tracker profile did not finish #{stage}"
    end
    samples = read(dir)
    samples.each do |sample|
      puts "pet_tracker %s %.3f ms work / %.3f ms refresh, %.3f ms display, %.2f fps" %
           [sample[:key], sample[:work] / 1e6, sample[:interval] / 1e6, sample[:gap] / 1e6, sample[:fps]]
    end
    gates(samples)
  end
end
