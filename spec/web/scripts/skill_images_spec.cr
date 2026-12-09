require "../spec_helper"
require "file_utils"
require "http/server"
require "../../../scripts/skill_images/skill_images"

private IMAGE_BYTES = "not really a png, but bytes all the same"

private def image_entry(path = "images/example.png", body = IMAGE_BYTES) : SkillImages::ImageEntry
  SkillImages::ImageEntry.new(path, Digest::SHA256.hexdigest(body), body.bytesize.to_i64)
end

private def image_index(list_of_entries = [image_entry]) : SkillImages::ImageIndex
  SkillImages::ImageIndex.new("2026-04-17", "example-skill", list_of_entries)
end

private def with_cache_root(&)
  cache_root = File.tempname("skill-images-spec")
  Dir.mkdir_p(cache_root)
  begin
    yield cache_root
  ensure
    FileUtils.rm_rf(cache_root)
  end
end

# Serves `body` for every request on a loopback port and records each path asked for.
private def with_image_server(body : String, status_code = 200, &)
  list_of_requested_paths = [] of String
  server = HTTP::Server.new do |context|
    list_of_requested_paths << context.request.path
    context.response.status_code = status_code
    context.response.print(body)
  end
  address = server.bind_tcp("127.0.0.1", 0)
  spawn { server.listen }
  Fiber.yield
  begin
    yield "http://127.0.0.1:#{address.port}/skill-images", list_of_requested_paths
  ensure
    server.close
  end
end

describe SkillImages::ImageIndex do
  describe "#find" do
    it "finds an image by its path in the skill or by its unique file name" do
      index = image_index
      index.find("images/example.png").path.should eq("images/example.png")
      index.find("example.png").path.should eq("images/example.png")
    end

    it "asks for the full path when a file name is not unique" do
      index = image_index([image_entry("a/same.png"), image_entry("b/same.png")])
      expect_raises(SkillImages::ImageNotFound, /more than one image/) { index.find("same.png") }
    end

    it "raises for an image the index does not name" do
      expect_raises(SkillImages::ImageNotFound, /has no image missing.png/) { image_index.find("missing.png") }
    end
  end

  describe ".load" do
    it "refuses a skill name that is not a plain folder name" do
      expect_raises(SkillImages::ImageNotFound, /is not a skill name/) { SkillImages::ImageIndex.load("../etc") }
    end
  end

  describe "the committed indexes" do
    it "name every apple-hig and apple-platform-guide image with a sha256 and size" do
      {"apple-hig" => 1724, "apple-platform-guide" => 304}.each do |skill, expected_count|
        index = SkillImages::ImageIndex.load(skill)
        index.skill.should eq(skill)
        index.image_set_version.should eq("2026-04-17")
        index.list_of_images.size.should eq(expected_count)
        index.list_of_images.each do |entry|
          entry.sha256.should match(/\A[0-9a-f]{64}\z/)
          entry.bytes.should be > 0
        end
      end
    end
  end
end

describe SkillImages::Source do
  it "stops with a clear message while no source is configured" do
    expect_raises(SkillImages::SourceNotConfigured, /No image source is configured yet/) do
      SkillImages::Source.new.url_for(image_index, image_entry)
    end
  end

  it "leaves the committed source unset until the hosting choice is made" do
    SkillImages::Source.load.base_url.should be_nil
  end

  it "builds <base_url>/<version>/<skill>/<path> with each segment escaped" do
    url = SkillImages::Source.new("https://images.example.test/skill-images/").url_for(image_index, image_entry("images/a b.png"))
    url.to_s.should eq("https://images.example.test/skill-images/2026-04-17/example-skill/images/a%20b.png")
  end

  it "refuses plain http except on the local machine" do
    expect_raises(SkillImages::SourceNotConfigured, /must use https/) do
      SkillImages::Source.new("http://images.example.test").url_for(image_index, image_entry)
    end
  end
end

