require "./spec_helper"
require "file_utils"
require "../../samples/cross_platform/macos_host/backdrop_file"

# The validation backdrops are build output (issue #244). A capture made without
# them looks finished and shows the wrong picture, so both runners stop and name
# the command that makes them.

private WORK_ROOT        = File.expand_path("../test_output/missing_backdrops", __DIR__)
private SCRIPTS          = File.expand_path("../../scripts", __DIR__)
private VALIDATION       = ".claude/skills/apple-platform-guide/validation"
private SHIPPED_WORKLIST = File.expand_path("../../#{VALIDATION}/worklist.json", __DIR__)

# "sheets" names a backdrop, "buttons" and "icons" do not, and "maps" is not
# listed. A run of every page takes components, so it leaves "panels" out.
private WORKLIST_JSON = <<-JSON
  {"pages": [
    {"slug": "sheets", "role": "component", "backdrop": "sheet"},
    {"slug": "buttons", "role": "component", "backdrop": null},
    {"slug": "icons", "role": "component", "backdrop": ""},
    {"slug": "menus", "role": "component"}
  ]}
  JSON
private NO_NAMED_BACKDROP_JSON = <<-JSON
  {"pages": [
    {"slug": "buttons", "role": "component", "backdrop": null},
    {"slug": "icons", "role": "component", "backdrop": ""},
    {"slug": "menus", "role": "component"},
    {"slug": "panels", "role": "foundation", "backdrop": "sheet"}
  ]}
  JSON
private EMPTY_WORKLIST_JSON = %({"pages": []})

private alias Rule = BackdropFile::Rule

private MAC_LIGHT = "sheet-macos-light.png"
private MAC_DARK  = "sheet-macos-dark.png"
private LIGHT     = "sheet-light.png"
private DARK      = "sheet-dark.png"
private IOS_LIGHT = "sheet-ios-light.png"
private OTHER     = "menu-light.png"

private NO_PICTURES      = [] of String
private LIST_OF_PICTURES = [MAC_LIGHT, MAC_DARK, LIGHT, DARK, IOS_LIGHT, OTHER]

# The answers written out by hand. They hold the declaration itself to its words.
private LIST_OF_LITERAL_CASES = [
  {"sheet", "light", LIST_OF_PICTURES, Rule::MacosPictureFirst, MAC_LIGHT},
  {"sheet", "dark", LIST_OF_PICTURES, Rule::MacosPictureFirst, MAC_DARK},
  {"sheet", "light", [LIGHT, DARK, MAC_DARK], Rule::SharedPictureNext, LIGHT},
  {"sheet", "dark", [LIGHT, DARK, MAC_LIGHT], Rule::SharedPictureNext, DARK},
  {"sheet", "light", [MAC_DARK, DARK, IOS_LIGHT, OTHER], Rule::AppearanceNotMade, nil},
  {"sheet", "dark", [MAC_LIGHT, LIGHT], Rule::AppearanceNotMade, nil},
  {"sheet", "", LIST_OF_PICTURES, Rule::AppearanceNotMade, nil},
  {"sheet", "sepia", LIST_OF_PICTURES, Rule::AppearanceNotMade, nil},
  {"sheet", "light", NO_PICTURES, Rule::NothingGenerated, nil},
  {"sheet", "dark", NO_PICTURES, Rule::NothingGenerated, nil},
  {nil, "light", NO_PICTURES, Rule::NoBackdropNamed, nil},
  {"", "dark", NO_PICTURES, Rule::NoBackdropNamed, nil},
  {"", "light", LIST_OF_PICTURES + ["-light.png", "-macos-light.png"], Rule::NoBackdropNamed, nil},
]

private def fresh_directory(name : String) : String
  directory = File.join(WORK_ROOT, name)
  FileUtils.rm_rf(directory)
  FileUtils.mkdir_p(directory)
  directory
end

