require "./spec_helper"

# Every app that depends on asset_pipeline downloads this repository's whole
# tree at the locked commit. Apple's HIG pictures, captures and records live in
# the private repository amberframework/asset_pipeline-media instead (issue
# #244), and the pictures public pages show are tracked here. These examples keep
# the package small and every public picture and link open to everyone.

private REPOSITORY_ROOT       = File.expand_path("../..", __DIR__)
private PACKAGE_BUDGET_BYTES  = 30_000_000_u64
private HIG_SKILL_DIRECTORY   = File.join(REPOSITORY_ROOT, ".claude/skills/apple-hig")
private PRIVATE_STORE_LINK    = %r{https?://[a-z.]*github(?:usercontent)?\.com/amberframework/asset_pipeline-media}
private SOURCE_URL_LINE       = %r{^source_url: "(https://developer\.apple\.com/design/human-interface-guidelines[^"]*)"$}m
private PICTURE_LINK          = /\[Picture: (?:[^\[\]\n]|\[[^\[\]\n]*\])*\]\(([^)\s]+)\) `([^`\n]+)`/
private PAGE_PICTURE          = /(?:src|srcset)="([^"]+)"|!\[[^\]\n]*\]\(([^)\s]+)\)/
private LIST_OF_PICTURE_PAGES = ["README.md", "docs/web-design-system/icons.md"]
private MANIFEST_LINE         = /\A([0-9a-f]{64})  ([A-Za-z0-9_.@-]+)\z/

# A phase document or a handoff file, named with or without its folder.
private PHASE_DOCUMENT_NAME = %r{[A-Za-z0-9_./-]*(?:phase-[0-9]|handoff/)[A-Za-z0-9_./-]*\.md\b}

# Code and skills whose comments send a reader to a document.
private LIST_OF_CODE_PREFIXES = ["src/", "spec/", "scripts/", "swift/", "samples/", ".claude/skills/"]

# Paths whose files moved to the private media repository; .gitignore keeps them out.
private LIST_OF_MEDIA_ONLY_PREFIXES = [
  ".claude/skills/apple-hig/images/",
  ".claude/skills/apple-platform-guide/validation/screenshots/",
  "docs/initiative-cross-platform-ui/handoff/",
  "docs/android-material-validation/screenshots/",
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

private def hig_image_names_with_hashes : Hash(String, String)
  names_with_hashes = {} of String => String
  File.each_line(File.join(HIG_SKILL_DIRECTORY, "images.sha256")) do |line|
    match = MANIFEST_LINE.match(line)
    raise "malformed images.sha256 line: #{line.inspect}" unless match
    names_with_hashes[match[2]] = match[1]
  end
  names_with_hashes
end

# The phase documents that *text* names and *tracked_paths* does not hold.
private def absent_phase_documents(text : String, tracked_paths : Array(String)) : Array(String)
  list_of_names = text.scan(PHASE_DOCUMENT_NAME).map { |match| match[0] }
  list_of_names.reject { |name| tracked_paths.any? { |path| path == name || path.ends_with?("/#{name}") } }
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
    within_package_budget?(total_bytes).should be_true, "tracked files hold #{total_bytes} bytes; move captures to the private amberframework/asset_pipeline-media"
  end

  it "tracks nothing under the folders that moved to the media repository" do
    list_of_tracked_media_paths = list_of_tracked_paths.select do |path|
      LIST_OF_MEDIA_ONLY_PREFIXES.any? { |prefix| path.starts_with?(prefix) } || path.includes?("/__pycache__/")
    end
    list_of_tracked_media_paths.should be_empty
  end

  it "links every HIG picture to its page on developer.apple.com and names a listed file" do
    names_with_hashes = hig_image_names_with_hashes
    names_with_hashes.size.should be > 0
    link_count = 0_u32

    Dir.glob(File.join(HIG_SKILL_DIRECTORY, "pages", "*.md")).each do |page|
      content = File.read(page)
      content.includes?("![").should be_false, "#{page} embeds a picture"
      source_url = SOURCE_URL_LINE.match(content)
      raise "#{page} has no source_url on developer.apple.com" unless source_url
      content.scan(PICTURE_LINK) do |match|
        match[1].should eq(source_url[1])
        names_with_hashes.has_key?(match[2]).should be_true, "#{page} names #{match[2]}, which images.sha256 does not list"
        link_count += 1
      end
      content.scan("[Picture: ").size.should eq(content.scan(PICTURE_LINK).size)
    end

    link_count.should be > 0
  end

  it "finds an absent phase document by its path, by its name alone and after a line break" do
    tracked_paths = ["docs/initiative-cross-platform-ui/phases/phase-01-design-token-foundation/implementation.md"]
    absent_phase_documents("see `#{tracked_paths.first}`", tracked_paths).should be_empty
    absent_phase_documents("see phase-01-design-token-foundation/implementation.md.", tracked_paths).should be_empty
    absent_phase_documents("no document", tracked_paths).should be_empty
    # The names are put together here, so that this file itself names no absent document.
    name = "phase-03-stopped-early" + ".md"
    absent_phase_documents("See `#{name}`.", tracked_paths).should eq([name])
    absent_phase_documents("docs/handoff/\n//   #{name}", tracked_paths).should eq([name])
    absent_phase_documents("handoff/audit" + ".md", tracked_paths).should eq(["handoff/audit" + ".md"])
  end

  it "names no phase document or handoff file that is not in the repository" do
    tracked_paths = list_of_tracked_paths
    list_of_absent_documents = [] of String
    tracked_paths.each do |path|
      next unless LIST_OF_CODE_PREFIXES.any? { |prefix| path.starts_with?(prefix) }
      full_path = File.join(REPOSITORY_ROOT, path)
      next unless File.file?(full_path)
      absent_phase_documents(File.read(full_path).scrub, tracked_paths).each { |name| list_of_absent_documents << "#{path}: #{name}" }
    end
    list_of_absent_documents.should be_empty
  end

  it "links no page to the private media repository" do
    list_of_private_links = list_of_tracked_paths.select do |path|
      next false unless path.ends_with?(".md") || path.ends_with?(".html")
      full_path = File.join(REPOSITORY_ROOT, path)
      File.exists?(full_path) && File.read(full_path).matches?(PRIVATE_STORE_LINK)
    end
    list_of_private_links.should be_empty
  end

  it "tracks every picture the README and the icon guide show" do
    tracked_paths = list_of_tracked_paths.to_set
    LIST_OF_PICTURE_PAGES.each do |page|
      list_of_pictures = File.read(File.join(REPOSITORY_ROOT, page)).scan(PAGE_PICTURE).map { |match| match[1]? || match[2] }
      list_of_pictures.should_not be_empty
      list_of_pictures.each do |picture|
        tracked_paths.includes?(Path.posix(File.dirname(page), picture).normalize.to_s).should be_true, "#{page} shows #{picture}, which is not tracked"
      end
    end
  end
end
