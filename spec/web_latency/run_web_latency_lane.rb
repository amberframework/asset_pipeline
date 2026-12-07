# Runs the web latency lane: pins and verifies Chrome for Testing, builds and
# runs the probe (spec/web_latency/web_latency_probe.cr) against the control
# lifecycle catalog page, prints the measurements, and exits nonzero when a
# gate in spec/web_latency/thresholds.yml is crossed.
#
#   /usr/bin/ruby spec/web_latency/run_web_latency_lane.rb [--out DIR] [--cache DIR]
#
# Exit status: 0 every gate passed; 1 a gate was crossed; 2 the lane could
# not run (no pinned Chrome for this platform, a hash mismatch, a probe that
# crashed). A hash mismatch never falls back to another Chrome.
require "digest"
require "fileutils"
require "json"
require "net/http"
require "open3"
require "optparse"
require "tmpdir"
require "uri"
require "yaml"

class RunWebLatencyLane
  LANE_DIR = File.expand_path(__dir__)
  REPO_ROOT = File.expand_path("../..", LANE_DIR)
  USER_AGENT = "asset-pipeline-web-latency-lane/1.0".freeze

  class LaneError < StandardError; end

  def initialize(argv)
    @out_dir = File.join(REPO_ROOT, "build/web-latency/runs", Time.now.utc.strftime("%Y%m%dT%H%M%SZ"))
    @cache_dir = File.join(REPO_ROOT, "build/web-latency/chrome")
    @crystal = ENV.fetch("LATENCY_CRYSTAL", "crystal-alpha")
    OptionParser.new do |parser|
      parser.on("--out DIR", "where the run's files go") { |value| @out_dir = File.expand_path(value) }
      parser.on("--cache DIR", "where the verified Chrome zip is kept") { |value| @cache_dir = File.expand_path(value) }
    end.parse!(argv)
  end

  def perform
    FileUtils.mkdir_p(@out_dir)
    pin = YAML.safe_load(File.read(File.join(LANE_DIR, "chrome_for_testing.yml")))
    platform_pin = pin.fetch("platforms")[platform] or raise LaneError, "no Chrome for Testing pinned for #{platform}; add it to chrome_for_testing.yml"
    zip = verified_zip(pin.fetch("version"), platform_pin)
    Dir.mktmpdir("web-latency-chrome-") do |unpacked|
      run!("/usr/bin/unzip", "-q", zip, "-d", unpacked)
      chrome = File.join(unpacked, platform_pin.fetch("binary"))
      raise LaneError, "the verified zip has no #{platform_pin.fetch('binary')}" unless File.executable?(chrome)
      probe = build_probe
      result_path = File.join(@out_dir, "result.json")
      run!(probe, "--chrome", chrome, "--out", result_path)
      lifecycle = verdict(JSON.parse(File.read(result_path)), pin.fetch("version"))
      extra_probes.reduce(lifecycle) do |worst, (probe_name, thresholds, label)|
        extra_probe = build_probe(probe_name)
        extra_path = File.join(@out_dir, "#{label}.json")
        run!(extra_probe, "--chrome", chrome, "--out", extra_path)
        [worst, verdict(JSON.parse(File.read(extra_path)), pin.fetch("version"), thresholds, label)].max
      end
    end
  rescue LaneError => error
    warn "[web-latency] lane error: #{error.message}"
    2
  end

  # The probes this lane runs after its own, each as [probe name (a .cr file
  # in the lane folder), thresholds file, label]. The control lane also runs
  # C6a's disclosure, overlay and toast catalog pages; a subclass lane
  # overrides this with its own list (often empty).
  def extra_probes
    [["overlay_pages_probe", "overlay_thresholds.yml", "overlays"]]
  end

  private

  def platform
    host = RbConfig::CONFIG["host_os"]
    cpu = RbConfig::CONFIG["host_cpu"]
    return "mac-arm64" if host.include?("darwin") && cpu.start_with?("arm64", "aarch64")
    return "mac-x64" if host.include?("darwin")
    return "linux64" if host.include?("linux") && cpu.start_with?("x86_64")
    "#{host}-#{cpu}"
  end

  # Returns the path of the pinned zip, downloading it if absent. The zip is
  # checked against both hashes on every run, before anything is unpacked.
  def verified_zip(version, platform_pin)
    url = platform_pin.fetch("url")
    path = File.join(@cache_dir, version, File.basename(URI(url).path))
    download(url, path) unless File.exist?(path)
    sha256 = Digest::SHA256.file(path).hexdigest
    md5 = Digest::MD5.file(path).base64digest
    unless sha256 == platform_pin.fetch("sha256") && md5 == platform_pin.fetch("md5_base64")
      raise LaneError, "#{path} does not match its pin (sha256 #{sha256}, md5 #{md5}); delete it to download again"
    end
    puts "[web-latency] Chrome for Testing #{version} verified (sha256 #{sha256[0, 16]}…, md5 #{md5})"
    path
  end

  def download(url, path)
    FileUtils.mkdir_p(File.dirname(path))
    partial = "#{path}.partial"
    uri = URI(url)
    Net::HTTP.start(uri.host, uri.port, use_ssl: true) do |http|
      request = Net::HTTP::Get.new(uri)
      request["User-Agent"] = USER_AGENT
      http.request(request) do |response|
        raise LaneError, "download of #{url} answered #{response.code}" unless response.is_a?(Net::HTTPSuccess)
        File.open(partial, "wb") { |file| response.read_body { |chunk| file.write(chunk) } }
      end
    end
    File.rename(partial, path)
  ensure
    FileUtils.rm_f(partial) if partial
  end

  def build_probe(name = "web_latency_probe")
    output = File.join(REPO_ROOT, "build/web-latency", name)
    FileUtils.mkdir_p(File.dirname(output))
    run!(@crystal, "build", File.join(LANE_DIR, "#{name}.cr"), "-o", output)
    output
  end

  def run!(*command)
    stdout, stderr, status = Open3.capture3(*command, chdir: REPO_ROOT)
    print stdout
    warn stderr unless stderr.empty?
    raise LaneError, "#{File.basename(command.first)} exited #{status.exitstatus}" unless status.success?
    stdout
  end

  def thresholds_path
    File.join(LANE_DIR, "thresholds.yml")
  end

  def metric(result, path)
    path.split(".").reduce(result) { |value, key| value.is_a?(Hash) ? value[key] : nil }
  end

  def check(gate, value)
    if gate.key?("all_true")
      failing = value.is_a?(Hash) ? value.reject { |_, passed| passed == true }.keys : ["(missing)"]
      failing = ["(no checks)"] if value.is_a?(Hash) && value.empty?
      return [failing.empty?, failing.empty? ? "all #{value.size} true" : "false: #{failing.join('; ')}"]
    end
    return [false, "missing"] if value.nil?
    return [value == gate["equals"], value.inspect] if gate.key?("equals")
    return [value.to_f <= gate["max"], format("%.2f", value)] if gate.key?("max")
    return [value.to_f >= gate["min"], format("%.2f", value)] if gate.key?("min")
    raise LaneError, "gate #{gate['metric']} has no bound"
  end

  def reduced_motion_checks(result)
    normal = result.fetch("motion_tokens", {})
    reduced = result.fetch("reduced_motion_tokens", {})
    crossfade = reduced["durationReducedMotion"]
    {
      "springs become the cross-fade" => %w[springSmoothDuration springSnappyDuration springInteractiveDuration].all? { |key| reduced[key] == crossfade },
      "the revert window becomes the cross-fade" => reduced["durationSlow"] == crossfade,
      "staggered entrances arrive together" => reduced["staggerStep"] == 0,
      "deadlines and holds do not change" => %w[delayBusy holdBusyMin holdSuccess].all? { |key| reduced[key] == normal[key] && !normal[key].nil? },
      "the lifecycle runs in order" => result["list_of_reduced_motion_events"] == %w[pending busy success rest],
    }
  end

  # Compares a probe's result with its thresholds file: *thresholds* names a
  # file in the lane folder, or nil for `thresholds_path` (a subclass's own
  # file). The lifecycle probe (label "web") also runs the Reduce Motion
  # checks, when the lane has any.
  def verdict(result, version, thresholds = nil, label = "web")
    path = thresholds ? File.join(LANE_DIR, thresholds) : thresholds_path
    gates = YAML.safe_load(File.read(path)).fetch("gates")
    rows = gates.map do |gate|
      passed, shown = check(gate, metric(result, gate["metric"]))
      bound = gate.slice("max", "min", "equals", "all_true").map { |key, bound_value| "#{key} #{bound_value}" }.first
      [gate["metric"], shown, bound, passed]
    end
    if label == "web"
      reduced = reduced_motion_checks(result)
      failing = reduced.reject { |_, passed| passed }.keys
      rows << ["reduced_motion", failing.empty? ? "all #{reduced.size} true" : "false: #{failing.join('; ')}", "all_true", failing.empty?] unless reduced.empty?
    end

    width = rows.map { |row| row[0].size }.max
    puts "[web-latency] #{label} · Chrome for Testing #{version} · #{@out_dir}"
    # The deadline of the dropped-frame rule, measured on the page.
    puts "[web-latency] refresh interval of the display under test: #{result["refresh_interval_ms"]} ms (requestAnimationFrame median)"
    rows.each do |name, shown, bound, passed|
      puts format("  %-#{width}s  %-44s  %-14s  %s", name, shown, bound, passed ? "pass" : "GATE CROSSED")
    end
    crossed = rows.reject { |row| row[3] }
    File.write(File.join(@out_dir, label == "web" ? "verdict.json" : "verdict-#{label}.json"), JSON.pretty_generate(rows.map { |name, shown, bound, passed| { metric: name, measured: shown, gate: bound, passed: passed } }))
    if crossed.empty?
      puts "[web-latency] #{label}: every gate passed (#{rows.size} gates)"
      0
    else
      crossed.each { |name, shown, bound, _| puts "gate crossed: #{label} / #{name}: measured #{shown} (#{bound})" }
      1
    end
  end
end

exit RunWebLatencyLane.new(ARGV).perform if $PROGRAM_NAME == __FILE__
