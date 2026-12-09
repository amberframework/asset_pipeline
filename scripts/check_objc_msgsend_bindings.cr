# Fails when a Crystal file under src/ or spec/ binds `objc_msgSend`
# outside the native specs' shared support file. Crystal binds a C symbol
# once per program, and `make test-macos` compiles every native spec (and
# the src/ it requires) into one program, so a second binding with another
# return type stops the whole lane at compile time.
#
# Usage: crystal-alpha run scripts/check_objc_msgsend_bindings.cr

SHARED_BINDING_FILE = "spec/native_macos/support/objc_rect_message.cr"
# `fun objc_msgSend(`, `fun alias = objc_msgSend(` and `fun alias = "objc_msgSend"(`.
OBJC_MSGSEND_BINDING = /^\s*fun\s+(?:\w+\s*=\s*)?"?objc_msgSend\b/

list_of_offending_lines = [] of String
Dir.glob(["src/**/*.cr", "spec/**/*.cr"]).sort.each do |path|
  next if path == SHARED_BINDING_FILE
  File.read_lines(path).each_with_index(offset: 1) do |line, number|
    list_of_offending_lines << "#{path}:#{number}: #{line.strip}" if OBJC_MSGSEND_BINDING.matches?(line)
  end
end

if list_of_offending_lines.empty?
  puts "objc_msgSend is bound only in #{SHARED_BINDING_FILE}"
else
  STDERR.puts "objc_msgSend may be bound only in #{SHARED_BINDING_FILE}; use its send_rect, or call the symbol through its address for another return type (see ObjCDoubleMessage there):"
  list_of_offending_lines.each { |entry| STDERR.puts "  #{entry}" }
  exit 1
end
