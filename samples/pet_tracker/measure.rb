# Measure actual app cues and display callbacks independently of the movie's
# encoded sample rate. A long pause stays in both distributions.
require "csv"
Dir.chdir(ARGV.fetch(0))
beats = %w[ready loading open back add save land toggle filter theme].freeze
platforms = %w[mac iphone].freeze
puts "Machine #{File.read("machine.txt").strip}"
timelines = platforms.map do |platform|
  times = File.readlines("#{platform}-display.csv").map { |n| Float(n) }
  abort "No display clock on #{platform}" if times.size < 2
  intervals = times.each_cons(2).map { |a,b| (b-a)*1000 }.sort
  captures = File.readlines("#{platform}-samples.csv").size
  puts "%s %.2f fps, p50 %.2f ms, p95 %.2f ms, max %.2f ms, %d movie samples" % [
    platform, (times.length-1)/(times.last-times.first), intervals[intervals.length/2],
    intervals[(intervals.length*0.95).floor], intervals.last, captures
  ]
  CSV.read("#{platform}-actions.csv").each_with_object({}) do |(_,actual,key,page),result|
    result[key] = Float(actual) if beats.include?(key)
    abort "The new record did not land" if key == "land" && page != "list"
  end
end
worst = 0
beats.each do |beat|
  mac,phone = timelines.map { |timeline| timeline.fetch(beat) }
  delta = (mac-phone).abs*1000
  worst = [worst,delta].max
  puts "%s %.3f %.3f %.1f ms" % [beat,mac,phone,delta]
end
puts "Maximum cue skew %.1f ms" % worst
exit(1) if worst > 100