# The answer by the declared rules and their declared order.
private def expected_decision(stem : String?, appearance : String, pictures : Array(String)) : BackdropFile::Decision
  return BackdropFile::Decision.new(Rule::NoBackdropNamed) if stem.nil? || stem == ""
  return BackdropFile::Decision.new(Rule::NothingGenerated) if pictures.empty?
  preference = BackdropFile::LIST_OF_PREFERENCES.find { |declared| pictures.includes?(declared.file_name(stem, appearance)) }
  return BackdropFile::Decision.new(Rule::AppearanceNotMade) unless preference
  BackdropFile::Decision.new(preference.rule, preference.file_name(stem, appearance))
end

private def check_decision(stem : String?, appearance : String, pictures : Array(String), expected : BackdropFile::Decision) : Nil
  decision = BackdropFile.decide(stem, appearance, pictures)
  return if decision == expected
  fail "broken rule: #{expected.rule.in_plain_words}\n" \
       "backdrop #{stem.inspect}, appearance #{appearance.inspect}, pictures #{pictures}\n" \
       "expected #{expected.file_name.inspect} by #{expected.rule}, got #{decision.file_name.inspect} by #{decision.rule}"
end

private def prepare_showcase(worklist_json : String, pictures : Array(String)) : {String, String}
  root = fresh_directory("showcase [1]")
  directory = File.join(root, "backdrops")
  FileUtils.mkdir_p(directory)
  pictures.each { |name| File.touch(File.join(directory, name)) }
  worklist_path = File.join(root, "worklist.json")
  File.write(worklist_path, worklist_json)
  {worklist_path, directory}
end

private def not_generated_message(directory : String) : String
  "no backdrops in #{directory}; run: python3 #{directory}/generate_backdrops.py"
end

