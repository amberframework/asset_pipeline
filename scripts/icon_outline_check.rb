# Pixel check for the icon set: renders every icon on the web (the shipped
# sprite through <use>, in headless Chrome) and on macOS (the generated
# APSKIcons paths through APSKIconLayer), outline and filled, and checks that
# the two outlines agree within 1 pt.
#
# The measure is the symmetric Hausdorff distance between the two ink masks
# at 4 px per point: every inked pixel on one side must have an inked pixel on
# the other side within 4 px. Overlap (intersection over union) is printed too.
#
# Usage:
#   /usr/bin/ruby scripts/icon_outline_check.rb --chrome PATH [--chrome-sha256 HEX] [--out DIR]
#
# Pass the Chrome for Testing binary the web lane pins, with its sha256; a
# mismatch stops the check before anything runs. Exits nonzero when any icon
# is more than 1 pt apart.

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
if (expected = options[:chrome_sha256])
  actual = Digest::SHA256.file(chrome).hexdigest
  abort("Chrome sha256 mismatch: expected #{expected}, got #{actual}") unless actual == expected
end

out_dir = options[:out]
native_dir = File.join(out_dir, "native")
FileUtils.mkdir_p(native_dir)

names = File.read(File.join(ROOT, "public/icons/ap-icons.svg")).scan(/<symbol id="ap-icon-([a-z-]+)"/).flatten
cells = names.flat_map { |name| [[name, false], [name, true]] }

# 1. Native: build the renderer from the shipped Swift files and run it.
icons_dir = File.join(ROOT, "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Icons")
renderer = File.join(out_dir, "render_native")
system("swiftc", "-O", "-target", "arm64-apple-macosx13.0",
  File.join(icons_dir, "APSKIcons.swift"), File.join(icons_dir, "APSKIconLayer.swift"),
  File.join(__dir__, "icon_outline_check", "main.swift"), "-o", renderer, exception: true)
system(renderer, native_dir, ICON_PX.to_s, exception: true)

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

page_width, _page_height, page = read_png(screenshot)
results = cells.each_with_index.map do |(name, filled), index|
  left = (index % COLUMNS) * CELL_PX + OFFSET_PX
  top = (index / COLUMNS) * CELL_PX + OFFSET_PX
  web = Array.new(ICON_PX * ICON_PX) do |i|
    255 - page[(top + i / ICON_PX) * page_width + left + i % ICON_PX]
  end
  native = File.binread(File.join(native_dir, "#{name}#{filled ? ".filled" : ""}.mask")).bytes
  web_points = ink_points(web)
  native_points = ink_points(native)
  web_field = distance_field(web_points)
  native_field = distance_field(native_points)
  distance = [web_points.map { |i| native_field[i] }.max || 0, native_points.map { |i| web_field[i] }.max || 0].max
  union = (web_points | native_points).size
  overlap = union.zero? ? 1.0 : (web_points & native_points).size.to_f / union
  {name: name, filled: filled, distance_pt: (distance / SCALE).round(3), overlap: overlap.round(4),
   pass: distance <= TOLERANCE_PX}
end

File.write(File.join(out_dir, "results.json"), JSON.pretty_generate(results))
failures = results.reject { |result| result[:pass] }
worst = results.max_by { |result| result[:distance_pt] }
puts "icons: #{names.size}, renders compared: #{results.size}"
puts "largest outline distance: #{worst[:distance_pt]} pt (#{worst[:name]}#{worst[:filled] ? ", filled" : ""}); limit 1 pt"
puts "lowest overlap: #{results.map { |result| result[:overlap] }.min}"
failures.each { |result| puts "FAIL #{result[:name]}#{result[:filled] ? " (filled)" : ""}: #{result[:distance_pt]} pt" }
puts failures.empty? ? "PASS" : "FAIL: #{failures.size} renders over 1 pt"
exit(failures.empty? ? 0 : 1)
