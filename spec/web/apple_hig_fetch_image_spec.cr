require "./spec_helper"
require "file_utils"
require "digest/sha256"

# .claude/skills/apple-hig/fetch_image.sh installs into every app that uses the
# apple-hig skill. These examples run it against a copy of the skill folder with
# a stand-in `curl` first on PATH, so they need no network.

private FETCHER_SOURCE = File.expand_path("../../.claude/skills/apple-hig/fetch_image.sh", __DIR__)
private FETCH_ROOT     = File.expand_path("../test_output/fetch_image", __DIR__)
private IMAGE_NAME     = "buttons-roles-alert.png"
private IMAGE_BYTES    = "\x89PNG fixture bytes"
private PINNED_COMMIT  = File.read(FETCHER_SOURCE)[/^MEDIA_COMMIT=([0-9a-f]{40})$/m, 1]
private PINNED_URL     = "https://raw.githubusercontent.com/amberframework/asset_pipeline-media/#{PINNED_COMMIT}/.claude/skills/apple-hig/images/#{IMAGE_NAME}"

private record FetchResult, status : Process::Status, output : String, error : String

# Copies the fetcher next to a one-line images.sha256 that lists IMAGE_NAME with
# *listed_sha256*, and a `curl` that writes *served_bytes* to its -o path and
# records each call.
private def prepare_skill(listed_sha256 : String, served_bytes : String) : String
  FileUtils.rm_rf(FETCH_ROOT)
  skill = File.join(FETCH_ROOT, "skill")
  bin = File.join(FETCH_ROOT, "bin")
  FileUtils.mkdir_p([skill, bin])
  FileUtils.cp(FETCHER_SOURCE, File.join(skill, "fetch_image.sh"))
  File.write(File.join(skill, "images.sha256"), "#{listed_sha256}  #{IMAGE_NAME}\n")
  File.write(File.join(FETCH_ROOT, "served"), served_bytes)
  curl = File.join(bin, "curl")
  File.write(curl, <<-SH)
    #!/bin/sh
    echo "$@" >> "#{FETCH_ROOT}/curl-calls"
    while [ "$#" -gt 0 ]; do
      if [ "$1" = "-o" ]; then cp "#{FETCH_ROOT}/served" "$2"; fi
      shift
    done
    SH
  File.chmod(curl, 0o755)
  skill
end

private def run_fetcher(skill : String, argument : String) : FetchResult
  run_fetcher(skill, [argument])
end

private def run_fetcher(skill : String, arguments : Array(String)) : FetchResult
  output = IO::Memory.new
  error = IO::Memory.new
  env = {
    "PATH"           => "#{File.join(FETCH_ROOT, "bin")}:/usr/bin:/bin",
    "XDG_CACHE_HOME" => File.join(FETCH_ROOT, "cache"),
  }
  status = Process.run("sh", [File.join(skill, "fetch_image.sh"), *arguments], env: env, output: output, error: error)
  FetchResult.new(status, output.to_s.chomp, error.to_s.chomp)
end

private def curl_calls : Array(String)
  calls = File.join(FETCH_ROOT, "curl-calls")
  File.exists?(calls) ? File.read_lines(calls) : [] of String
end

private def curl_call_count : UInt32
  curl_calls.size.to_u32
end

private def cached_files : Array(String)
  Dir.glob(File.join(FETCH_ROOT, "cache", "**", "*"), match: :dot_files).select { |path| File.file?(path) }
end

describe "apple-hig fetch_image.sh" do
  after_all { FileUtils.rm_rf(FETCH_ROOT) }

  it "returns the cached path of a download whose sha256 matches the list" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    result = run_fetcher(skill, IMAGE_NAME)
    result.status.exit_code.should eq(0)
    result.output.ends_with?("/apple-hig/#{IMAGE_NAME}").should be_true
    File.read(result.output).should eq(IMAGE_BYTES)
    curl_call_count.should eq(1)
  end

  it "accepts a page's full image URL and fetches by its file name" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    url = "https://raw.githubusercontent.com/amberframework/asset_pipeline-media/#{"0" * 40}/.claude/skills/apple-hig/images/#{IMAGE_NAME}"
    result = run_fetcher(skill, url)
    result.status.exit_code.should eq(0)
    File.basename(result.output).should eq(IMAGE_NAME)
    curl_calls.first.ends_with?(" #{PINNED_URL}").should be_true
  end

  it "downloads over HTTPS only, from the pinned media commit" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    run_fetcher(skill, IMAGE_NAME)
    curl_calls.size.should eq(1)
    curl_calls.first.should contain("--proto =https ")
    curl_calls.first.ends_with?(" #{PINNED_URL}").should be_true
  end

  it "serves a matching cached copy without downloading again" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    first = run_fetcher(skill, IMAGE_NAME)
    second = run_fetcher(skill, IMAGE_NAME)
    second.status.exit_code.should eq(0)
    second.output.should eq(first.output)
    curl_call_count.should eq(1)
  end

  it "downloads again when the cached copy no longer matches the list" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    cached_path = run_fetcher(skill, IMAGE_NAME).output
    File.write(cached_path, "changed on disk")
    result = run_fetcher(skill, IMAGE_NAME)
    result.status.exit_code.should eq(0)
    result.output.should eq(cached_path)
    File.read(cached_path).should eq(IMAGE_BYTES)
    curl_call_count.should eq(2)
  end

  it "refuses a download whose sha256 differs, exits 1 and caches nothing" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), "tampered bytes")
    result = run_fetcher(skill, IMAGE_NAME)
    result.status.exit_code.should eq(1)
    result.error.should start_with("fetch_image: sha256 mismatch for #{IMAGE_NAME}: expected #{Digest::SHA256.hexdigest(IMAGE_BYTES)}, got #{Digest::SHA256.hexdigest("tampered bytes")}")
    cached_files.should be_empty
  end

  it "refuses a name that images.sha256 does not list, before any download" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    result = run_fetcher(skill, "missing.png")
    result.status.exit_code.should eq(2)
    result.error.should eq("fetch_image: missing.png is not in images.sha256")
    curl_call_count.should eq(0)
  end

  it "reduces a path to its last part, so a traversal names no listed image" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    result = run_fetcher(skill, "../../etc/passwd")
    result.status.exit_code.should eq(2)
    result.error.should eq("fetch_image: passwd is not in images.sha256")
    curl_call_count.should eq(0)
  end

  it "refuses a name with characters outside A-Z, a-z, 0-9, _ . @ -" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    result = run_fetcher(skill, "bad name.png")
    result.status.exit_code.should eq(2)
    result.error.should eq("fetch_image: not an image name: bad name.png")
    curl_call_count.should eq(0)
  end

  it "refuses an argument that ends in a slash (an empty name)" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    result = run_fetcher(skill, "images/")
    result.status.exit_code.should eq(2)
    result.error.should eq("fetch_image: not an image name: images/")
    curl_call_count.should eq(0)
  end

  it "refuses no argument, one below the single argument it takes" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    result = run_fetcher(skill, [] of String)
    result.status.exit_code.should eq(2)
    result.error.should eq("usage: fetch_image.sh <image name or URL>")
    curl_call_count.should eq(0)
  end

  it "refuses two arguments, one above the single argument it takes" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    result = run_fetcher(skill, [IMAGE_NAME, IMAGE_NAME])
    result.status.exit_code.should eq(2)
    result.error.should eq("usage: fetch_image.sh <image name or URL>")
    curl_call_count.should eq(0)
  end
end
