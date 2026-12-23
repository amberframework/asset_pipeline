require "./spec_helper"
require "file_utils"
require "digest/sha256"

# .claude/skills/apple-hig/fetch_image.sh installs into every app that uses the
# apple-hig skill. These examples run it against a copy of the skill folder with
# stand-ins for `gh` and `curl` on PATH, so they need no network and no login.

private FETCHER_SOURCE = File.expand_path("../../.claude/skills/apple-hig/fetch_image.sh", __DIR__)
private FETCH_ROOT     = File.expand_path("../test_output/fetch_image", __DIR__)
private IMAGE_NAME     = "buttons-roles-alert.png"
private IMAGE_BYTES    = "\x89PNG fixture bytes"
private PINNED_COMMIT  = File.read(FETCHER_SOURCE)[/^MEDIA_COMMIT=([0-9a-f]{40})$/m, 1]
private PINNED_REQUEST = "-fsS --proto =https --retry 3 -H @- -H Accept: application/vnd.github.raw+json -o OUTPUT https://api.github.com/repos/amberframework/asset_pipeline-media/contents/.claude/skills/apple-hig/images/#{IMAGE_NAME}?ref=#{PINNED_COMMIT}"

# The programs fetch_image.sh uses besides `gh` and `curl`. The examples link
# them into the PATH they give it, so a `gh` installed on the machine stays out
# of reach.
private LIST_OF_TOOLS = ["awk", "cat", "dirname", "mkdir", "mktemp", "mv", "rm", "sha256sum", "shasum"]

private record FetchResult, status : Process::Status, output : String, error : String

# Copies the fetcher next to a one-line images.sha256 that lists IMAGE_NAME with
# *listed_sha256*. The stand-in `gh` prints a token and exits with
# *gh_exit_code*; nil leaves `gh` out. The stand-in `curl` records its arguments
# and its standard input, writes *served_bytes* to its -o path and exits with
# *curl_exit_code*.
private def prepare_skill(listed_sha256 : String, served_bytes : String, gh_exit_code : UInt8? = 0_u8, curl_exit_code : UInt8 = 0_u8) : String
  FileUtils.rm_rf(FETCH_ROOT)
  skill = File.join(FETCH_ROOT, "skill")
  bin = File.join(FETCH_ROOT, "bin")
  FileUtils.mkdir_p([skill, bin])
  FileUtils.cp(FETCHER_SOURCE, File.join(skill, "fetch_image.sh"))
  File.write(File.join(skill, "images.sha256"), "#{listed_sha256}  #{IMAGE_NAME}\n")
  File.write(File.join(FETCH_ROOT, "served"), served_bytes)
  LIST_OF_TOOLS.each do |tool|
    tool_path = Process.find_executable(tool)
    File.symlink(tool_path, File.join(bin, tool)) if tool_path
  end
  write_program(File.join(bin, "curl"), <<-SH)
    while IFS= read -r header; do echo "$header" >> "#{FETCH_ROOT}/curl-input"; done
    line=""
    while [ "$#" -gt 0 ]; do
      line="$line $1"
      if [ "$1" = "-o" ]; then cat "#{FETCH_ROOT}/served" > "$2"; line="$line OUTPUT"; shift; fi
      shift
    done
    echo "${line# }" >> "#{FETCH_ROOT}/curl-calls"
    exit #{curl_exit_code}
    SH
  write_program(File.join(bin, "gh"), "echo test-token\nexit #{gh_exit_code}") if gh_exit_code
  skill
end

private def write_program(path : String, body : String) : Nil
  File.write(path, "#!/bin/sh\n#{body}\n")
  File.chmod(path, 0o755)
end

private def run_fetcher(skill : String, argument : String) : FetchResult
  run_fetcher(skill, [argument])
end

private def run_fetcher(skill : String, arguments : Array(String)) : FetchResult
  output = IO::Memory.new
  error = IO::Memory.new
  env = {
    "PATH"           => File.join(FETCH_ROOT, "bin"),
    "XDG_CACHE_HOME" => File.join(FETCH_ROOT, "cache"),
  }
  status = Process.run("/bin/sh", [File.join(skill, "fetch_image.sh"), *arguments], env: env, output: output, error: error)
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

  it "fetches a path by its file name" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    result = run_fetcher(skill, "../images/#{IMAGE_NAME}")
    result.status.exit_code.should eq(0)
    File.basename(result.output).should eq(IMAGE_NAME)
    curl_calls.should eq([PINNED_REQUEST])
  end

  it "asks GitHub over HTTPS for the pinned commit, with the login's token on standard input" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    run_fetcher(skill, IMAGE_NAME)
    curl_calls.should eq([PINNED_REQUEST])
    File.read(File.join(FETCH_ROOT, "curl-input")).should eq("Authorization: Bearer test-token\n")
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

  it "names Apple's page and exits 3 when the login has no access, and caches nothing" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), "", curl_exit_code: 22_u8)
    result = run_fetcher(skill, IMAGE_NAME)
    result.status.exit_code.should eq(3)
    result.output.should be_empty
    result.error.should eq("fetch_image: could not download #{IMAGE_NAME} from the private repository amberframework/asset_pipeline-media. If your GitHub account has access to it, run 'gh auth login' and try again. To see the picture without access, open the Apple page linked beside it in pages/.")
    cached_files.should be_empty
  end

  it "names Apple's page and exits 3 before any download when the GitHub CLI is not logged in" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES, gh_exit_code: 1_u8)
    result = run_fetcher(skill, IMAGE_NAME)
    result.status.exit_code.should eq(3)
    result.error.should start_with("fetch_image: could not download #{IMAGE_NAME} from the private repository amberframework/asset_pipeline-media.")
    curl_call_count.should eq(0)
  end

  it "names Apple's page and exits 3 when the GitHub CLI is not installed" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES, gh_exit_code: nil)
    result = run_fetcher(skill, IMAGE_NAME)
    result.status.exit_code.should eq(3)
    result.error.should eq("fetch_image: downloading #{IMAGE_NAME} needs the GitHub CLI (https://cli.github.com), logged in to an account with access to amberframework/asset_pipeline-media. To see the picture without it, open the Apple page linked beside it in pages/.")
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
    result.error.should eq("usage: fetch_image.sh <image name>")
    curl_call_count.should eq(0)
  end

  it "refuses two arguments, one above the single argument it takes" do
    skill = prepare_skill(Digest::SHA256.hexdigest(IMAGE_BYTES), IMAGE_BYTES)
    result = run_fetcher(skill, [IMAGE_NAME, IMAGE_NAME])
    result.status.exit_code.should eq(2)
    result.error.should eq("usage: fetch_image.sh <image name>")
    curl_call_count.should eq(0)
  end
end