describe BackdropFile do
  after_all { FileUtils.rm_rf(WORK_ROOT) }

  describe "the choice of a picture" do
    it "gives the answers written out by hand" do
      LIST_OF_LITERAL_CASES.each do |stem, appearance, pictures, rule, file_name|
        BackdropFile.decide(stem, appearance, pictures).should eq(BackdropFile::Decision.new(rule, file_name))
      end
    end

    context "at the boundary: one picture of the named backdrop" do
      it "returns that picture" do
        BackdropFile.decide("sheet", "light", [LIGHT]).should eq(BackdropFile::Decision.new(Rule::SharedPictureNext, LIGHT))
      end
    end

    context "just past the boundary: no picture at all" do
      it "asks to generate them" do
        BackdropFile.decide("sheet", "light", NO_PICTURES).should eq(BackdropFile::Decision.new(Rule::NothingGenerated))
      end
    end

    it "follows the declared rules for every backdrop, appearance and set of pictures" do
      cases = 0_u16
      (0..LIST_OF_PICTURES.size).each do |count|
        LIST_OF_PICTURES.each_combination(count) do |pictures|
          [nil, "", "sheet", "menu"].each do |stem|
            ["light", "dark", "", "sepia"].each do |appearance|
              check_decision(stem, appearance, pictures, expected_decision(stem, appearance, pictures))
              cases += 1
            end
          end
        end
      end
      cases.should eq(1024)
    end
  end

  describe ".path_for" do
    it "returns the path of the macOS picture, then of the shared one" do
      worklist_path, directory = prepare_showcase(WORKLIST_JSON, [MAC_DARK, DARK, LIGHT])
      BackdropFile.path_for("sheets", "dark", worklist_path, directory).should eq("#{directory}/sheet-macos-dark.png")
      BackdropFile.path_for("sheets", "light", worklist_path, directory).should eq("#{directory}/sheet-light.png")
    end

    it "returns nil for an empty or unknown appearance of a generated set" do
      worklist_path, directory = prepare_showcase(WORKLIST_JSON, LIST_OF_PICTURES)
      BackdropFile.path_for("sheets", "", worklist_path, directory).should be_nil
      BackdropFile.path_for("sheets", "sepia", worklist_path, directory).should be_nil
    end

    it "returns nil without pictures for a page that needs none" do
      worklist_path, directory = prepare_showcase(WORKLIST_JSON, NO_PICTURES)
      # A null backdrop, an empty one, no such field, an empty slug and one that is not listed.
      ["buttons", "icons", "menus", "", "maps"].each do |slug|
        BackdropFile.path_for(slug, "light", worklist_path, directory).should be_nil
      end
    end

    it "returns nil for a worklist without pages" do
      worklist_path, directory = prepare_showcase(EMPTY_WORKLIST_JSON, NO_PICTURES)
      BackdropFile.path_for("sheets", "light", worklist_path, directory).should be_nil
    end

    context "at the boundary: one picture is generated" do
      it "returns its path" do
        worklist_path, directory = prepare_showcase(WORKLIST_JSON, [LIGHT])
        BackdropFile.path_for("sheets", "light", worklist_path, directory).should eq("#{directory}/sheet-light.png")
      end
    end

    context "just past the boundary: no picture is generated" do
      it "names the folder and the command" do
        worklist_path, directory = prepare_showcase(WORKLIST_JSON, ["generate_backdrops.py"])
        error = expect_raises(BackdropFile::NotGenerated) { BackdropFile.path_for("sheets", "light", worklist_path, directory) }
        error.message.should eq(not_generated_message(directory))
      end
    end

    it "names the folder and the command when the folder is missing" do
      worklist_path, directory = prepare_showcase(WORKLIST_JSON, NO_PICTURES)
      FileUtils.rm_rf(directory)
      error = expect_raises(BackdropFile::NotGenerated) { BackdropFile.path_for("sheets", "light", worklist_path, directory) }
      error.message.should eq(not_generated_message(directory))
    end

    it "names the worklist when it is missing" do
      worklist_path, directory = prepare_showcase(WORKLIST_JSON, LIST_OF_PICTURES)
      File.delete(worklist_path)
      error = expect_raises(BackdropFile::WorklistMissing) { BackdropFile.path_for("sheets", "light", worklist_path, directory) }
      error.message.should eq("Worklist not found: #{worklist_path}")
    end

    it "refuses a worklist without its list of pages" do
      worklist_path, directory = prepare_showcase("{}", LIST_OF_PICTURES)
      expect_raises(JSON::SerializableError, "Missing JSON attribute: pages") do
        BackdropFile.path_for("sheets", "light", worklist_path, directory)
      end
    end

    it "takes the caller's picture, and reads an empty one as none" do
      worklist_path, directory = prepare_showcase(WORKLIST_JSON, NO_PICTURES)
      BackdropFile.path_for("sheets", "light", worklist_path, directory, callers_picture: "/tmp/own.png").should eq("/tmp/own.png")
      error = expect_raises(BackdropFile::NotGenerated) do
        BackdropFile.path_for("sheets", "light", worklist_path, directory, callers_picture: "")
      end
      error.message.should eq(not_generated_message(directory))
    end

    it "reads the worklist this repository ships" do
      directory = fresh_directory("shipped")
      error = expect_raises(BackdropFile::NotGenerated) { BackdropFile.path_for("sheets", "light", SHIPPED_WORKLIST, directory) }
      error.message.should eq(not_generated_message(directory))
      File.touch(File.join(directory, "sheet-backdrop-amber-gradient-light.png"))
      BackdropFile.path_for("sheets", "light", SHIPPED_WORKLIST, directory).should eq("#{directory}/sheet-backdrop-amber-gradient-light.png")
    end
  end
end

# What the iOS runner is started with: arguments, worklist, and whether a chosen
# page names a backdrop.
private record Selection, arguments : Array(String), worklist_json : String, names_a_backdrop : Bool

private EVERY_PAGE         = [] of String
private LIST_OF_SELECTIONS = [
  Selection.new(EVERY_PAGE, WORKLIST_JSON, true),
  Selection.new(["--only", ""], WORKLIST_JSON, true),
  Selection.new(["--only", "sheets"], WORKLIST_JSON, true),
  Selection.new(["--only", "buttons"], WORKLIST_JSON, false),
  Selection.new(["--only", "icons"], WORKLIST_JSON, false),
  Selection.new(["--only", "menus"], WORKLIST_JSON, false),
  Selection.new(["--only", "maps"], WORKLIST_JSON, false),
  Selection.new(EVERY_PAGE, NO_NAMED_BACKDROP_JSON, false),
  Selection.new(EVERY_PAGE, EMPTY_WORKLIST_JSON, false),
]

