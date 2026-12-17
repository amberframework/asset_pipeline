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
  capture_tool = <<~JS
    window.capturedTools = [];
    Object.defineProperty(navigator, "modelContext", {value: {
      registerTool(tool) { capturedTools.push(tool); }
    }});
  JS
  navigator_only = capture_tool + <<~JS
    Object.defineProperty(document, "modelContext", {value: undefined});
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
      puts "PASS empty input through Amber CSRF, decoded default and missing body refusal"

      browser.visit(url, navigator_only)
      browser.check(round_trip)
      puts "PASS exact validator, CSRF and HTTP errors, rejected fetch sensitivity"
      puts "PASS native and navigator preview boundaries, explicit IDs, authorization and zero-fetch refusals"
      puts "PASS changing getter and custom serializer preserve the validated story"
      puts "PASS authenticated HTTP 400 boundaries, missing CSRF header and valid retry"
      browser.check(<<~JS)
        const lookup = capturedTools.find(t => t.name === "stories.find");
        const controller = new AbortController();
        const signal = controller.signal;
        const send = window.fetch;
        let forwarded;
        window.fetch = (url, options) => {
          forwarded = options.signal;
          return send(url, options);
        };
        try {
          const result = await lookup.execute({story_id: 255}, {signal});
          if (forwarded !== signal || signal.aborted || result.story_id !== 255 ||
              result.title !== "Review chapter one") return false;
        } finally {
          window.fetch = send;
        }
        const reason = new DOMException("Editor canceled story lookup", "AbortError");
        controller.abort(reason);
        if (!signal.aborted || signal.reason !== reason) return false;
        try { await lookup.execute({story_id: 255}, {signal}); }
        catch (error) {
          return error === reason && error.name === "AbortError" && error.message === "Editor canceled story lookup";
        }
        return false;
      JS
      puts "PASS active signal and exact canceled signal reason"
      browser.call("Network.clearBrowserCookies")
      browser.check(<<~JS)
        try { await capturedTools.find(t => t.name === "stories.find").execute({story_id: 255}); }
        catch (e) { return e.constructor === Error && e.message === "WebMCP request failed (401)"; }
        return false;
      JS
      puts "PASS navigator registration, session call, cancellation and expired session"

      observe = <<~JS
        window.errors = [];
        window.warnings = [];
        console.warn = (...args) => warnings.push(args);
        for (const event of ["error", "unhandledrejection"]) addEventListener(event, e => errors.push(e.type));
      JS
      ordinary_action = <<~JS
        const output = document.querySelector("output");
        const updated = new Promise(resolve => new MutationObserver(resolve).observe(output, {childList: true}));
        document.querySelector("button").click();
        await updated;
        await new Promise(resolve => setTimeout(resolve, 0));
        if (errors.length) throw Error(errors.join(", "));
        return output.textContent === "Review chapter one";
      JS
      browser.visit(url, observe + <<~JS)
        for (const owner of [document, navigator]) Object.defineProperty(owner, "modelContext", {value: undefined});
      JS
      browser.check(ordinary_action)
      browser.check("return warnings.length === 0;")
      puts "PASS quiet fallback and ordinary page action"

      # Exercise the generated module, including its top-level promise handler.
      %w[reject throw readiness].each do |failure|
        browser.visit(url, observe + <<~JS)
          window.refusal = new DOMException("Registration denied", "NotAllowedError");
          window.calls = [];
          Object.defineProperty(navigator, "modelContext", {value: {
            registerTool() { calls.push("unexpected fallback"); }
          }});
          Object.defineProperty(document, "modelContext", {value: {
            registerTool({name}) {
              calls.push(name);
              if ("#{failure}" === "throw") throw refusal;
              if ("#{failure}" === "reject") return Promise.reject(refusal);
            },
            waitForToolsUntil(ready) {
              window.ready = ready;
              if ("#{failure}" === "readiness") return Promise.reject(refusal);
            }
          }});
        JS
        browser.check(ordinary_action)
        browser.check(<<~JS)
          if (!(window.ready instanceof Promise)) throw Error("Missing readiness promise");
          await window.ready;
          const expected = "#{failure}" === "readiness"
            ? ["WebMCP registration failed"] : calls.map(name => "WebMCP registration failed for " + name);
          return calls.join() === "stories.find,stories.preview" && warnings.length === expected.length &&
            expected.every(message => warnings.some(([text, error]) => text === message && error === refusal)) &&
            !errors.length;
        JS
        puts "PASS registration #{failure}, exact diagnostic, ordinary action and zero unhandled errors"
      end

      # Supply malformed declarations directly to the browser's second URL check.
      browser.visit(url, observe + navigator_only)
      registration = File.read(File.expand_path("../../src/asset_pipeline/web_mcp/register.js", __dir__))
      browser.check(registration + <<~JS)
        const calls = [];
        navigator.modelContext.registerTool = ({name}) => {
          calls.push(name);
          if (name === "duplicate") throw Error("Already registered");
        };
        await registerPageTools([
          {name: "relative", endpoint: "stories"},
          {name: "remote", endpoint: "//example.invalid/stories"},
          {name: "duplicate", endpoint: "/"},
          {name: "sibling", endpoint: "/"}
        ]);
        if (calls.join() !== "duplicate,sibling" || warnings.length !== 3) return false;
        for (const name of ["relative", "remote"]) {
          const [, error] = warnings.find(([msg]) => msg === "WebMCP registration failed for " + name);
          if (error.constructor !== TypeError || error.message !== "Invalid WebMCP endpoint") return false;
        }
        return warnings.some(([msg, e]) => msg === "WebMCP registration failed for duplicate" &&
          e.message === "Already registered") && !errors.length;
      JS
      puts "PASS browser endpoint validation and independent sibling registration"

      transport = IO.popen([fixture])
      fixture_url = transport.readline.strip
      raise "Unexpected fixture URL" unless %r{\Ahttp://127\.0\.0\.1:\d+/\z}.match?(fixture_url)
      # A partial document API must still select the callable navigator API.
      browser.visit(fixture_url, capture_tool + <<~JS)
        Object.defineProperty(document, "modelContext", {value: {registerTool: null}});
      JS
      browser.check(requests + File.read(File.join(__dir__, "transport.js")))
      puts "PASS Int/UInt 8, 16, 32, 64, 128, Float32/64, null, defaults, dense and sparse array boundaries"
      puts "PASS paired UTF-16 echo, malformed string and hidden required field refusals before fetch"
      puts "PASS nested array accessors and custom serializers preserve the validated elements"
    end
  ensure
    browser&.close
    [sample, transport].compact.each do |process|
      Process.kill("TERM", process.pid) unless process.closed?
      process.close
    end
  end
end
