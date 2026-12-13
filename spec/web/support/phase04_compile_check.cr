# Shared compile-time-error spec helper for Phase 4 Tier 3 gates.
#
# Each compile-error spec writes a Crystal source snippet to a uniquely
# named tempfile under `<repo>/tmp/compile-check/`, then invokes
# `crystal-alpha build --no-codegen <path>` as a subprocess and asserts against
# the combined stdout+stderr. Tempfiles live inside the repo so Crystal's
# relative-require resolution (`require "../../../src/ui"`) works.
#
# File.tempfile reserves each path exclusively across concurrent compilers.
# The ensure block removes the source even when the compiler cannot start.

module Phase04CompileCheck
  PROJECT_ROOT = File.expand_path("../../..", __DIR__)
  TEMP_DIR     = File.join(PROJECT_ROOT, "tmp", "compile-check")

  # Checks *snippet* with the selected compiler and returns its status and diagnostics.
  def self.run(snippet : String, flags : Array(String) = [] of String) : {Process::Status, String}
    Dir.mkdir_p(TEMP_DIR)
    combined = IO::Memory.new
    source = File.tempfile("asset-pipeline-compile-check-#{Process.pid}-", ".cr", dir: TEMP_DIR)
    begin
      source << snippet
      source.close
      # The compatibility matrix passes CRYSTAL through make test-web.
      status = Process.run(
        ENV.fetch("CRYSTAL", "crystal-alpha"),
        ["build", "--no-codegen"] + flags + [source.path],
        output: combined,
        error: combined,
      )
      {status, combined.to_s}
    ensure
      source.close unless source.closed?
      source.delete
    end
  end
end