# Without Homebrew and xcodegen, the next check after the backdrops ends the run.
private GOES_ON = "Homebrew required to auto-install xcodegen"

describe "scripts/run_ios_hig_tests.sh" do
  after_all { FileUtils.rm_rf(WORK_ROOT) }

  it "stops exactly when a chosen page names a backdrop, no picture exists and the caller names none" do
    root = prepare_ios_runner
    backdrops = File.join(root, VALIDATION, "backdrops")
    cases = 0_u8

    ["missing", "empty", "generated"].each do |folder|
      FileUtils.rm_rf(backdrops)
      FileUtils.mkdir_p(backdrops) unless folder == "missing"
      File.touch(File.join(backdrops, OTHER)) if folder == "generated"
      [nil, "", "/tmp/own.png"].each do |callers_picture|
        LIST_OF_SELECTIONS.each do |selection|
          File.write(File.join(root, VALIDATION, "worklist.json"), selection.worklist_json)
          stops = selection.names_a_backdrop && folder != "generated" && callers_picture != "/tmp/own.png"
          answer = run_ios_runner(root, selection.arguments, callers_picture)
          expected = failure_text(stops ? not_generated_message(backdrops) : GOES_ON)
          unless answer == expected
            fail "broken rule: stop exactly when a chosen page names a backdrop, no picture exists and the caller names none\n" \
                 "#{selection.arguments}, folder #{folder}, HIG_BACKDROP_PATH #{callers_picture.inspect}\n" \
                 "expected #{expected.inspect}, got #{answer.inspect}"
          end
          cases += 1
        end
      end
    end

    cases.should eq(81)
  end

  it "stops when the worklist is missing" do
    root = prepare_ios_runner
    worklist_path = File.join(root, VALIDATION, "worklist.json")
    File.delete(worklist_path)
    run_ios_runner(root, ["--only", "sheets"]).should eq(failure_text("Worklist not found: #{worklist_path}"))
  end

  it "stops when jq is missing" do
    root = prepare_ios_runner
    File.delete(File.join(root, "bin/jq"))
    run_ios_runner(root, ["--only", "sheets"]).should eq(failure_text("jq required (brew install jq)"))
  end

  it "makes regenerate_baselines.sh stop with the same message" do
    root = prepare_ios_runner
    message = failure_text(not_generated_message(File.join(root, VALIDATION, "backdrops")))
    run_script(root, "regenerate_baselines.sh", ["--platform", "ios", "--slug", "sheets"]).should eq("#{message}regenerate_baselines: iOS runner exited non-zero\n")
  end
end

# Copies the runner and its caller into their own tree, with only the tools their
# first checks use.
private def prepare_ios_runner : String
  root = fresh_directory("ios [1]")
  FileUtils.mkdir_p([File.join(root, "scripts"), File.join(root, "bin"), File.join(root, VALIDATION, "backdrops")])
  ["run_ios_hig_tests.sh", "regenerate_baselines.sh"].each do |script|
    copy = File.join(root, "scripts", script)
    FileUtils.cp(File.join(SCRIPTS, script), copy)
    File.chmod(copy, 0o755)
  end
  File.write(File.join(root, VALIDATION, "worklist.json"), WORKLIST_JSON)
  ["bash", "dirname", "jq", "mkdir"].each do |tool|
    tool_path = Process.find_executable(tool)
    raise "#{tool} is needed to run this example" unless tool_path
    File.symlink(tool_path, File.join(root, "bin", tool))
  end
  root
end

private def failure_text(message : String) : String
  "\e[0;31m[fail]\e[0m    #{message}\n"
end

private def run_ios_runner(root : String, arguments : Array(String), callers_picture : String? = nil) : String
  run_script(root, "run_ios_hig_tests.sh", arguments, callers_picture)
end

private def run_script(root : String, script : String, arguments : Array(String), callers_picture : String? = nil) : String
  error = IO::Memory.new
  status = Process.run("/bin/bash", [File.join(root, "scripts", script)] + arguments,
    env: {"PATH" => File.join(root, "bin"), "LC_ALL" => "C", "HIG_BACKDROP_PATH" => callers_picture}, error: error)
  status.exit_code.should eq(1)
  error.to_s
end
