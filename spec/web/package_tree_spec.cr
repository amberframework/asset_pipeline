require "./spec_helper"

# Every app that depends on asset_pipeline downloads this repository's whole
# tree at the locked commit. Images, captures and records live in
# amberframework/asset_pipeline-media instead, linked at one commit and checked
# by sha256 (issue #244). These examples keep it that way.

private REPOSITORY_ROOT        = File.expand_path("../..", __DIR__)
private PACKAGE_BUDGET_BYTES   = 30_000_000_u64
private MEDIA_URL_PREFIX       = "https://raw.githubusercontent.com/amberframework/asset_pipeline-media/"
private HIG_SKILL_DIRECTORY    = File.join(REPOSITORY_ROOT, ".claude/skills/apple-hig")
private HIG_IMAGE_PATH         = ".claude/skills/apple-hig/images/"
private MEDIA_COMMIT_LINE      = /^MEDIA_COMMIT=([0-9a-f]{40})$/m
private MEDIA_COMMIT_REFERENCE = %r{amberframework/asset_pipeline-media/(?:blob/|tree/)?([0-9a-f]{40})}
private MANIFEST_LINE          = /\A([0-9a-f]{64})  ([A-Za-z0-9_.@-]+)\z/

# Paths whose files moved to the media repository; .gitignore keeps them out.
private LIST_OF_MEDIA_ONLY_PREFIXES = [
  ".claude/skills/apple-hig/images/",
  ".claude/skills/apple-platform-guide/validation/screenshots/",
  "docs/initiative-cross-platform-ui/handoff/",
  "docs/android-material-validation/screenshots/",
  "docs/brand/",
  ".claude/plans/",
]

private def list_of_tracked_paths : Array(String)
  output = IO::Memory.new
  status = Process.run("git", ["ls-files", "-z"], chdir: REPOSITORY_ROOT, output: output)
  raise "git ls-files failed in #{REPOSITORY_ROOT}" unless status.success?
  output.to_s.split('\0', remove_empty: true)
end

private def within_package_budget?(total_bytes : UInt64) : Bool
  total_bytes <= PACKAGE_BUDGET_BYTES
end

private def media_commit_in_fetcher : String
  fetcher = File.read(File.join(HIG_SKILL_DIRECTORY, "fetch_image.sh"))
  match = MEDIA_COMMIT_LINE.match(fetcher)
  raise "fetch_image.sh has no MEDIA_COMMIT line" unless match
  match[1]
end

private def hig_image_names_with_hashes : Hash(String, String)
  names_with_hashes = {} of String => String
  File.each_line(File.join(HIG_SKILL_DIRECTORY, "images.sha256")) do |line|
    match = MANIFEST_LINE.match(line)
    raise "malformed images.sha256 line: #{line.inspect}" unless match
    names_with_hashes[match[2]] = match[1]
  end
  names_with_hashes
end

describe "asset_pipeline package tree" do
  it "accepts a package at the budget and refuses one byte over" do
    within_package_budget?(PACKAGE_BUDGET_BYTES).should be_true
    within_package_budget?(PACKAGE_BUDGET_BYTES + 1).should be_false
  end

  it "keeps the tracked files under 30 MB" do
    total_bytes = list_of_tracked_paths.sum(0_u64) do |path|
      full_path = File.join(REPOSITORY_ROOT, path)
      # A path staged for deletion is tracked but no longer on disk.
      File.exists?(full_path) ? File.size(full_path).to_u64 : 0_u64
    end
    within_package_budget?(total_bytes).should be_true, "tracked files hold #{total_bytes} bytes; move media to amberframework/asset_pipeline-media"
  end

  it "tracks nothing under the folders that moved to the media repository" do
    list_of_tracked_media_paths = list_of_tracked_paths.select do |path|
      LIST_OF_MEDIA_ONLY_PREFIXES.any? { |prefix| path.starts_with?(prefix) } || path.includes?("/__pycache__/")
    end
    list_of_tracked_media_paths.should be_empty
  end

  it "links every HIG image at the fetcher's commit to a name with a sha256" do
    media_commit = media_commit_in_fetcher
    names_with_hashes = hig_image_names_with_hashes
    names_with_hashes.size.should be > 0
    image_link = %r{\]\((#{Regex.escape(MEDIA_URL_PREFIX)}[^)\s]+)\)}
    expected_prefix = "#{MEDIA_URL_PREFIX}#{media_commit}/#{HIG_IMAGE_PATH}"
    link_count = 0_u32

    Dir.glob(File.join(HIG_SKILL_DIRECTORY, "pages", "*.md")).each do |page|
      content = File.read(page)
      content.includes?("](../images/").should be_false, "#{page} still links to the removed images/ folder"
      content.scan(image_link) do |match|
        url = match[1]
        url.starts_with?(expected_prefix).should be_true, "#{page} links #{url}, not commit #{media_commit}"
        names_with_hashes.has_key?(url.lchop(expected_prefix)).should be_true, "#{page} links #{url}, which images.sha256 lacks"
        link_count += 1
      end
    end
    link_count.should be > 0
  end

  it "names one media commit everywhere the repository links to the media repository" do
    media_commit = media_commit_in_fetcher
    list_of_other_commits = [] of String
    list_of_tracked_paths.each do |path|
      next unless path.ends_with?(".md") || path.ends_with?(".html") || path.ends_with?(".sh")
      full_path = File.join(REPOSITORY_ROOT, path)
      next unless File.exists?(full_path)
      File.read(full_path).scan(MEDIA_COMMIT_REFERENCE) do |match|
        list_of_other_commits << "#{path}: #{match[1]}" unless match[1] == media_commit
      end
    end
    list_of_other_commits.should be_empty
  end
end
