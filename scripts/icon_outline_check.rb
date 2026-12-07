# Pixel check for the icon set: renders every icon on the web (the shipped
# sprite through <use>, in headless Chrome) and on macOS (the generated
# APSKIcons paths through APSKIconLayer), outline and filled, and checks that
# the two agree within 1 pt.
#
# The measure is the symmetric Hausdorff distance between the edges of the
# two ink masks at 4 px per point: every edge pixel on one side must have an
# edge pixel on the other side within 4 px. Comparing edges, not filled
# areas, catches a missing detail, such as a cut-out that vanished on a
# filled body.
#
# The native side renders twice: as the root of a y-up layer tree (an AppKit
# view) and inside a geometry-flipped parent (a flipped NSView, and the same
# y-down geometry UIKit uses). Both must match the web.
#
# Then it checks itself: a renderer with the filled cut-outs removed must
# fail for the icons whose filled form has details (success, warning, info,
# question, note). If it does not, the check is blind and fails.
#
# Usage:
#   /usr/bin/ruby scripts/icon_outline_check.rb --chrome PATH --chrome-sha256 HEX [--out DIR]
#
# Pass the Chrome for Testing binary the web lane pins and its sha256; a
# mismatch stops the check before anything runs. Exits nonzero when any
# render is more than 1 pt apart, or when the self-check passes a broken
# renderer.

require "digest"
require "fileutils"
require "json"
require "optparse"
require "socket"
require "tmpdir"
require "zlib"

ROOT = File.expand_path("..", __dir__)
SCALE = 4 # device pixels per point
ICON_PX = 24 * SCALE
CELL_PX = 32 * SCALE
OFFSET_PX = 4 * SCALE
COLUMNS = 16
TOLERANCE_PX = 1 * SCALE

options = {out: File.join(Dir.tmpdir, "ap-icon-outline-check")}
OptionParser.new do |parser|
  parser.on("--chrome PATH") { |value| options[:chrome] = value }
  parser.on("--chrome-sha256 HEX") { |value| options[:chrome_sha256] = value.downcase }
  parser.on("--out DIR") { |value| options[:out] = File.expand_path(value) }
end.parse!

chrome = options[:chrome] or abort("--chrome PATH is required")
expected = options[:chrome_sha256] or abort("--chrome-sha256 HEX is required")
actual = Digest::SHA256.file(chrome).hexdigest
abort("Chrome sha256 mismatch: expected #{expected}, got #{actual}") unless actual == expected

out_dir = options[:out]
NATIVE_MODES = %w[plain flipped-host no-cutouts]
native_dirs = NATIVE_MODES.map { |mode| [mode, File.join(out_dir, "native-#{mode}")] }.to_h
native_dirs.each_value { |dir| FileUtils.mkdir_p(dir) }

names = File.read(File.join(ROOT, "public/icons/ap-icons.svg")).scan(/<symbol id="ap-icon-([a-z-]+)"/).flatten
cells = names.flat_map { |name| [[name, false], [name, true]] }

# 1. Native: build the renderer from the shipped Swift files and run it.
icons_dir = File.join(ROOT, "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Icons")
renderer = File.join(out_dir, "render_native")
system("swiftc", "-O", "-target", "arm64-apple-macosx13.0",
  File.join(icons_dir, "APSKIcons.swift"), File.join(icons_dir, "APSKIconLayer.swift"),
  File.join(__dir__, "icon_outline_check", "main.swift"), "-o", renderer, exception: true)
native_dirs.each { |mode, dir| system(renderer, dir, ICON_PX.to_s, mode, exception: true) }

# 2. Web: serve the repository and screenshot the grid page at 4x.
server = TCPServer.new("127.0.0.1", 0)
port = server.addr[1]
server.close
server_pid = spawn("/usr/bin/ruby", "-run", "-e", "httpd", ROOT, "-p", port.to_s, "-b", "127.0.0.1",
  out: File::NULL, err: File::NULL)
