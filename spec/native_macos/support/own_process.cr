# Runs one example in a process of its own: the spec program starts itself
# again with only that example. The collector's state (which collections ran,
# which pages were read, which finalizers wait) then comes from that example
# alone, whatever the rest of the suite did before.
module OwnProcess
  VARIABLE = "ASSET_PIPELINE_EXAMPLE_IN_ITS_OWN_PROCESS"

  # Runs the example called *name* again and fails with its output unless
  # exactly that one example ran and passed.
  def self.run_example(name : String, file : String, line : Int32) : Nil
    program = Process.executable_path || raise "the spec program has no path"
    output = IO::Memory.new
    status = Process.run(program, ["--example", name, "--no-color"], env: {VARIABLE => name}, output: output, error: output)
    return if status.success? && output.to_s.each_line.any?("1 examples, 0 failures, 0 errors, 0 pending")
    fail("In its own process (#{status}):\n#{output}", file, line)
  end
end

# An `it` whose block runs in a process of its own. *name* must be unique in
# the suite.
def it_in_its_own_process(name : String, file = __FILE__, line = __LINE__, &block : ->)
  it(name, file, line) do
    if ENV[OwnProcess::VARIABLE]? == name
      block.call
    else
      OwnProcess.run_example(name, file, line)
    end
  end
end
