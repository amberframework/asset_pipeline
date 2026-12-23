require "minitest/autorun"
require "open3"
require "tmpdir"
require "yaml"
require_relative "../native_macos/latency/pet_tracker_latency"

class PetTrackerProofTest < Minitest::Test
  def test_workflow_runs_the_checkpoints_and_checks_the_pair_before_upload
    workflow = YAML.safe_load(File.read(".github/workflows/pet-tracker.yml"))
    steps = workflow.fetch("jobs").fetch("pet-tracker").fetch("steps")
    runs = steps.map { |step| step["run"].to_s }
    previous = -1
    ["capture.sh build", "PET_CAPTURE=", "capture.sh capture", "geometry.rb", "capture.sh film",
     "ci_ui_tools.sh ffmpeg", "compose.rb", "measure.rb"].each do |command|
      index = runs.index { |run| run.include?(command) }
      refute_nil index, "Missing proof command #{command}"
      assert_operator index, :>, previous
      assert_equal "!inputs.swiftkit", steps[index]["if"]
      refute steps[index]["continue-on-error"]
      previous = index
    end
    upload = steps.index { |step| step.dig("with", "name") == "pet-film" }
    assert_operator upload, :>, previous
    assert_includes steps[upload]["with"]["path"], "pet-results/*.mp4"
  end

  def test_geometry_requires_each_size_appearance_scale_and_chapter_once
    Dir.mktmpdir do |dir|
      screens = %w[01-empty 02-add-pet 03-list 04-detail-edit 05a-remove-confirm 05b-remove-after 06-full-form 07a-signin 07b-loading]
      {"mac" => %w[1280x820 900x640 1440x900], "iphone" => %w[393x852 375x667 402x874 440x956]}.each do |platform, sizes|
        rows = sizes.product(%w[true false], %w[true false], screens).map { |row| ([platform] + row + [1,0]).join(",") }
        report = File.join(dir, "#{platform}.csv")
        issues = File.join(dir, "#{platform}-issues.txt")
        header = "platform,size,large,dark,screen,nodes,violations"
        File.write(issues, "")
        File.write(report, ([header] + rows).join("\n"))
        check = -> { Open3.capture3(RbConfig.ruby, "samples/pet_tracker/geometry.rb", dir, platform) }
        out, err, status = check.call
        assert status.success?, err
        assert_equal "PASS #{platform} geometry (#{rows.size} checkpoints)\n", out
        File.write(issues, "Field outside window")
        _, err, status = check.call
        refute status.success?
        assert_equal "#{platform} geometry failed: Field outside window\n", err
        File.write(issues, "")
        File.write(report, ([header] + rows.drop(1)).join("\n"))
        _, err, status = check.call
        refute status.success?
        assert_equal "#{platform} geometry failed: expected #{rows.size} unique checkpoints\n", err
        File.write(report, ([header] + rows).join("\n").sub(/,1,0$/, ",1,1"))
        _, err, status = check.call
        refute status.success?
        assert_equal "#{platform} geometry failed: invalid counts for #{rows.first.split(",")[1,4].join(" ")}\n", err
      end
    end
  end

  def test_paired_measurement_requires_the_composed_movie
    Dir.mktmpdir do |dir|
      _, err, status = Open3.capture3(RbConfig.ruby, "samples/pet_tracker/measure.rb", dir, "--paired")
      refute status.success?
      assert_equal "Missing paired film: pet-tracker.mp4\n", err
    end
  end

  def test_paired_film_duration_includes_both_limits_and_requires_a_successful_probe
    with_clocks do |dir|
      probe = File.join(dir, "ffprobe")
      File.write(probe, <<~'RUBY')
        #!/usr/bin/env ruby
        duration = File.read(ARGV.last)
        puts duration
        exit 1 if duration == "unreadable"
      RUBY
      File.chmod(0755, probe)
      env = {"PATH" => "#{dir}:#{ENV.fetch('PATH')}"}
      invalid = "Expected paired video of 29 to 35 seconds: pet-tracker.mp4"
      expected = ["Paired video 29.000000 seconds", "Paired video 35.000000 seconds",
                  invalid, invalid, "Could not probe paired video: pet-tracker.mp4"]
      results = %w[29.000000 35.000000 28.999999 35.000001 unreadable].map do |duration|
        File.write(File.join(dir, "pet-tracker.mp4"), duration)
        out, err, status = Open3.capture3(env, RbConfig.ruby, "samples/pet_tracker/measure.rb", dir, "--paired")
        status.success? ? out.lines.first.chomp : err.strip
      end
      assert_equal expected, results
    end
  end

  def with_clocks
    Dir.mktmpdir do |dir|
      File.write("#{dir}/machine.txt", "fixture")
      %w[mac iphone].each do |platform|
        File.write("#{dir}/#{platform}-samples.csv", "0\n30\n")
        %w[display actions passes].each do |kind|
          data = case kind
                 when "display" then (0..1800).map { |i| i / 60.0 }
                 when "actions" then PetTrackerLatency::STORY.map { |t, event, page| [t,t,event,page].join(",") }
                 when "passes" then PetTrackerLatency::STORY.map { |t,| [t,t+0.001].join(",") }
                 end
          ["", "profile-"].each { |prefix| File.write("#{dir}/#{prefix}#{platform}-#{kind}.csv", data.join("\n")) }
        end
      end
      yield dir
    end
  end

  def test_real_measurement_rejects_one_nanosecond_over_and_missing_cues
    with_clocks do |dir|
      path = "#{dir}/iphone-actions.csv"
      original = File.read(path)
      {"0.1" => [], "0.100000001" => ["FAIL ready cue skew over 100 ms"], nil => ["FAIL Missing ready cue"]}.each do |delay, expected|
        File.write(path, delay ? original.sub("0,0,ready", "0,#{delay},ready") : original.lines.drop(1).join)
        out, err, status = Open3.capture3(RbConfig.ruby, "samples/pet_tracker/measure.rb", dir)
        assert_equal expected.empty?, status.success?, err
        assert_equal expected, out.lines.grep(/^FAIL/).map(&:chomp)
      end
    end
  end
end
