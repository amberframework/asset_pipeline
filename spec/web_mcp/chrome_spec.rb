# frozen_string_literal: true

# Drive the rendered sample over Chrome's DevTools pipe using only stdlib.
require "digest"
require "io/nonblock"
require "json"
require "timeout"
require "tmpdir"

class Browser
  def initialize(chrome, profile)
    commands, @writer = IO.pipe
    @reader, results = IO.pipe
    # Ruby 3 creates nonblocking pipes. Chrome expects blocking descriptors
    # and can close the DevTools connection between two commands otherwise.
    commands.nonblock = false
    results.nonblock = false
    @pid = spawn(chrome, "--remote-debugging-pipe", "--headless=new", "--disable-background-networking",
                 "--no-first-run", "--use-mock-keychain", "--password-store=basic",
                 "--enable-experimental-web-platform-features", "--user-data-dir=#{profile}",
                 "about:blank", 3 => commands, 4 => results)
    commands.close
    results.close
    @id = 0
  end

  def receive
    message = JSON.parse(@reader.readline("\0").chomp("\0"))
    raise message.inspect if message["error"] || message["method"] == "Runtime.exceptionThrown"
    message
  end

  def call(method, params = {})
    command = {id: @id += 1, method: method, params: params}
    command[:sessionId] = @session if @session
    @writer.write(JSON.generate(command), "\0")
    loop do
      message = receive
      return message.fetch("result") if message["id"] == @id
    end
  end

  def visit(url, setup = "")
    @session = nil
    target = call("Target.createTarget", url: "about:blank")
    @session = call("Target.attachToTarget", target.merge(flatten: true)).fetch("sessionId")
    call("Page.enable")
    call("Runtime.enable")
    call("Page.addScriptToEvaluateOnNewDocument", source: setup) unless setup.empty?
    call("Page.navigate", url: url)
    loop do
      message = receive
      break if message["sessionId"] == @session && message["method"] == "Page.loadEventFired"
    end
  end

  def check(expression)
    result = call("Runtime.evaluate", expression: "(async () => {#{expression}})()", awaitPromise: true, returnByValue: true)
    raise result.inspect unless result.dig("result", "value") == true
  end

  def close
    @session = nil
    @writer.write(JSON.generate(id: @id + 1, method: "Browser.close"), "\0")
    Timeout.timeout(8) { Process.wait(@pid) }
  rescue Timeout::Error
    Process.kill("KILL", @pid)
    Process.wait(@pid)
  rescue Errno::ESRCH, Errno::ECHILD, Errno::EPIPE
    nil
  ensure
    @writer.close
    @reader.close
  end
end

server, chrome, checksum, fixture = ARGV
abort "Expected SERVER CHROME SHA256 TRANSPORT_SERVER" unless fixture && Digest::SHA256.file(chrome).hexdigest == checksum
Dir.mktmpdir("webmcp") do |profile|
  requests = File.read(File.join(__dir__, "requests.js"))
  round_trip = requests + File.read(File.join(__dir__, "round_trip.js"))
  navigator_only = <<~JS
    Object.defineProperty(document, "modelContext", {value: undefined});
    Object.defineProperty(navigator, "modelContext", {value: {
      registerTool(tool) { window.captured = tool; }
    }});
  JS
  sample = IO.popen([server])
  browser = transport = nil
  begin
    Timeout.timeout(60) do
      url = sample.readline.strip
      raise "Unexpected sample URL" unless %r{\Ahttp://127\.0\.0\.1:\d+/\z}.match?(url)
      browser = Browser.new(chrome, profile)
      puts browser.call("Browser.getVersion").fetch("product")
      browser.visit(url)
      browser.check(round_trip)
      puts "PASS native registration, schema, authenticated execution and refusal boundaries"

      browser.visit(url, navigator_only)
      browser.check(round_trip)
      puts "PASS exact validator, CSRF and HTTP errors, rejected fetch sensitivity"
      browser.check(<<~JS)
        const abort = new AbortController();
        abort.abort();
        try { await captured.execute({story_id: 255}, {signal: abort.signal}); }
        catch (e) { return e.name === "AbortError"; }
        return false;
      JS
      browser.call("Network.clearBrowserCookies")
      browser.check(<<~JS)
        try { await captured.execute({story_id: 255}); }
        catch (e) { return e.constructor === Error && e.message === "WebMCP request failed (401)"; }
        return false;
      JS
      puts "PASS navigator registration, session call, cancellation and expired session"

      browser.visit(url, <<~JS)
        for (const owner of [document, navigator]) Object.defineProperty(owner, "modelContext", {value: undefined});
        window.errors = [];
        for (const event of ["error", "unhandledrejection"]) addEventListener(event, e => errors.push(e.type));
      JS
      browser.check(<<~JS)
        const output = document.querySelector("output");
        const updated = new Promise(resolve => new MutationObserver(resolve).observe(output, {childList: true}));
        document.querySelector("button").click();
        await updated;
        return !errors.length && output.textContent === "Review chapter one";
      JS
      puts "PASS quiet fallback and ordinary page action"

      transport = IO.popen([fixture])
      fixture_url = transport.readline.strip
      raise "Unexpected fixture URL" unless %r{\Ahttp://127\.0\.0\.1:\d+/\z}.match?(fixture_url)
      browser.visit(fixture_url, navigator_only)
      browser.check(requests + File.read(File.join(__dir__, "transport.js")))
      puts "PASS UInt8, Int64, UInt64, Float32 and Float64 JSON round trips and refusal boundaries"
    end
  ensure
    browser&.close
    [sample, transport].compact.each do |process|
      Process.kill("TERM", process.pid) unless process.closed?
      process.close
    end
  end
end
