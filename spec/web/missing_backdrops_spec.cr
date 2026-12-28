require "./spec_helper"
require "file_utils"
require "../../samples/cross_platform/macos_host/backdrop_file"

# The validation backdrops are build output (issue #244). A capture made without
# them looks finished and shows the wrong picture, so both runners stop and name
# the command that makes them.

private WORK_ROOT  = File.expand_path("../test_output/missing_backdrops", __DIR__)
private IOS_RUNNER = File.expand_path("../../scripts/run_ios_hig_tests.sh", __DIR__)
private VALIDATION = ".claude/skills/apple-platform-guide/validation"

# "sheets" names a backdrop, "buttons" does not, and "maps" is not listed.
private WORKLIST_JSON = <<-JSON
  {"pages": [
    {"slug": "sheets", "role": "component", "backdrop": "sheet"},
    {"slug": "buttons", "role": "component", "backdrop": null}
  ]}
  JSON
private LIST_OF_SLUGS      = ["sheets", "buttons", "maps"]
private LIST_OF_FILE_NAMES = ["sheet-macos-light.png", "sheet-light.png", "sheet-dark.png", "menu-light.png", "generate_backdrops.py"]

private def fresh_directory(name : String) : String
  directory = File.join(WORK_ROOT, name)
  FileUtils.rm_rf(directory)
  FileUtils.mkdir_p(directory)
  directory
end

# What the rule says in plain words: a page without a backdrop needs no picture;
# a page with one needs the generated set, and takes the macOS picture first.
private def expected_answer(slug : String, appearance : String, files : Array(String)) : String?
  return nil unless slug == "sheets"
  return "stop" if files.none?(&.ends_with?(".png"))
  return "sheet-macos-light.png" if appearance == "light" && files.includes?("sheet-macos-light.png")
  own_name = "sheet-#{appearance}.png"
  files.includes?(own_name) ? own_name : nil
end

describe BackdropFile do
  it "answers by the rule for every page, appearance and set of files" do
    worklist = BackdropFile::Worklist.from_json(WORKLIST_JSON)
    directory = fresh_directory("walk")
    cases = 0

    (0..LIST_OF_FILE_NAMES.size).each do |count|
      LIST_OF_FILE_NAMES.each_combination(count) do |files|
        files.each { |name| File.touch(File.join(directory, name)) }
        LIST_OF_SLUGS.each do |slug|
          ["light", "dark"].each do |appearance|
            answer = begin
              BackdropFile.path_for(slug, appearance, worklist, directory).try { |path| File.basename(path) }
            rescue BackdropFile::NotGenerated
              "stop"
            end
            {slug, appearance, files, answer}.should eq({slug, appearance, files, expected_answer(slug, appearance, files)})
            cases += 1
          end
        end
        files.each { |name| File.delete(File.join(directory, name)) }
      end
    end

    cases.should eq(192)
  end

  it "names the folder and the command when no backdrop is generated" do
    directory = fresh_directory("message")
    worklist = BackdropFile::Worklist.from_json(WORKLIST_JSON)
    error = expect_raises(BackdropFile::NotGenerated) { BackdropFile.path_for("sheets", "light", worklist, directory) }
    error.message.should eq("no backdrops in #{directory}; run: python3 #{directory}/generate_backdrops.py")
  end
end

describe "scripts/run_ios_hig_tests.sh" do
  no_xcode = "Homebrew required to auto-install xcodegen"

  it "stops before it needs Xcode when a chosen page has no generated backdrop" do
    root = prepare_ios_runner
    message = "no backdrops in #{root}/#{VALIDATION}/backdrops; run: python3 #{root}/#{VALIDATION}/backdrops/generate_backdrops.py"
    run_ios_runner(root, ["--only", "sheets"]).should contain(message)
    run_ios_runner(root, [] of String).should contain(message)
  end

  it "goes on for a page without a backdrop, a generated set, or a picture the caller names" do
    root = prepare_ios_runner
    run_ios_runner(root, ["--only", "buttons"]).should contain(no_xcode)
    run_ios_runner(root, ["--only", "sheets"], {"HIG_BACKDROP_PATH" => "/tmp/own.png"}).should contain(no_xcode)
    File.touch(File.join(root, VALIDATION, "backdrops/menu-light.png"))
    run_ios_runner(root, ["--only", "sheets"]).should contain(no_xcode)
  end
end

# Copies the runner into its own tree, with only the tools its first checks use.
# Without Homebrew and xcodegen, the next check after the backdrops ends the run.
private def prepare_ios_runner : String
  root = fresh_directory("ios")
  FileUtils.mkdir_p([File.join(root, "scripts"), File.join(root, "bin"), File.join(root, VALIDATION, "backdrops")])
  FileUtils.cp(IOS_RUNNER, File.join(root, "scripts/run_ios_hig_tests.sh"))
  File.write(File.join(root, VALIDATION, "worklist.json"), WORKLIST_JSON)
  ["dirname", "jq"].each do |tool|
    tool_path = Process.find_executable(tool)
    raise "#{tool} is needed to run this example" unless tool_path
    File.symlink(tool_path, File.join(root, "bin", tool))
  end
  root
end

private def run_ios_runner(root : String, arguments : Array(String), variables : Hash(String, String) = {} of String => String) : String
  error = IO::Memory.new
  status = Process.run("/bin/bash", [File.join(root, "scripts/run_ios_hig_tests.sh")] + arguments,
    env: {"PATH" => File.join(root, "bin"), "HIG_BACKDROP_PATH" => nil}.merge(variables), error: error)
  status.exit_code.should eq(1)
  error.to_s
end
