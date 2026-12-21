# Serves Pet Tracker live: the same screens as the Mac and iPhone apps,
# rendered by the web renderer and patched in place after every event.
#
#   crystal-alpha run samples/pet_tracker/web_server.cr -- --port 4180
require "option_parser"
require "./web_host"

Log.setup_from_env(default_level: :info)

port = 4180_u16
bind_address = "127.0.0.1"
data_directory = File.join(Dir.tempdir, "pet-tracker-web")

OptionParser.parse(ARGV) do |parser|
  parser.banner = "Usage: web_server [--port N] [--bind ADDRESS] [--data DIRECTORY]"
  parser.on("--port N", "Port to listen on (default 4180)") do |text|
    port = text.to_u16? || abort "--port takes a number from 0 to 65535, got #{text}"
  end
  parser.on("--bind ADDRESS", "Address to listen on (default 127.0.0.1)") { |text| bind_address = text }
  parser.on("--data DIRECTORY", "Directory for records.json (default under the temporary directory)") { |text| data_directory = text }
  parser.on("-h", "--help", "Show this help") do
    STDOUT.puts parser
    exit
  end
end

root = File.expand_path("../..", __DIR__)
records = PetTracker::WebHost::RecordsFile.new(File.join(data_directory, "records.json"))
design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
# Refuse a damaged archive before the first visitor does.
PetTracker::Store.new("07a", records.read)

sessions = PetTracker::WebHost::SessionList.new(records, design_tokens)
handler = PetTracker::WebHost::Handler.new(sessions, PetTracker::WebHost.list_of_assets(root))
server = HTTP::Server.new([handler] of HTTP::Handler)
address = server.bind_tcp(bind_address, port.to_i32)
PetTracker::WebHost::Log.info { "Pet Tracker on http://#{address} (records in #{records.path})" }
server.listen
