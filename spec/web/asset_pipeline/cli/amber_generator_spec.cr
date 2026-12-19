require "../../spec_helper"
require "../../../../src/asset_pipeline/cli/amber_generator"
require "file_utils"

describe AssetPipeline::CLI::AmberGenerator do
  it "creates a shim ECR for a controller/action pair" do
    tmp = File.tempname("ap_amber_gen", "")
    Dir.mkdir_p(tmp)
    begin
      io = IO::Memory.new
      err = IO::Memory.new
      code = AssetPipeline::CLI::AmberGenerator.run(
        ["generate", "sign_in", "index"],
        views_root: tmp,
        io: io,
        err: err,
      )
      code.should eq(0)
      shim = File.join(tmp, "sign_in", "index.ecr")
      File.exists?(shim).should be_true
      File.read(shim).should eq("<%= @screen_html %>\n")
    ensure
      FileUtils.rm_rf(tmp)
    end
  end

  it "refuses to overwrite an existing file" do
    tmp = File.tempname("ap_amber_gen", "")
    Dir.mkdir_p(tmp)
    begin
      Dir.mkdir_p(File.join(tmp, "sign_in"))
      File.write(File.join(tmp, "sign_in", "index.ecr"), "PREEXISTING\n")
      io = IO::Memory.new
      err = IO::Memory.new
      code = AssetPipeline::CLI::AmberGenerator.run(
        ["generate", "sign_in", "index"],
        views_root: tmp,
        io: io,
        err: err,
      )
      code.should_not eq(0)
      File.read(File.join(tmp, "sign_in", "index.ecr")).should eq("PREEXISTING\n")
    ensure
      FileUtils.rm_rf(tmp)
    end
  end

  it "rejects non snake_case identifiers" do
    tmp = File.tempname("ap_amber_gen", "")
    Dir.mkdir_p(tmp)
    begin
      io = IO::Memory.new
      err = IO::Memory.new
      code = AssetPipeline::CLI::AmberGenerator.run(
        ["generate", "Sign-In", "index"],
        views_root: tmp,
        io: io,
        err: err,
      )
      code.should_not eq(0)
      Dir.exists?(File.join(tmp, "Sign-In")).should be_false
    ensure
      FileUtils.rm_rf(tmp)
    end
  end

  it "prints usage with --help and returns 0" do
    io = IO::Memory.new
    err = IO::Memory.new
    code = AssetPipeline::CLI::AmberGenerator.run(["--help"], io: io, err: err)
    code.should eq(0)
    err.to_s.should contain("asset_pipeline_amber")
  end

  it "rejects unknown commands" do
    io = IO::Memory.new
    err = IO::Memory.new
    code = AssetPipeline::CLI::AmberGenerator.run(["nope"], io: io, err: err)
    code.should_not eq(0)
  end
end

private def generator_exit_code(args : Array(String), err : IO = IO::Memory.new) : Int32
  views_root = File.tempname("ap_amber_gen_limits", "")
  Dir.mkdir_p(views_root)
  begin
    AssetPipeline::CLI::AmberGenerator.run(args, views_root: views_root, io: IO::Memory.new, err: err)
  ensure
    FileUtils.rm_rf(views_root)
  end
end

describe "AssetPipeline::CLI::AmberGenerator limits" do
  describe ".run" do
    it "creates the shim for a typical controller and action" do
      generator_exit_code(["generate", "sign_in", "index"]).should eq(0)
    end

    context "just past the boundary: no arguments" do
      it "prints usage and exits 1 with no arguments" do
        err = IO::Memory.new
        generator_exit_code([] of String, err).should eq(1)
        err.to_s.should_not be_empty
        err.to_s.should match(/asset_pipeline_amber/)
      end
    end

    context "at the boundary: exactly 2 generate arguments" do
      it "creates the shim for exactly 2 arguments" do
        generator_exit_code(["generate", "a", "b"]).should eq(0)
      end
    end

    context "just past the boundary: 1 and 3 generate arguments" do
      it "exits 1 for 1 and for 3 arguments" do
        [["generate", "a"], ["generate", "a", "b", "c"]].each do |args|
          err = IO::Memory.new
          generator_exit_code(args, err).should eq(1)
          err.to_s.should_not be_empty
          err.to_s.should match(/\Agenerate requires exactly 2 args: <controller> <action>\n/)
        end
      end
    end

    context "at the boundary: the edges of a snake_case identifier" do
      it "accepts one letter, a through z, and trailing digits and underscores" do
        ["a", "z", "z9_"].each do |identifier|
          generator_exit_code(["generate", identifier, identifier]).should eq(0)
        end
      end
    end

    context "just past the boundary: the edges of a snake_case identifier" do
      it "exits 1 for an empty, uppercase, digit-first or hyphenated name" do
        ["", "A", "9a", "_a", "a-b", "a{"].each do |identifier|
          err = IO::Memory.new
          generator_exit_code(["generate", identifier, "index"], err).should eq(1)
          err.to_s.should_not be_empty
          err.to_s.should match(/\Acontroller and action must be snake_case identifiers \(a-z 0-9 _\)\n\z/)
        end
      end

      it "exits 1 for the same names as the action, with a valid controller" do
        ["", "A", "9a", "_a", "a-b", "a{"].each do |identifier|
          err = IO::Memory.new
          generator_exit_code(["generate", "index", identifier], err).should eq(1)
          err.to_s.should_not be_empty
          err.to_s.should match(/\Acontroller and action must be snake_case identifiers \(a-z 0-9 _\)\n\z/)
        end
      end
    end
  end
end
