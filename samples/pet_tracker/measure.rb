# Use the display clock and action timestamps. Frame duplication by an encoder
# cannot satisfy either the motion budget or the alignment check.
require "csv"
require_relative "../../spec/native_macos/latency/pet_tracker_latency"

BEATS = {
  "ready" => "signin", "loading" => "loading", "open" => "list", "back" => "edit",
  "add" => "list", "save" => "add", "land" => "list", "toggle" => "list",
  "filter" => "list", "theme" => "list"
}.freeze

def pacing(file, key)
  times = File.readlines(file).map { |n| Float(n) }
  abort "No display clock on #{key}" if times.size < 2 || times.last <= times.first
  gaps = times.each_cons(2).map { |a,b| (b-a)*1000 }.sort
  fps = (times.length-1)/(times.last-times.first)
  puts "%s %.2f fps, p50 %.2f ms, p95 %.2f ms, max %.2f ms, %d display callbacks" % [
    key, fps, gaps[gaps.length/2], gaps[(gaps.length*0.95).floor], gaps.last, times.length
  ]
  [times, fps]
end

def check_run(prefix, faults)
  timelines = %w[mac iphone].map do |platform|
    key = prefix + platform
    times, fps = pacing("#{key}-display.csv", key)
    if prefix.empty?
      samples = File.readlines("#{key}-samples.csv").map { |n| Float(n) }
      puts "%s %d movie samples through %.3f s" % [key, samples.size, samples.last || 0]
      faults << "#{key} capture incomplete" if samples.empty? || samples.first > 0.2 || samples.last < 29
    else
      samples = PetTrackerLatency.read(".", platform)
      PetTrackerLatency.failures(samples).each { |failure| faults << "#{key} #{failure}" }
      faults << "#{key} below 58 fps" if fps < 58
    end
    CSV.read("#{key}-actions.csv").each_with_object({}) do |(_,actual,event,page),result|
      next unless BEATS.key?(event)
      faults << "#{key} #{event} expected #{BEATS[event]}, found #{page}" unless BEATS[event] == page
      time = Float(actual)
      worst = times.each_cons(2).select { |a,b| b >= time && a < time + 0.5 }.map { |a,b| b-a }.max
      result[event] = [time, worst && worst*1000]
    end
  end
  worst = 0
  puts "Cue,Mac seconds,iPhone seconds,skew ms,Mac max gap ms,iPhone max gap ms (first 500 ms)"
  BEATS.each_key do |beat|
    unless timelines.all? { |timeline| timeline.key?(beat) }
      faults << "Missing #{prefix}#{beat} cue"
      next
    end
    (mac,mac_gap),(phone,phone_gap) = timelines.map { |timeline| timeline.fetch(beat) }
    delta = (mac-phone).abs*1000
    unless PetTrackerLatency.in_sync?(PetTrackerLatency.ns(mac), PetTrackerLatency.ns(phone))
      faults << "#{prefix}#{beat} cue skew over 100 ms"
    end
    worst = [worst,delta].max
    puts "%s,%.3f,%.3f,%.1f,%s,%s" % [beat,mac,phone,delta,*[mac_gap,phone_gap].map { |g| g ? "%.1f" % g : "insufficient" }]
  end
  puts "Maximum cue skew %.1f ms" % worst
end

Dir.chdir(ARGV.fetch(0))
if ARGV.include?("--paired")
  movie = "pet-tracker.mp4"
  abort "Missing paired film: #{movie}" unless File.size?(movie)
  duration = IO.popen(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                       "stream=duration", "-of", "csv=p=0", movie], &:read)
  seconds = Float(duration, exception: false)
  abort "Could not probe paired video: #{movie}" unless $?.success? && seconds
  # Both ends count. The 30-second story needs 29 seconds of footage,
  # and issue #232 caps the delivered film at 35 seconds.
  abort "Expected paired video of 29 to 35 seconds: #{movie}" unless (29..35).cover?(seconds)
  puts "Paired video #{duration.strip} seconds"
end
puts "Machine #{File.read("machine.txt").strip}"
faults = []
check_run("",faults)
if File.exist?("profile-iphone-display.csv")
  check_run("profile-",faults)
else
  faults << "No run without capture"
end
faults.each { |fault| puts "FAIL #{fault}" }
exit(1) unless faults.empty?
