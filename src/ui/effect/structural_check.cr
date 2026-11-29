# The structural half of the effect performance gate: an effect that runs on
# the render server holds no per-frame callback in its Swift code. A spec runs
# this over `Sources/AssetPipelineSwiftKit/Effects/`, and a shard with its own
# effects runs it over its own Swift folder.

module UI
  abstract struct Effect
    # Reads every `.swift` file under a folder and lists each use of a
    # per-frame API (a display link, a timer, a SwiftUI timeline). Comments
    # are ignored. A file that starts with `MAIN_THREAD_MARKER` belongs to an
    # effect declared `runs_on :main_thread`, which the per-frame cost check
    # gates instead, so it is not scanned.
    struct StructuralCheck
      MAIN_THREAD_MARKER = "// apsk-effect-runs-on: main_thread"

      LIST_OF_PER_FRAME_APIS = {
        "CADisplayLink"                  => /\bCADisplayLink\b/,
        "CVDisplayLink"                  => /\bCVDisplayLink/,
        "displayLink(target:selector:)"  => /\.displayLink\s*\(/,
        "Timer"                          => /\bTimer\b/,
        "DispatchSourceTimer"            => /\bDispatchSourceTimer\b/,
        "DispatchSource.makeTimerSource" => /\bmakeTimerSource\b/,
        "TimelineView"                   => /\bTimelineView\b/,
      }

      # One per-frame API found in a file.
      record Finding, file_path : String, line_number : Int32, api_name : String do
        def to_s(io : IO) : Nil
          io << file_path << ':' << line_number << " uses " << api_name
        end
      end

      getter swift_directory : String

      def initialize(@swift_directory : String)
      end

      # Every per-frame API used by a file under `swift_directory` that is
      # not marked as a main-thread effect, sorted by file and line.
      def list_of_findings : Array(Finding)
        list_of_findings = [] of Finding
        Dir.glob(File.join(swift_directory, "**", "*.swift")).sort.each do |file_path|
          source = File.read(file_path)
          next if source.lstrip.starts_with?(MAIN_THREAD_MARKER)
          code_without_comments(source).each_line.with_index(1) do |line, line_number|
            LIST_OF_PER_FRAME_APIS.each do |api_name, pattern|
              list_of_findings << Finding.new(file_path, line_number, api_name) if pattern.matches?(line)
            end
          end
        end
        list_of_findings
      end

      # Whether every scanned file is free of per-frame APIs.
      def passes? : Bool
        list_of_findings.empty?
      end

      # *source* with `/* */` and `//` comments blanked out. Newlines inside
      # block comments stay, so line numbers still match the file.
      private def code_without_comments(source : String) : String
        without_block_comments = source.gsub(/\/\*.*?\*\//m) { |comment| "\n" * comment.count('\n') }
        without_block_comments.gsub(/\/\/[^\n]*/, "")
      end
    end
  end
end
