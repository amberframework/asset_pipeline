# Checks Crystal hosts for the ways a state change can discard a mounted tree.
module MountedScreenDefault
  NATIVE = /UI::(?:AppKit|UIKit|Android)::Renderer|UI::MountedScreen/
  STATE = /(?:on_(?:change|tap|outcome|action|input)|\bdef\s+(?:self\.)?\w*(?:update|refresh|change|rerender|redraw|rebuild|dispatch|toggle|filter|save|commit))/
  RESET = /\bdef\s+(?:self\.)?\w*(?:reset|new_window|teardown|shutdown|close|destroy)/
  REBUILD = /\.\s*(?:full_remount\b|teardown!)|UI::MountedScreen\.new\b/

  def self.errors(source)
    # Leave comments and ordinary UI strings out of the call checks.
    code = source.gsub(/"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|#[^\n]*/, "")
    native = NATIVE.match?(code)
    web = code.match?(/UI::Web::Renderer/) && !native
    failures = []
    mounts = {}
    state_indent = reset_indent = nil
    lines = code.lines
    lines.each_with_index do |line, index|
      indent = line[/\A\s*/].size
      if line.strip == "end"
        state_indent = nil if state_indent && indent <= state_indent
        reset_indent = nil if reset_indent && indent <= reset_indent
      end
      state_indent ||= indent if STATE.match?(line)
      reset_indent = indent if RESET.match?(line)
      raw = !web && (native || line.match?(/\w*renderer\s*\./i)) && line.match?(/\.\s*render\b/)
      raw ||= !web && line.match?(/\.\s*render\b/) && index.positive? && lines[index - 1].match?(/renderer\s*$/i)
      fresh = line.match?(/\.\s*mount\b/) && !line.include?("||=")
      repeated = false
      if fresh && (key = line[/([@\w]+)\s*=\s*[^=]+\.\s*mount\b/, 1])
        repeated = mounts.key?(key) && !line.match?(/\A\s*(?:if|unless)\b/)
        mounts[key] = true
      end
      invalid = raw || (!reset_indent && (REBUILD.match?(line) || (fresh && state_indent) || repeated))
      failures << "#{index + 1} retain the mount and call screen.update(tree)" if invalid
    end
    failures
  end
end

if $PROGRAM_NAME == __FILE__
  files = ARGV.empty? ? Dir["{samples,examples,apps}/**/*.cr"].sort : ARGV
  abort "No app sources" if files.empty?
  failures = files.flat_map do |file|
    source = file == "-" ? STDIN.read : File.read(file)
    MountedScreenDefault.errors(source).map { |message| "#{file}:#{message}" }
  end
  abort failures.join("\n") unless failures.empty?
  puts "Mounted screen check passed (#{files.size} files)"
end
