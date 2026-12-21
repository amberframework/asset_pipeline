# Reads a simulator recording and reports every flash: a run of one to three
# frames that differs from the frames on both sides while those two match.
# A page that reappears after its transition ends produces exactly this.
#
#   ruby spec/pet_tracker/flicker_frames.rb recording.mp4
#
# Exits 1 when it finds a flash. Requires ffmpeg.
require "open3"

WIDTH = 201
HEIGHT = 437
# Rows under the status bar; its clock changes on its own.
FIRST_ROW = (HEIGHT * 0.07).ceil
CHANGED = 40      # gray levels for a pixel to count as changed
FLASH = 0.05      # share of pixels a flash frame changes
SETTLED = 0.005   # share of pixels allowed to differ across the flash

movie = ARGV.fetch(0)
raw, log, status = Open3.capture3(
  "ffmpeg", "-v", "info", "-i", movie, "-vf", "scale=#{WIDTH}:#{HEIGHT},format=gray,showinfo",
  "-fps_mode", "passthrough", "-f", "rawvideo", "-", binmode: true)
abort "ffmpeg failed: #{log.lines.last(3).join}" unless status.success?
times = log.scan(/pts_time:([0-9.]+)/).flatten.map(&:to_f)
size = WIDTH * HEIGHT
frames = (0...(raw.bytesize / size)).map { |i| raw.byteslice(i * size, size).bytes }
first = FIRST_ROW * WIDTH

difference = lambda do |a, b|
  count = 0
  (first...size).each { |k| count += 1 if (a[k] - b[k]).abs > CHANGED }
  count.fdiv(size - first)
end

flashes = 0
(1...frames.size).each do |i|
  (1..3).each do |run|
    after = i + run
    break if after >= frames.size
    next unless difference.(frames[i - 1], frames[after]) < SETTLED
    changed = (i...after).map { |k| difference.(frames[i - 1], frames[k]) }
    next unless changed.all? { |share| share > FLASH }
    flashes += 1
    puts format("FAIL flash at %.3fs: %d frame(s) changed %.0f%% of the screen, then returned",
      times[i] || 0, run, 100 * changed.max)
    break
  end
end
puts "#{flashes} flashes in #{frames.size} recorded frames"
exit(flashes.zero? ? 0 : 1)
