# A missing or truncated matrix cannot establish that every chapter fit.
require "csv"

sizes = {"mac" => %w[1280x820 900x640 1440x900], "iphone" => %w[393x852 375x667 402x874 440x956]}
screens = %w[01-empty 02-add-pet 03-list 04-detail-edit 05a-remove-confirm 05b-remove-after 06-full-form 07a-signin 07b-loading]
dir, platform = ARGV
prefix = "#{platform} geometry failed"
expected = sizes.fetch(platform).product(%w[true false], %w[true false], screens)
begin
  issues = File.read(File.join(dir, "#{platform}-issues.txt"))
  abort "#{prefix}: #{issues.lines.first.strip}" unless issues.empty?
  report = CSV.read(File.join(dir, "#{platform}.csv"))
  abort "#{prefix}: invalid header" unless report.shift == %w[platform size large dark screen nodes violations]
  actual = report.map do |row|
    key = row[1, 4]
    unless row.size == 7 && row.first == platform && row[5].to_s.match?(/\A[1-9]\d*\z/) && row[6] == "0"
      abort "#{prefix}: invalid counts for #{key.join(" ")}"
    end
    key
  end
  abort "#{prefix}: expected #{expected.size} unique checkpoints" unless actual.sort_by(&:to_s) == expected.sort_by(&:to_s)
rescue SystemCallError, CSV::MalformedCSVError => error
  abort "#{prefix}: #{error.message}"
end
puts "PASS #{platform} geometry (#{expected.size} checkpoints)"
