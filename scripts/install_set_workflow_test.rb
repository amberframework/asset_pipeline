# frozen_string_literal: true

require "digest"
require "json"
require "minitest/autorun"
require "open3"
require "tmpdir"
require "yaml"

class InstallSetWorkflowTest < Minitest::Test
  WORKFLOWS = File.expand_path("../.github/workflows", __dir__)
  SHA = "a" * 40
  GRANT = "grant=0.33.0@" + "b" * 40
  OTHER = "amber=2.0.0-beta.27@" + "c" * 40
  VERSION = "0.45.0"
  NOTES = "CHANGELOG.md"
  NEXT = "Released next: grant 0.33.0"
  CHANGELOG = "# Changelog\n\n## Unreleased\n\n- Later work\n\n## 0.45.0 (2026-12-30)\n\n#{NEXT}\n\n" \
              "### Fixed\n\n- A crash\n\n## 0.44.3 (2026-12-23)\n\nReleased next: grant 0.32.6\n"
  SECTION = "## 0.45.0 (2026-12-30)\n\n#{NEXT}\n\n### Fixed\n\n- A crash\n\n"

  def workflow
    YAML.safe_load(File.read("#{WORKFLOWS}/install-set.yml"))
  end

  def test_reviewed_checker
    file = File.join(__dir__, "check_install_set.rb")
    assert File.file?(file), "Missing #{file}"
    assert_equal "ab4e3f5f1bf07c5b71726a4fae81dcfcc80054fe680fed444024dfcd55c9828a",
                 Digest::SHA256.file(file).hexdigest
  end

  def test_ci_runs_this_suite
    ci = YAML.safe_load(File.read("#{WORKFLOWS}/core.yml"), aliases: true)
    job = ci.fetch("jobs").fetch("lock-checksums")
    refute job.key?("if")
    step = {"name" => "Test the install set check and its workflow",
            "run" => "ruby scripts/check_install_set_test.rb\nruby scripts/install_set_workflow_test.rb\n"}
    assert_equal 1, job.fetch("steps").count(step)
  end

  def test_complete_workflow
    shell = <<~'BASH'
      if [[ ! -f CHANGELOG.md ]]; then
        echo "Missing release notes: CHANGELOG.md" | tee -a "$GITHUB_STEP_SUMMARY" >&2
        exit 1
      fi
      version=$(ruby -ryaml -e 'puts YAML.safe_load(File.read("shard.yml")).fetch("version")')
      notes="$RUNNER_TEMP/release-notes.md"
      # Only this release's own section counts; an older one may name an older companion.
      ruby - "$version" "$notes" <<'RUBY' 2>&1 | tee -a "$GITHUB_STEP_SUMMARY" >&2
      version, notes = ARGV
      heading = "## #{version} ("
      sections = File.read("CHANGELOG.md", encoding: "UTF-8").split(/^(?=##[ \t])/)
      sections.select! { |section| section.start_with?(heading) }
      abort "Expected one section \"#{heading}\" in CHANGELOG.md, found #{sections.size}" unless sections.size == 1
      File.write(notes, sections.first)
      RUBY
      IFS=' ' read -r -a entries <<< "$FOLLOWS"
      if [[ "$FOLLOWS" == *$'\n'* || ${#entries[@]} -gt 2 ]]; then
        echo "Expected up to two space-separated follows entries" | tee -a "$GITHUB_STEP_SUMMARY" >&2
        exit 2
      fi
      args=(--library asset_pipeline --commit "$GITHUB_SHA" --notes "$notes")
      for entry in "${entries[@]}"; do
        args+=(--follows "$entry")
      done
      ruby scripts/check_install_set.rb "${args[@]}" >> "$GITHUB_STEP_SUMMARY" 2>&1
    BASH
    expected = {
      "name" => "Install set",
      "on" => {
        "push" => {"branches" => ["release/**"], "tags" => ["**"]},
        "workflow_dispatch" => {"inputs" => {"follows" => {
          "description" => "One or two LIB=VERSION@SHA entries separated by a space",
          "type" => "string", "required" => false, "default" => ""
        }}}
      },
      "permissions" => {"contents" => "read"},
      "jobs" => {"install-set" => {
        "name" => "Installs beside the newest releases",
        "runs-on" => "ubuntu-24.04", "timeout-minutes" => 20,
        "steps" => [
          {"uses" => "actions/checkout@11d5960a326750d5838078e36cf38b85af677262", "with" => {"persist-credentials" => false}},
          {"name" => "Install verified crystal-alpha and Minecart", "run" => "bash scripts/install_archives.sh"},
          {"name" => "Check the install set", "shell" => "bash",
           "env" => {"GH_TOKEN" => "${{ github.token }}", "FOLLOWS" => "${{ inputs.follows }}"},
           "run" => shell}
        ]
      }}
    }
    assert_equal expected, workflow
  end

  def run_step(version: VERSION, changelog: CHANGELOG, directory: nil, follows: "", code: 0)
    shell = workflow.fetch("jobs").fetch("install-set").fetch("steps").last.fetch("run")
    Dir.mktmpdir("install set") do |dir|
      Dir.mkdir("#{dir}/scripts")
      File.write("#{dir}/shard.yml", "name: asset_pipeline\nversion: #{version}\n")
      File.write("#{dir}/#{NOTES}", changelog) if changelog
      Dir.mkdir("#{dir}/#{directory}") if directory
      File.write("#{dir}/scripts/check_install_set.rb", <<~'RUBY')
        require "json"
        File.write("argv", JSON.generate(ARGV))
        File.write("section", File.read(ARGV.fetch(5)))
        puts "# Install set report"
        exit Integer(ENV.fetch("CODE"))
      RUBY
      Dir.mkdir("#{dir}/runner temp")
      summary = "#{dir}/job summary"
      File.write(summary, "Earlier output\n")
      env = {"PATH" => "#{File.dirname(RbConfig.ruby)}:#{ENV.fetch('PATH')}", "GITHUB_SHA" => SHA,
             "RUNNER_TEMP" => "#{dir}/runner temp",
             "GITHUB_STEP_SUMMARY" => summary, "FOLLOWS" => follows, "CODE" => code.to_s}
      output, status = Open3.capture2e(env, "bash", "--noprofile", "--norc", "-eo", "pipefail",
                                      "-c", shell, chdir: dir)
      refute File.exist?("#{dir}/injected")
      argv = JSON.parse(File.read("#{dir}/argv").sub("#{dir}/runner temp", "TEMP")) if File.exist?("#{dir}/argv")
      @section = File.exist?("#{dir}/section") ? File.read("#{dir}/section") : nil
      [status.exitstatus, output, File.read(summary), argv]
    end
  end

  def test_arguments_status_and_summary
    cases = [[[], 0], [[GRANT], 1], [[OTHER, GRANT], 2], [[GRANT, OTHER], 0],
             [['$(touch${IFS}injected);*'], 2], [["*"], 2], [['a\b'], 2]]
    cases.each do |entries, code|
      args = ["--library", "asset_pipeline", "--commit", SHA, "--notes", "TEMP/release-notes.md"]
      entries.each { |entry| args.push("--follows", entry) }
      assert_equal [code, "", "Earlier output\n# Install set report\n", args],
                   run_step(follows: entries.join(" "), code: code)
      assert_equal SECTION, @section
    end
  end

  # The checker gets the section of the version in shard.yml and nothing of its neighbors.
  def test_section_of_this_release
    before, after = CHANGELOG.split(SECTION)
    last = "## 0.44.3 (2026-12-23)\n\nReleased next: grant 0.32.6\n"
    [[VERSION, CHANGELOG, SECTION], ["0.44.3", CHANGELOG, last], [VERSION, SECTION, SECTION],
     [VERSION, before + "## 0.45.0 (2026-12-30)\n" + after, "## 0.45.0 (2026-12-30)\n"],
     [VERSION, before + SECTION + after.sub("## ", "##\t"), SECTION],
     [VERSION, before + SECTION.sub("A crash", "A crash – really"), SECTION.sub("A crash", "A crash – really")]].each do |version, text, section|
      assert_equal 0, run_step(version: version, changelog: text).first
      assert_equal section, @section
    end
  end

  def test_missing_or_repeated_section_stops_before_the_checker
    [["0.46.0", CHANGELOG, 0], ["0.45.00", CHANGELOG, 0], ["0.45.", CHANGELOG, 0], [VERSION, "", 0], [VERSION, CHANGELOG.sub("## 0.45.0", "### 0.45.0"), 0],
     [VERSION, CHANGELOG.sub("## 0.45.0", " ## 0.45.0"), 0], [VERSION, CHANGELOG.sub("0.45.0 (", "0.45.0-rc.1 ("), 0],
     [VERSION, CHANGELOG + SECTION, 2]].each do |version, text, found|
      message = "Expected one section \"## #{version} (\" in CHANGELOG.md, found #{found}\n"
      assert_equal [1, message, "Earlier output\n#{message}", nil], run_step(version: version, changelog: text)
    end
  end

  def test_missing_notes_stops_before_the_checker
    message = "Missing release notes: #{NOTES}\n"
    assert_equal [1, message, "Earlier output\n#{message}", nil], run_step(changelog: nil)
  end

  def test_directory_in_place_of_notes_stops_before_the_checker
    message = "Missing release notes: #{NOTES}\n"
    assert_equal [1, message, "Earlier output\n#{message}", nil], run_step(changelog: nil, directory: NOTES)
  end

  def test_extra_or_multiline_entries_stop_before_the_checker
    message = "Expected up to two space-separated follows entries\n"
    ["#{GRANT} #{OTHER} extra", "#{GRANT}\n#{OTHER}"].each do |input|
      assert_equal [2, message, "Earlier output\n#{message}", nil], run_step(follows: input)
    end
  end
end
