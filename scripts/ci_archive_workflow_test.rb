# frozen_string_literal: true

require "yaml"
require "minitest/autorun"

class ArchiveWorkflowTest < Minitest::Test
  def test_each_web_job_checks_linkage_with_the_upstream_digest_control
    jobs = YAML.safe_load(File.read(".github/workflows/core.yml"), aliases: true).fetch("jobs")
    %w[web web-macos].each do |job|
      steps = jobs.fetch(job).fetch("steps")
      versions = jobs.fetch(job).dig("strategy", "matrix", "include").map { |entry| entry.fetch("crystal_version") }
      assert_equal %w[1.19.0 1.22.3-incremental-12], versions
      floor, pair, suite, control, check = [
        'bash scripts/ci_crystal.sh "${{ matrix.crystal_version }}"', "bash scripts/install_archives.sh",
        "make test-web CRYSTAL=crystal SHARDS=shards", "bash scripts/ci_crystal.sh 1.22.3",
        "ruby scripts/check_default_require_linkage.rb"
      ].map do |command|
        matches = steps.select { |step| step["run"] == command }
        assert_equal 1, matches.size, "#{job} runs #{command} once"
        matches.first
      end
      assert_equal "matrix.crystal_version == '1.19.0'", floor["if"]
      assert_equal "matrix.crystal_version == '1.22.3-incremental-12'", pair["if"]
      assert_equal pair["if"], control["if"]
      assert_equal "crystal", check.dig("env", "CRYSTAL")
      refute suite.key?("if")
      refute check.key?("if")
      order = [floor, pair, suite, control, check]
      assert_equal order, steps.select { |step| order.include?(step) }
    end
  end
end
