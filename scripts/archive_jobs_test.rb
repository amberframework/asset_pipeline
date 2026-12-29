# frozen_string_literal: true

require "yaml"

def verify_archive_jobs(expected)
  actual = {}
  Dir[".github/workflows/*.yml"].sort.each do |file|
    jobs = YAML.safe_load(File.read(file), aliases: true).fetch("jobs")
    jobs.each do |job, definition|
      steps = definition.fetch("steps", [])
      index = steps.each_index.select do |i|
        steps[i]["run"].to_s.lines.any? { |line| line.strip == "bash scripts/install_archives.sh" }
      end
      next if index.empty?
      name = "#{File.basename(file)} #{job}"
      raise "more than one installer for #{name}" unless index.size == 1
      first_use = steps.index do |step|
        step["run"].to_s.match?(/(?:^|\s)(?:make dependencies|minecart install|shards install|ruby scripts\/check_install_set\.rb|crystal(?:-alpha)? (?:spec|build|docs))\b/)
      end
      raise "late install for #{name}" if first_use && first_use < index.first
      actual[name] = true
    end
  end
  raise "archive job roster differs: #{expected - actual.keys}, #{actual.keys - expected}" unless expected.sort == actual.keys.sort
  puts "Archive job roster passed for #{actual.size} jobs"
end
verify_archive_jobs([
  'core.yml web',
  'core.yml web-macos',
  'core.yml lock-checksums',
  'core.yml webmcp',
  'coverage.yml coverage',
  'initiative-cross-platform-ui.yml lint',
  'initiative-cross-platform-ui.yml test-web-linux',
  'initiative-cross-platform-ui.yml test-web-macos',
  'initiative-cross-platform-ui.yml test-macos',
  'initiative-cross-platform-ui.yml build-web',
  'initiative-cross-platform-ui.yml build-macos',
  'initiative-cross-platform-ui.yml build-ios',
  'initiative-cross-platform-ui.yml audit-web',
  'initiative-cross-platform-ui.yml audit-macos',
  'initiative-cross-platform-ui.yml audit-ios',
  'install-set.yml install-set',
  'static_docs.yml build',
  'tap-latency-macos.yml tap-latency-macos',
])
