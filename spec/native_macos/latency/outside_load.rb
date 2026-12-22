# How many processor cores other work kept busy while each row of a shard ran
# (run_tap_latency_lane.rb --shard). cluster-pool keeps its own jobs off a Mac
# a shard holds; it cannot keep off a program started beside it, and such a
# program slows the rows down as a second pool job would.
#
# iostat gives the busy share of all processors every READING_SECONDS, for the
# whole shard. iostat runs inside the CI poster's lane sandbox, where macOS
# refuses ps; the poster names the programs itself.
class OutsideLoad
  # More busy cores than this beside the lane make a Mac too busy to judge a
  # crossed gate on.
  LIMIT_CORES = 2.0
  READING_SECONDS = 5
  # A short burst counts by its share of this many readings in a row.
  READINGS_TOGETHER = 3

  def self.processor_count
    IO.popen(["/usr/sbin/sysctl", "-n", "hw.logicalcpu"], err: File::NULL, &:read).to_i
  rescue SystemCallError
    0
  end

  # The busy cores in one line of `iostat -n 0 -w N`, or nil for a heading.
  def self.busy_cores(line, processor_count)
    idle = line[/\A\s*\d+\s+\d+\s+(\d+)\s/, 1]
    idle && ((100 - idle.to_i) * processor_count / 100.0)
  end

  def initialize(processor_count = self.class.processor_count)
    @processor_count = processor_count
    @list_of_readings = []
  end

  # Reads iostat until `stop`. Its first line covers the time since the Mac
  # started, so it is left out.
  def start
    @iostat = IO.popen(["/usr/sbin/iostat", "-n", "0", "-w", READING_SECONDS.to_s], err: File::NULL)
    @reader = Thread.new do
      skipped = false
      @iostat.each_line do |line|
        cores = self.class.busy_cores(line, @processor_count)
        next if cores.nil?
        skipped ? add(Time.now, cores) : skipped = true
      end
    end
  rescue SystemCallError
    nil # with no readings, a crossed gate stays a crossed gate
  end

  def stop
    return unless @iostat
    Process.kill("TERM", @iostat.pid)
    @reader.join
    @iostat.close
  rescue Errno::ESRCH, IOError
    nil
  end

  # One reading: the cores busy over the READING_SECONDS before *at*.
  def add(at, cores)
    @list_of_readings << [at, cores]
  end

  # The most cores other work kept busy between *from* and *to*, over
  # READINGS_TOGETHER readings in a row (or all of them, for a shorter run),
  # less what the probe used itself; nil when no reading fell between.
  def between(from, to, probe_cpu_seconds)
    cores = @list_of_readings.select { |at, _| at - READING_SECONDS >= from && at <= to }.map(&:last)
    return nil if cores.empty?
    most = cores.each_cons([READINGS_TOGETHER, cores.size].min).map { |together| together.sum / together.size }.max
    [most - probe_cpu_seconds / (to - from), 0.0].max.round(1)
  end

  def self.too_busy?(cores)
    !cores.nil? && cores > LIMIT_CORES
  end
end
