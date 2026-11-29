require "../../spec_helper"
require "../../../../src/ui"

# The structural half of the effect performance gate (BUILD_PLAN 2.5): the
# shared Effects/ folder holds no per-frame callback.
module StructuralCheckSpecSupport
  EFFECTS_DIRECTORY = File.expand_path("../../../../swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Effects", __DIR__)

  def self.with_swift_files(files : Hash(String, String), &)
    directory = File.join(Phase04CompileCheck::TEMP_DIR, "structural-check-#{Process.pid}-#{Random.rand(1_000_000)}")
    Dir.mkdir_p(directory)
    files.each { |file_name, source| File.write(File.join(directory, file_name), source) }
    yield directory
  ensure
    FileUtils.rm_rf(directory) if directory
  end
end

describe UI::Effect::StructuralCheck do
  it "passes the shared Effects/ folder" do
    check = UI::Effect::StructuralCheck.new(StructuralCheckSpecSupport::EFFECTS_DIRECTORY)
    Dir.glob(File.join(check.swift_directory, "*.swift")).should_not be_empty
    check.list_of_findings.map(&.to_s).should eq([] of String)
    check.passes?.should be_true
  end

  it "finds each per-frame API with its line" do
    source = <<-SWIFT
      import QuartzCore
      let link = CADisplayLink(target: self, selector: #selector(step))
      let timer = Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { _ in }
      let source = DispatchSource.makeTimerSource()
      SWIFT
    StructuralCheckSpecSupport.with_swift_files({"Looping.swift" => source}) do |directory|
      findings = UI::Effect::StructuralCheck.new(directory).list_of_findings
      findings.map { |finding| {finding.line_number, finding.api_name} }.should eq([
        {2, "CADisplayLink"}, {3, "Timer"}, {4, "DispatchSource.makeTimerSource"},
      ])
    end
  end

  it "ignores comments and names that only contain an API name" do
    source = <<-SWIFT
      // A Timer would be per-frame work, so this effect uses none.
      /* CADisplayLink is
         not used either */
      let fadeTimerless = 1
      SWIFT
    StructuralCheckSpecSupport.with_swift_files({"Quiet.swift" => source}) do |directory|
      UI::Effect::StructuralCheck.new(directory).passes?.should be_true
    end
  end

  it "leaves a file marked with a main-thread effect type to the per-frame cost check" do
    source = "#{UI::Effect::StructuralCheck::MAIN_THREAD_MARKER} Spec::ScrollLinked\nlet link = CADisplayLink(target: self, selector: #selector(step))\n"
    list_of_declarations = [UI::Effect::Declaration.new("Spec::ScrollLinked", UI::Effect::RunsOn::MainThread)]
    StructuralCheckSpecSupport.with_swift_files({"ScrollLinked.swift" => source}) do |directory|
      UI::Effect::StructuralCheck.new(directory, list_of_declarations).passes?.should be_true
    end
  end

  it "reports a marker whose type is not declared on the main thread, or names no type" do
    list_of_declarations = [UI::Effect::Declaration.new("Spec::Shimmer", UI::Effect::RunsOn::RenderServer)]
    files = {
      "Shimmer.swift" => "#{UI::Effect::StructuralCheck::MAIN_THREAD_MARKER} Spec::Shimmer\nlet link = CADisplayLink(target: self, selector: #selector(step))\n",
      "Unnamed.swift" => "#{UI::Effect::StructuralCheck::MAIN_THREAD_MARKER}\nlet value = 1\n",
    }
    StructuralCheckSpecSupport.with_swift_files(files) do |directory|
      findings = UI::Effect::StructuralCheck.new(directory, list_of_declarations).list_of_findings
      findings.size.should eq(2)
      findings.map(&.api_name).should eq([
        %(a main-thread marker naming "Spec::Shimmer", which no effect type declares runs_on :main_thread),
        %(a main-thread marker naming "", which no effect type declares runs_on :main_thread),
      ])
    end
  end
end
