require "../spec_helper"

# Every checkout of asset_pipeline, including each application's lib/ copy,
# carries every tracked file. Large reference material lives outside the
# repository (see scripts/fetch_skill_image.cr), so the tracked files outside
# the paths named below stay under 5 MiB, and each named path stays under its
# own ceiling. Raise a ceiling only with a reason in the pull request.
private MEBIBYTE = 1024_i64 * 1024

private CHECKOUT_ROOT = File.expand_path("../../..", __DIR__)

private CEILING_OUTSIDE_NAMED_PATHS = MEBIBYTE * 5

private CEILING_FOR_NAMED_PATH = {
  "docs/"                           => MEBIBYTE * 134,
  "samples/"                        => MEBIBYTE * 18,
  "src/"                            => MEBIBYTE * 4,
  "output/"                         => MEBIBYTE * 3,
  "spec/"                           => MEBIBYTE * 3,
  "swift/"                          => MEBIBYTE * 2,
  "vendor/"                         => MEBIBYTE * 2,
  ".claude/skills/apple-hig/pages/" => MEBIBYTE * 2,
  "scripts/"                        => MEBIBYTE * 3 // 2,
  "examples/"                       => MEBIBYTE // 2,
  "public/"                         => MEBIBYTE // 2,
}

private def list_of_tracked_paths : Array(String)
  output = IO::Memory.new
  error = IO::Memory.new
  status = Process.run("git", ["ls-files", "-z"], chdir: CHECKOUT_ROOT, output: output, error: error)
  raise "git ls-files failed in #{CHECKOUT_ROOT}: #{error}" unless status.success?
  output.to_s.split('\0', remove_empty: true)
end

private def tracked_bytes_by_area : Hash(String, Int64)
  bytes_by_area = Hash(String, Int64).new(0_i64)
  list_of_tracked_paths.each do |path|
    info = File.info?(File.join(CHECKOUT_ROOT, path), follow_symlinks: false)
    next unless info
    area = CEILING_FOR_NAMED_PATH.keys.find { |prefix| path.starts_with?(prefix) } || "outside named paths"
    bytes_by_area[area] += info.size
  end
  bytes_by_area
end

private def in_mebibytes(bytes : Int64) : String
  "#{(bytes / MEBIBYTE).round(2)} MiB"
end

describe "the tracked checkout" do
  bytes_by_area = tracked_bytes_by_area

  it "keeps the files outside the named paths under 5 MiB" do
    outside_bytes = bytes_by_area["outside named paths"]
    fail "tracked files outside the named paths take #{in_mebibytes(outside_bytes)}, over the 5 MiB ceiling" if outside_bytes > CEILING_OUTSIDE_NAMED_PATHS
  end

  CEILING_FOR_NAMED_PATH.each do |prefix, ceiling|
    it "keeps #{prefix} under #{in_mebibytes(ceiling)}" do
      area_bytes = bytes_by_area[prefix]
      fail "#{prefix} takes #{in_mebibytes(area_bytes)}, over its #{in_mebibytes(ceiling)} ceiling" if area_bytes > ceiling
    end
  end

  it "tracks no skill reference images" do
    list_of_images = list_of_tracked_paths.select do |path|
      path.starts_with?(".claude/skills/apple-hig/images/") ||
        path.starts_with?(".claude/skills/apple-platform-guide/validation/screenshots/") ||
        (path.starts_with?(".claude/skills/apple-platform-guide/validation/backdrops/") && path.ends_with?(".png"))
    end
    list_of_images.should be_empty
  end
end