screenshot = File.join(out_dir, "web.png")
begin
  deadline = Time.now + 10
  begin
    TCPSocket.new("127.0.0.1", port).close
  rescue SystemCallError
    raise "the local file server did not start" if Time.now > deadline
    sleep 0.1
    retry
  end
  rows = (cells.size.to_f / COLUMNS).ceil
  system(chrome, "--headless=new", "--hide-scrollbars", "--force-device-scale-factor=#{SCALE}",
    "--window-size=#{COLUMNS * 32},#{rows * 32}", "--virtual-time-budget=4000",
    "--screenshot=#{screenshot}", "http://127.0.0.1:#{port}/scripts/icon_outline_check/render_web.html",
    out: File::NULL, err: File::NULL, exception: true)
ensure
  Process.kill("TERM", server_pid)
  Process.wait(server_pid)
end

# Minimal PNG reader for Chrome's 8-bit RGB or RGBA, non-interlaced output.
def read_png(path)
  data = File.binread(path)
  raise "#{path} is not a PNG" unless data[0, 8] == "\x89PNG\r\n\x1a\n".b
  position = 8
  width = height = color_type = nil
  compressed = +""
  while position < data.size
    length = data[position, 4].unpack1("N")
    type = data[position + 4, 4]
    chunk = data[position + 8, length]
    case type
    when "IHDR"
      width, height, depth, color_type, _, _, interlace = chunk.unpack("NNCCCCC")
      raise "unsupported PNG (depth #{depth}, interlace #{interlace})" unless depth == 8 && interlace == 0
    when "IDAT" then compressed << chunk
    when "IEND" then break
    end
    position += 12 + length
  end
  channels = {2 => 3, 6 => 4}.fetch(color_type) { raise "unsupported PNG color type #{color_type}" }
  raw = Zlib::Inflate.inflate(compressed).bytes
  stride = width * channels
  previous = Array.new(stride, 0)
  gray = Array.new(width * height, 0)
  height.times do |y|
    filter = raw[y * (stride + 1)]
    line = raw[y * (stride + 1) + 1, stride]
    stride.times do |i|
      left = i >= channels ? line[i - channels] : 0
      up = previous[i]
      up_left = i >= channels ? previous[i - channels] : 0
      line[i] = (line[i] + case filter
        when 0 then 0
        when 1 then left
        when 2 then up
        when 3 then (left + up) / 2
        when 4
          estimate = left + up - up_left
          distances = [(estimate - left).abs, (estimate - up).abs, (estimate - up_left).abs]
          distances[0] <= distances[1] && distances[0] <= distances[2] ? left : (distances[1] <= distances[2] ? up : up_left)
        else raise "bad PNG filter #{filter}"
        end) & 0xff
    end
    width.times { |x| gray[y * width + x] = line[x * channels, 3].sum / 3 }
    previous = line
  end
  [width, height, gray]
end

# Inked pixels: coverage of at least half.
def ink_points(coverage)
  coverage.each_index.select { |index| coverage[index] >= 128 }
end

# Distance in pixels from every pixel to the nearest inked one (chamfer 3-4,
# divided by 3, close to Euclidean for these small distances).
def distance_field(points)
  far = 1 << 20
  field = Array.new(ICON_PX * ICON_PX, far)
  points.each { |index| field[index] = 0 }
  ICON_PX.times do |y|
    ICON_PX.times do |x|
      index = y * ICON_PX + x
      best = field[index]
      best = [best, field[index - 1] + 3].min if x > 0
      best = [best, field[index - ICON_PX] + 3].min if y > 0
      best = [best, field[index - ICON_PX - 1] + 4].min if x > 0 && y > 0
      best = [best, field[index - ICON_PX + 1] + 4].min if x < ICON_PX - 1 && y > 0
      field[index] = best
    end
  end
  (ICON_PX - 1).downto(0) do |y|
    (ICON_PX - 1).downto(0) do |x|
      index = y * ICON_PX + x
      best = field[index]
      best = [best, field[index + 1] + 3].min if x < ICON_PX - 1
      best = [best, field[index + ICON_PX] + 3].min if y < ICON_PX - 1
      best = [best, field[index + ICON_PX + 1] + 4].min if x < ICON_PX - 1 && y < ICON_PX - 1
      best = [best, field[index + ICON_PX - 1] + 4].min if x > 0 && y < ICON_PX - 1
      field[index] = best
    end
  end
  field.map { |value| value / 3.0 }