describe SkillImages::FetchOneImage do
  it "downloads, verifies and caches an image, then serves it from the cache" do
    with_cache_root do |cache_root|
      with_image_server(IMAGE_BYTES) do |base_url, list_of_requested_paths|
        source = SkillImages::Source.new(base_url)
        fetch = SkillImages::FetchOneImage.new(image_index, image_entry, source, cache_root)

        path = fetch.perform
        path.should eq(File.join(cache_root, "2026-04-17", "example-skill", "images", "example.png"))
        File.read(path).should eq(IMAGE_BYTES)

        fetch.perform.should eq(path)
        list_of_requested_paths.should eq(["/skill-images/2026-04-17/example-skill/images/example.png"])
      end
    end
  end

  it "rejects bytes whose hash differs from the index and keeps nothing" do
    with_cache_root do |cache_root|
      tampered = IMAGE_BYTES.sub("bytes", "BYTES")
      with_image_server(tampered) do |base_url, _list_of_requested_paths|
        fetch = SkillImages::FetchOneImage.new(image_index, image_entry, SkillImages::Source.new(base_url), cache_root)
        expect_raises(SkillImages::VerificationFailed, /sha256/) { fetch.perform }
        Dir.glob(File.join(cache_root, "**", "*")).select { |path| File.file?(path) }.should be_empty
      end
    end
  end

  it "rejects a download of the wrong size" do
    with_cache_root do |cache_root|
      with_image_server(IMAGE_BYTES + "more") do |base_url, _list_of_requested_paths|
        fetch = SkillImages::FetchOneImage.new(image_index, image_entry, SkillImages::Source.new(base_url), cache_root)
        expect_raises(SkillImages::VerificationFailed, /more than the/) { fetch.perform }
      end
    end
  end

  it "gives up on a source that accepts the connection and never answers" do
    with_cache_root do |cache_root|
      silent_server = TCPServer.new("127.0.0.1", 0)
      list_of_held_clients = [] of TCPSocket
      spawn do
        while client = silent_server.accept?
          list_of_held_clients << client
        end
      end
      begin
        source = SkillImages::Source.new("http://127.0.0.1:#{silent_server.local_address.port}")
        fetch = SkillImages::FetchOneImage.new(image_index, image_entry, source, cache_root, read_timeout: 200.milliseconds)
        expect_raises(SkillImages::DownloadFailed, /did not answer in time/) { fetch.perform }
      ensure
        list_of_held_clients.each(&.close)
        silent_server.close
      end
    end
  end

  it "reports a source that does not have the image" do
    with_cache_root do |cache_root|
      with_image_server("missing", status_code: 404) do |base_url, _list_of_requested_paths|
        fetch = SkillImages::FetchOneImage.new(image_index, image_entry, SkillImages::Source.new(base_url), cache_root)
        expect_raises(SkillImages::DownloadFailed, /HTTP 404/) { fetch.perform }
      end
    end
  end

  it "replaces a cached file that no longer matches the index" do
    with_cache_root do |cache_root|
      with_image_server(IMAGE_BYTES) do |base_url, list_of_requested_paths|
        fetch = SkillImages::FetchOneImage.new(image_index, image_entry, SkillImages::Source.new(base_url), cache_root)
        Dir.mkdir_p(File.dirname(fetch.cached_path))
        File.write(fetch.cached_path, "stale bytes")

        File.read(fetch.perform).should eq(IMAGE_BYTES)
        list_of_requested_paths.size.should eq(1)
      end
    end
  end

  it "uses a verified cached file without a source" do
    with_cache_root do |cache_root|
      fetch = SkillImages::FetchOneImage.new(image_index, image_entry, SkillImages::Source.new, cache_root)
      Dir.mkdir_p(File.dirname(fetch.cached_path))
      File.write(fetch.cached_path, IMAGE_BYTES)
      fetch.perform.should eq(fetch.cached_path)
    end
  end
end

describe SkillImages::WriteImageIndex do
  it "lists every image under the named folders with its sha256 and size, sorted by path" do
    with_cache_root do |skill_folder|
      Dir.mkdir_p(File.join(skill_folder, "images", "nested"))
      File.write(File.join(skill_folder, "images", "b.png"), "bb")
      File.write(File.join(skill_folder, "images", "nested", "a.svg"), "a")
      File.write(File.join(skill_folder, "images", "notes.txt"), "skip me")

      index = SkillImages::WriteImageIndex.new(skill_folder, ["images"], "2027-01-01").perform

      index.list_of_images.map(&.path).should eq(["images/b.png", "images/nested/a.svg"])
      index.list_of_images.first.sha256.should eq(Digest::SHA256.hexdigest("bb"))
      written = SkillImages::ImageIndex.from_json(File.read(File.join(skill_folder, "image_index.json")))
      written.image_set_version.should eq("2027-01-01")
      written.list_of_images.size.should eq(2)
    end
  end
end

describe "scripts/fetch_skill_image.cr" do
  script = File.expand_path("../../../scripts/fetch_skill_image.cr", __DIR__)
  compiler = ENV["CRYSTAL"]? || "crystal-alpha"

  it "prints only the cached image path on standard output after a fetch" do
    with_cache_root do |work_folder|
      skills_root = File.join(work_folder, "skills")
      Dir.mkdir_p(File.join(skills_root, "example-skill"))
      File.write(File.join(skills_root, "example-skill", "image_index.json"), image_index.to_json)
      with_image_server(IMAGE_BYTES) do |base_url, _list_of_requested_paths|
        source_config = File.join(work_folder, "source.json")
        File.write(source_config, SkillImages::Source.new(base_url).to_json)
        output = IO::Memory.new
        error = IO::Memory.new
        status = Process.run(compiler, ["run", script, "--", "example-skill", "example.png"],
          env: {"SKILL_IMAGES_SKILLS_ROOT" => skills_root, "SKILL_IMAGES_SOURCE_CONFIG" => source_config,
                "SKILL_IMAGES_CACHE_ROOT" => File.join(work_folder, "cache")},
          output: output, error: error)
        status.exit_code.should eq(0)
        expected_path = File.join(work_folder, "cache", "2026-04-17", "example-skill", "images", "example.png")
        output.to_s.should eq("#{expected_path}\n")
        File.read(expected_path).should eq(IMAGE_BYTES)
      end
    end
  end

  it "exits 1 with the reason on standard error and nothing on standard output while no source is configured" do
    with_cache_root do |cache_root|
      source_config = File.join(cache_root, "source.json")
      File.write(source_config, %({"base_url": null}))
      output = IO::Memory.new
      error = IO::Memory.new
      status = Process.run(compiler, ["run", script, "--", "apple-hig", "buttons-roles-alert.png"],
        env: {"SKILL_IMAGES_CACHE_ROOT" => cache_root, "SKILL_IMAGES_SOURCE_CONFIG" => source_config},
        output: output, error: error)
      status.exit_code.should eq(1)
      output.to_s.should be_empty
      error.to_s.should contain("No image source is configured yet")
    end
  end

  it "exits 2 with the usage for unexpected arguments" do
    error = IO::Memory.new
    status = Process.run(compiler, ["run", script, "--", "apple-hig"], output: Process::Redirect::Close, error: error)
    status.exit_code.should eq(2)
    error.to_s.should contain("usage:")
  end
end

describe "SkillImages.tls_error?" do
  it "answers false for an error that is not a TLS failure" do
    SkillImages.tls_error?(ArgumentError.new("not tls")).should be_false
  end
end
