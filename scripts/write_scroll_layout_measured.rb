# Writes the gate numbers the scroll and grid layout catalog pages
# (BUILD_PLAN C7) print, to
# docs/web-design-system/catalog/effects/scroll-layout-measured.json, read by
# UI::ValidationScenes::ScrollLayoutCatalogPage (MeasuredFile):
#
#   /usr/bin/ruby scripts/write_scroll_layout_measured.rb \
#     --web RESULT_JSON --web-source "web lane at <sha8>, Chrome for Testing <version>, <machine>" \
#     [--lane LANE_LOG --lane-source "tap-latency lane at <sha8> on <runner>"]
#
# RESULT_JSON is the scroll layout web lane's result.json
# (make test-latency-web-scroll-layout). LANE_LOG is a tap-latency lane log
# (make test-latency-macos); its gate table rows (| Row | Gate | Limit |
# Measured | Baseline | Allowed while known | Status |) for the C7 rows are
# copied. Either part may be given alone; the other is kept from the
# existing file.
#
# The file's shape:
#
#   {
#     "web":   {"effect-25-collapsing-header": {"source": "...", "list_of_gates": [GATE, ...]}, ...},
#     "macos": {"effect-25-collapsing-header": [{"source": "... effect_25_collapsing_header", "list_of_gates": [...]}, ...]}
#   }
#
#   GATE: {"gate": "main_thread_p95_ms", "value": "0.35", "limit": "<= 4", "passed": true}
#
# After writing, regenerate the pages:
#   crystal-alpha run scripts/regenerate_scroll_layout_catalog.cr
require "json"
require "optparse"

OUT_PATH = File.expand_path("../docs/web-design-system/catalog/effects/scroll-layout-measured.json", __dir__)
# Each catalog section, its web lane page and its tap-latency rows.
SECTIONS = {
  "effect-03-masonry" => { page: "03-masonry-grid", rows: %w[effect_03_masonry effect_03_masonry_120] },
  "effect-25-collapsing-header" => {
    page: "25-collapsing-header",
    rows: %w[effect_25_collapsing_header effect_25_collapsing_header_120 effect_00_visible_rows_scroll effect_00_visible_rows_scroll_120],
  },
  "effect-39-scroll-snap" => { page: "39-scroll-snap", rows: %w[effect_39_scroll_snap] },
  "effect-54-css-math" => { page: "54-css-math", rows: [] },
  "effect-69-scroll-padding" => { page: "69-scroll-padding", rows: %w[effect_69_scroll_padding] },
}.freeze
PASSING = ["PASS", "NOW PASSES", "PARDONED"].freeze

options = {}
OptionParser.new do |parser|
  parser.on("--web PATH") { |value| options[:web] = value }
  parser.on("--web-source TEXT") { |value| options[:web_source] = value }
  parser.on("--lane PATH") { |value| options[:lane] = value }
  parser.on("--lane-source TEXT") { |value| options[:lane_source] = value }
end.parse!(ARGV)
abort("pass --web and/or --lane") unless options[:web] || options[:lane]

measured = File.exist?(OUT_PATH) ? JSON.parse(File.read(OUT_PATH)) : { "web" => {}, "macos" => {} }

if (web_path = options[:web])
  source = options[:web_source] or abort("pass --web-source with --web")
  result = JSON.parse(File.read(web_path))
  SECTIONS.each do |section, entry|
    page = result.fetch("pages_by_name").fetch(entry[:page]) { abort("#{web_path} has no page #{entry[:page]}") }
    checks = page.fetch("checks_by_name")
    gates = [
      { "gate" => "main-thread time per refresh interval, p95 (ms)", "value" => page["main_thread_p95_ms"].to_s, "limit" => "<= 4", "passed" => page["main_thread_p95_ms"] <= 4 },
      { "gate" => "work stretches longer than one refresh interval", "value" => page["frames_over_refresh"].to_s, "limit" => "0", "passed" => page["frames_over_refresh"].zero? },
      { "gate" => "long animation frames", "value" => page["long_animation_frames"].to_s, "limit" => "0", "passed" => page["long_animation_frames"].zero? },
    ]
    unless checks.empty?
      passed = checks.count { |_name, value| value }
      gates << { "gate" => "layout checks", "value" => "#{passed} of #{checks.size}", "limit" => "all", "passed" => passed == checks.size }
    end
    measured["web"][section] = { "source" => source, "list_of_gates" => gates }
  end
end

if (lane_path = options[:lane])
  source = options[:lane_source] or abort("pass --lane-source with --lane")
  gates_by_row = Hash.new { |hash, key| hash[key] = [] }
  File.foreach(lane_path) do |line|
    next unless line.start_with?("| ")
    cells = line.chomp.split("|").map(&:strip)
    next unless cells.size == 8
    row, gate, limit, value, _baseline, _allowed, status = cells[1..7]
    next unless SECTIONS.values.any? { |entry| entry[:rows].include?(row) }
    gates_by_row[row] << { "gate" => gate, "value" => value, "limit" => limit, "passed" => PASSING.include?(status) }
  end
  SECTIONS.each do |section, entry|
    list_of_rows = entry[:rows].select { |row| gates_by_row.key?(row) }.map do |row|
      { "source" => "#{source}, row #{row}", "list_of_gates" => gates_by_row[row] }
    end
    measured["macos"][section] = list_of_rows unless list_of_rows.empty?
  end
end

File.write(OUT_PATH, JSON.pretty_generate(measured) + "\n")
measured.each { |lane, sections| STDOUT.puts "#{lane}: #{sections.keys.join(', ')}" }