end

# Edge pixels: inked pixels with an uninked 4-neighbor (or on the border).
def edge_points(coverage)
  ink_points(coverage).select do |index|
    x = index % ICON_PX
    y = index / ICON_PX
    x.zero? || y.zero? || x == ICON_PX - 1 || y == ICON_PX - 1 ||
      coverage[index - 1] < 128 || coverage[index + 1] < 128 ||
      coverage[index - ICON_PX] < 128 || coverage[index + ICON_PX] < 128
  end
end

def compare(web, native)
  web_edges = edge_points(web)
  native_edges = edge_points(native)
  web_field = distance_field(web_edges)
  native_field = distance_field(native_edges)
  distance = [web_edges.map { |i| native_field[i] }.max || 0, native_edges.map { |i| web_field[i] }.max || 0].max
  web_ink = ink_points(web)
  native_ink = ink_points(native)
  union = (web_ink | native_ink).size
  overlap = union.zero? ? 1.0 : (web_ink & native_ink).size.to_f / union
  [distance, overlap]
end

page_width, _page_height, page = read_png(screenshot)
web_masks = cells.each_with_index.map do |(name, filled), index|
  left = (index % COLUMNS) * CELL_PX + OFFSET_PX
  top = (index / COLUMNS) * CELL_PX + OFFSET_PX
  [[name, filled], Array.new(ICON_PX * ICON_PX) { |i| 255 - page[(top + i / ICON_PX) * page_width + left + i % ICON_PX] }]
end.to_h

def native_mask(dir, name, filled)
  File.binread(File.join(dir, "#{name}#{filled ? ".filled" : ""}.mask")).bytes
end

results = %w[plain flipped-host].flat_map do |mode|
  cells.map do |name, filled|
    distance, overlap = compare(web_masks[[name, filled]], native_mask(native_dirs[mode], name, filled))
    {mode: mode, name: name, filled: filled, distance_pt: (distance / SCALE).round(3), overlap: overlap.round(4),
     pass: distance <= TOLERANCE_PX}
  end
end

# The self-check: a renderer with no cut-outs must fail where cut-outs exist.
MUST_CATCH = %w[success warning info question note]
missed = MUST_CATCH.select do |name|
  distance, _ = compare(web_masks[[name, true]], native_mask(native_dirs["no-cutouts"], name, true))
  distance <= TOLERANCE_PX
end

File.write(File.join(out_dir, "results.json"), JSON.pretty_generate(results))
failures = results.reject { |result| result[:pass] }
worst = results.max_by { |result| result[:distance_pt] }
puts "icons: #{names.size}, renders compared: #{results.size} (web against native, y-up and flipped hosts)"
puts "largest edge distance: #{worst[:distance_pt]} pt (#{worst[:name]}#{worst[:filled] ? ", filled" : ""}, #{worst[:mode]}); limit 1 pt"
puts "lowest overlap: #{results.map { |result| result[:overlap] }.min}"
failures.each { |result| puts "FAIL #{result[:mode]} #{result[:name]}#{result[:filled] ? " (filled)" : ""}: #{result[:distance_pt]} pt" }
if missed.empty?
  puts "self-check: a renderer without filled cut-outs fails for #{MUST_CATCH.join(", ")}, as it must"
else
  puts "SELF-CHECK FAIL: the broken renderer passed for #{missed.join(", ")}"
end
ok = failures.empty? && missed.empty?
puts ok ? "PASS" : "FAIL"
exit(ok ? 0 : 1)
