require "../spec_helper"

describe Phase04CompileCheck do
  describe ".run" do
    it "returns the compiler's exit status and the diagnostic from the supplied source" do
      status, output = Phase04CompileCheck.run(%({% raise "expected compile-check diagnostic" %}), ["--no-color"])
      status.success?.should be_false
      output.should contain("Error: expected compile-check diagnostic")
    end

    context "at the boundary of a valid source file" do
      it "compiles an empty snippet and leaves the directory unchanged" do
        pattern = File.join(Phase04CompileCheck::TEMP_DIR, "asset-pipeline-compile-check-#{Process.pid}-*.cr")
        list_of_original_files = Dir.glob(pattern).sort
        status, output = Phase04CompileCheck.run("")
        status.success?.should be_true
        output.should eq("")
        Dir.glob(pattern).sort.should eq(list_of_original_files)
      end
    end

    context "just past the boundary of an available compiler" do
      it "reports an unavailable compiler, cleans its source and runs again after restoration" do
        original_compiler = ENV["CRYSTAL"]?
        missing_compiler = File.join(Phase04CompileCheck::TEMP_DIR, "missing-compiler-#{Process.pid}")
        pattern = File.join(Phase04CompileCheck::TEMP_DIR, "asset-pipeline-compile-check-#{Process.pid}-*.cr")
        list_of_original_files = Dir.glob(pattern).sort

        begin
          ENV["CRYSTAL"] = missing_compiler
          error = expect_raises(File::NotFoundError) do
            Phase04CompileCheck.run("true")
          end
          error.message.should eq("Error executing process: '#{missing_compiler}': No such file or directory")
          Dir.glob(pattern).sort.should eq(list_of_original_files)
        ensure
          ENV["CRYSTAL"] = original_compiler
        end

        ENV["CRYSTAL"]?.should eq(original_compiler)
        status, output = Phase04CompileCheck.run("true")
        status.success?.should be_true
        output.should eq("")
        Dir.glob(pattern).sort.should eq(list_of_original_files)
      end
    end
  end
end
