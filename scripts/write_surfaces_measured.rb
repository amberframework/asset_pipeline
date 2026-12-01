# Writes the gate numbers the surfaces catalog pages (BUILD_PLAN C5) print,
# from one tap-latency lane log (make test-latency-macos on m4-mini-01):
#
#   /usr/bin/ruby scripts/write_surfaces_measured.rb LANE_LOG HEAD_SHA
#
# It writes two files to docs/web-design-system/catalog/effects/:
#
# - surfaces-lane-<sha8>.md, the excerpt of the log the numbers come from: the
#   gate table rows of the four effect rows (40-row and 120-row screens), the
#   plain press row's known failures, every gate the run crossed, the pardons
#   and the lane's verdict line. The pages link to it.
# - surfaces-measured.json, read by
#   UI::ValidationScenes::SurfacesCatalogPage (MeasuredRun):
#
#     {
#       "commit": "bb7e3887",            # the lane's head, 8 characters
#       "runner": "m4-mini-01",          # from the log's cluster-pool line
#       "lane_result": "FAIL (1 of 385 gates crossed; ...)",
#       "excerpt": "surfaces-lane-bb7e3887.md",  # beside the JSON
#       "list_of_crossed_gates": [       # every "gate crossed:" line
#         {"row": "toggle_failure", "gate": "input_queue_mean_ms",
#          "detail": "measured 6.0, slower than the baseline 1.7 (allowed <= 3.7)"}
#       ],
#       "plain_row": {                   # the press row on the same 40-row screen
#         "row": "press", "list_of_gates": [GATE, ...]   # its known failures only
#       },
#       "rows": {                        # one entry per effect lane row
#         "effect_08_frosted_material": {
#           "list_of_gates": [GATE, ...],      # the 40-row screen row
#           "list_of_gates_120": [GATE, ...]   # the effect_..._120 row
#         }
#       }
#     }
#
#   GATE is one row of the log's gate tables (| Row | Gate | Limit | Measured |
#   Baseline | Allowed while known | Status |):
#
#     {"gate": "first_mount_ms", "value": "96.6", "limit": "<= 50.0",
#      "baseline": "81.2", "allowed": "<= 102", "status": "known_failure"}
#
#   baseline and allowed are null when the log prints "n/a" or nothing.
#   status is pass, known_failure, now_passes (on the known-failures list but
#   passed this run), pardoned (one event over, passed on the re-run) or fail.
#
# After writing, regenerate the pages:
#   crystal-alpha run scripts/regenerate_surfaces_catalog.cr
require "json"

log_path, head_sha = ARGV
abort("usage: write_surfaces_measured.rb LANE_LOG HEAD_SHA") unless head_sha && File.file?(log_path)

OUT_DIRECTORY = File.expand_path("../docs/web-design-system/catalog/effects", __dir__)
EFFECT_ROWS = %w[effect_08_frosted_material effect_14_squircle_corners effect_43_background_patterns effect_45_face_crop_avatar].freeze
PLAIN_ROW = "press".freeze
STATUSES = {
  "PASS" => "pass", "KNOWN FAIL" => "known_failure", "NOW PASSES" => "now_passes",
  "PARDONED" => "pardoned", "FAIL" => "fail",
}.freeze

commit = head_sha[0, 8]
optional = ->(cell) { cell.empty? || cell == "n/a" ? nil : cell }
rows = EFFECT_ROWS.to_h { |row| [row, { "list_of_gates" => [], "list_of_gates_120" => [] }] }
plain_gates = []
crossed = []
runner = nil
lane_result = nil
excerpt = []

File.foreach(log_path) do |line|
  line = line.chomp
  cells = line.split("|").map(&:strip)
  if cells.size == 8 && line.start_with?("| ")
    row, gate, limit, value, baseline, allowed, status_text = cells[1..7]
    status = STATUSES[status_text]
    next unless status # the header and other tables

    entry = {
      "gate" => gate, "value" => value, "limit" => limit,
      "baseline" => optional.call(baseline), "allowed" => optional.call(allowed), "status" => status,
    }
    if (effect = EFFECT_ROWS.find { |name| row == name || row == "#{name}_120" })
      rows[effect][row.end_with?("_120") ? "list_of_gates_120" : "list_of_gates"] << entry
      excerpt << line
    elsif row == PLAIN_ROW && status == "known_failure"
      plain_gates << entry
      excerpt << line
    elsif status == "fail"
      excerpt << line
    end
  elsif (match = line.match(/\Agate crossed: (\S+) \/ (\S+): (.+)\z/))
    crossed << { "row" => match[1], "gate" => match[2], "detail" => match[3] }
    excerpt << line
  elsif line.start_with?("pardoned: ")
    excerpt << line
  elsif (match = line.match(/\Atap-latency lane: (.+)\z/))
    lane_result = match[1]
    excerpt << line
  elsif (match = line.match(/\Acluster-pool: .* on (\S+) in /))
    runner = match[1]
    excerpt << line
  end
end

missing = rows.select { |_row, entry| entry["list_of_gates"].empty? || entry["list_of_gates_120"].empty? }.keys
abort("no 40-row or 120-row gates for #{missing.join(', ')} in #{log_path}") unless missing.empty?
abort("no tap-latency lane verdict line in #{log_path}") unless lane_result
abort("no cluster-pool line naming the runner in #{log_path}") unless runner

excerpt_name = "surfaces-lane-#{commit}.md"
measured = {
  "commit" => commit, "runner" => runner, "lane_result" => lane_result, "excerpt" => excerpt_name,
  "list_of_crossed_gates" => crossed,
  "plain_row" => { "row" => PLAIN_ROW, "list_of_gates" => plain_gates },
  "rows" => rows,
}
File.write(File.join(OUT_DIRECTORY, "surfaces-measured.json"), JSON.pretty_generate(measured) + "\n")

table_lines, other_lines = excerpt.partition { |line| line.start_with?("| ") }
File.write(File.join(OUT_DIRECTORY, excerpt_name), <<~MARKDOWN)
  # Tap-latency lane at #{commit} on #{runner}: surfaces excerpt

  Lines copied from the lane log (make test-latency-macos) by
  `scripts/write_surfaces_measured.rb`: the four surfaces effect rows on the
  40-row and 120-row screens, the plain #{PLAIN_ROW} row's known failures,
  every failed gate, the pardons and the verdict.

  | Row | Gate | Limit | Measured | Baseline | Allowed while known | Status |
  |---|---|---|---|---|---|---|
  #{table_lines.join("\n")}

  ```
  #{other_lines.join("\n")}
  ```
MARKDOWN

rows.each do |row, entry|
  gates = entry["list_of_gates"] + entry["list_of_gates_120"]
  counts = gates.group_by { |gate| gate["status"] }.map { |status, group| "#{group.size} #{status}" }.join(", ")
  STDOUT.puts "#{row}: #{gates.size} gates (#{counts})"
end
STDOUT.puts "lane: #{lane_result} on #{runner}"
