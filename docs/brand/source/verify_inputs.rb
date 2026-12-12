# Run with ruby docs/brand/source/verify_inputs.rb.
require_relative "art_kit"
require "tmpdir"

def expect_rejection(message)
  yield
  abort "Accepted #{message}"
rescue ArgumentError => error
  raise unless error.message.start_with?(message)
end

ArtKit.verified_file(File.join(__dir__, "textpath.swift"), ArtKit::TEXTPATH_SOURCE)
Dir.mktmpdir do |directory|
  file = File.join(directory, "fixture")
  sha = Digest::SHA256.hexdigest("font")
  expect_rejection("Missing input") { ArtKit.verified_file(file, sha) }
  File.write(file, "font")
  abort "Valid input changed" unless ArtKit.verified_file(file, sha) == File.expand_path(file)
  File.write(file, "font!")
  expect_rejection("SHA-256 mismatch") { ArtKit.verified_file(file, sha) }
  output = File.join(directory, "output")
  expect_rejection("SHA-256 mismatch") { ArtKit.setup(file, directory, output) }
  abort "Wrote output before verification" if File.exist?(output)
end
puts "Artwork input checks passed"
