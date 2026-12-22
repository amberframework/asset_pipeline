require "../../spec_helper"
require "../../../../src/ui"
require "io/stapled"
require "../../../../src/components/base/stateful_component"
require "../../../../src/components/elements/grouping/div"
require "../../../../src/components/reactive/reactive_handler"
require "../../../../src/components/reactive/reactive_component"

private alias LimitHandler = Components::Reactive::ReactiveHandler
private alias Wire = HTTP::WebSocket::Protocol
private INCOMING = "Components::Reactive::ReactiveHandler::IncomingMessage"

private class LimitComponent < Components::Component
  def render_content : String
    "ready"
  end

  def increment(_event : JSON::Any) : Nil
    raise "Counter unavailable"
  end
end

private class LimitCounter < Components::StatefulComponent
  protected def initialize_state : Nil
    set_state("count", 0_i64)
  end

  def render_content : String
    "count #{get_state("count")}"
  end

  def increment(_event : JSON::Any) : Nil
    set_state("count", (get_state("count").try(&.as_i64?) || 0_i64) + 1_i64)
  end
end

private class LimitReactiveComponent < Components::Reactive::ReactiveComponent
  protected def initialize_state : Nil
  end

  def render_content : String
    "live"
  end
end

private def post_action(handler : LimitHandler, body : IO?, headers : HTTP::Headers = HTTP::Headers.new) : HTTP::Status
  request = HTTP::Request.new("POST", "/components/action", headers, body)
  response = HTTP::Server::Response.new(IO::Memory.new)
  handler.call(HTTP::Server::Context.new(request, response))
  response.close
  response.status
end

private record ActionResult, status : HTTP::Status, headers : HTTP::Headers, body : String

# Keeps the status, headers and JSON body of one fallback action.
private def post_reply(handler : LimitHandler, body : IO?, headers : HTTP::Headers = HTTP::Headers.new) : ActionResult
  request = HTTP::Request.new("POST", "/components/action", headers, body)
  output = IO::Memory.new
  response = HTTP::Server::Response.new(output)
  handler.call(HTTP::Server::Context.new(request, response))
  response.close
  ActionResult.new(response.status, response.headers, output.to_s.split("\r\n\r\n", 2).last)
end

# Asserts a 413 with Connection: close and the exact error body.
private def expect_body_refused(handler : LimitHandler, body : IO?, limit : UInt32, headers : HTTP::Headers = HTTP::Headers.new) : Nil
  reply = post_reply(handler, body, headers)
  reply.status.should eq(HTTP::Status::PAYLOAD_TOO_LARGE)
  reply.headers["Connection"].should eq("close")
  reply.body.should eq(%({"success":false,"error":"HTTP action body exceeds #{limit} bytes"}))
end

private def failure_json(message : String) : String
  %({"success":false,"error":#{message.to_json}})
end

private def error_reply(message : String) : String
  %({"type":"error","message":#{message.to_json}})
end

private def padded_action(component : LimitComponent, bytes : UInt32) : IO::Memory
  action = %({"componentId":"#{component.component_id}","method":"refresh","event":"é"})
  IO::Memory.new(action + " " * (bytes - action.bytesize.to_u32))
end

private def upgrade_socket(handler : LimitHandler, io : IO) : Nil
  headers = HTTP::Headers{
    "Host"                  => "localhost",
    "Connection"            => "Upgrade",
    "Upgrade"               => "websocket",
    "Sec-WebSocket-Version" => "13",
    "Sec-WebSocket-Key"     => "dGhlIHNhbXBsZSBub25jZQ==",
  }
  request = HTTP::Request.new("GET", "/components/ws", headers)
  response = HTTP::Server::Response.new(IO::Memory.new)
  handler.call(HTTP::Server::Context.new(request, response))
  response.status.should eq(HTTP::Status::SWITCHING_PROTOCOLS)
  upgrade = response.upgrade_handler || raise "Missing WebSocket upgrade"
  upgrade.call(io)
end

# Run the server's upgrade callback on masked client frames and decode its wire reply.
private def exchange_frames(handler : LimitHandler, & : Wire ->) : Wire
  input = IO::Memory.new
  output = IO::Memory.new
  yield Wire.new(input, masked: true, sync_close: false)
  input.rewind
  upgrade_socket(handler, IO::Stapled.new(input, output))
  output.rewind
  Wire.new(output, masked: true, sync_close: false)
end

private def read_reply(wire : Wire) : String
  buffer = Bytes.new(512)
  packet = wire.receive(buffer)
  packet.opcode.should eq(Wire::Opcode::TEXT)
  String.new(buffer[0, packet.size])
end

# Returns the close code and the reason text of the next frame.
private def close_frame(wire : Wire) : {UInt16, String}
  buffer = Bytes.new(125)
  packet = wire.receive(buffer)
  packet.opcode.should eq(Wire::Opcode::CLOSE)
  reason = IO::Memory.new(buffer[0, packet.size])
  {reason.read_bytes(UInt16, IO::ByteFormat::NetworkEndian), reason.gets_to_end}
end

private def padded_ping(bytes : UInt32) : String
  ping = %({"type":"ping","note":"é"})
  ping + " " * (bytes - ping.bytesize.to_u32)
end

describe Components::Reactive::ReactiveHandler do
  describe ".new" do
    it "keeps existing path and fallback options alongside the limits" do
      handler = LimitHandler.new("/stream", "/action", false, max_sessions: 3_u16)
      handler.websocket_path.should eq("/stream")
      handler.enable_http_fallback?.should be_false
      handler.max_sessions.should eq(3_u16)
    end

    context "at the boundary: representable byte limits" do
      it "allows a zero budget and the largest IO::Memory payload without preallocation" do
        empty = LimitHandler.new(max_body_bytes: 0_u32, max_message_bytes: 0_u32)
        expect_body_refused(empty, IO::Memory.new("0"), 0_u32)
        close_frame(exchange_frames(empty, &.send("0"))).should eq({1009_u16, "WebSocket message exceeds 0 bytes"})
        largest = LimitHandler.new(max_body_bytes: 2_147_483_646_u32, max_message_bytes: 2_147_483_646_u32)
        rejected = post_reply(largest, IO::Memory.new("{}"))
        rejected.status.should eq(HTTP::Status::BAD_REQUEST)
        rejected.body.should eq(failure_json("componentId must be nonempty"))
        read_reply(exchange_frames(largest, &.send(%({"type":"ping"})))).should eq(%({"type":"pong"}))
      end

      it "lets only empty payloads through a zero budget" do
        empty = LimitHandler.new(max_body_bytes: 0_u32, max_message_bytes: 0_u32)
        reply = post_reply(empty, IO::Memory.new)
        reply.status.should eq(HTTP::Status::BAD_REQUEST)
        reply.body.should match(/\A\{"success":false,"error":"Expected BeginObject but was EOF at line 1, column 1\\n/)
        wire = exchange_frames(empty) do |client|
          client.send("")
          client.send(Bytes.empty)
          client.ping("after")
        end
        read_reply(wire).should match(/\A\{"type":"error","message":"Failed to process message: Expected BeginObject but was EOF at line 1, column 1\\n/)
        buffer = Bytes.new(125)
        pong = wire.receive(buffer)
        pong.opcode.should eq(Wire::Opcode::PONG)
        String.new(buffer[0, pong.size]).should eq("after")
      end

      it "accepts the largest session and component caps without preallocation" do
        LimitHandler.new(max_sessions: UInt16::MAX).max_sessions.should eq(65_535_u16)
        component = LimitComponent.new
        begin
          LimitHandler.new(max_components: UInt16::MAX)
          LimitHandler.register_component(component)
          LimitHandler.component_registered?(component.component_id).should be_true
        ensure
          LimitHandler.unregister_component(component.component_id)
          LimitHandler.new(max_components: LimitHandler::DEFAULT_MAX_COMPONENTS)
        end
      end
    end

    context "just past the boundary: unrepresentable byte limits" do
      it "names the option and limit before accepting traffic" do
        expect_raises(ArgumentError, /\Amax_message_bytes must be at most 2147483646 bytes, got 2147483647\z/) do
          LimitHandler.new(max_message_bytes: 2_147_483_647_u32)
        end
        expect_raises(ArgumentError, /\Amax_body_bytes must be at most 2147483646 bytes, got 2147483647\z/) do
          LimitHandler.new(max_body_bytes: 2_147_483_647_u32)
        end
        expect_raises(ArgumentError, /\Amax_body_bytes must be at most 2147483646 bytes, got 4294967295\z/) do
          LimitHandler.new(max_body_bytes: UInt32::MAX)
        end
        expect_raises(ArgumentError, /\Amax_message_bytes must be at most 2147483646 bytes, got 4294967295\z/) do
          LimitHandler.new(max_message_bytes: UInt32::MAX)
        end
      end

      it "leaves the component cap unchanged when a byte limit is refused" do
        initial = LimitHandler.registered_components.to_u16
        extra = LimitComponent.new
        begin
          expect_raises(ArgumentError, /\Amax_body_bytes must be at most 2147483646 bytes, got 2147483647\z/) do
            LimitHandler.new(max_body_bytes: 2_147_483_647_u32, max_components: initial)
          end
          LimitHandler.register_component(extra)
          LimitHandler.component_registered?(extra.component_id).should be_true
          LimitHandler.unregister_component("not-registered")
          LimitHandler.registered_components.should eq(initial + 1)
        ensure
          LimitHandler.unregister_component(extra.component_id)
        end
      end
    end
  end

  describe "#call" do
    it "processes an ordinary ping on the upgraded connection" do
      wire = exchange_frames(LimitHandler.new, &.send(%({"type":"ping"})))
      read_reply(wire).should eq(%({"type":"pong"}))
    end

    it "replies with an update after a WebSocket action and names an unknown method" do
      counter = LimitCounter.new
      LimitHandler.register_component(counter)
      begin
        target = counter.component_id.to_json
        wire = exchange_frames(LimitHandler.new) do |client|
          client.send(%({"type":"action","componentId":#{target},"method":"increment","event":{}}))
          client.send(%({"type":"action","componentId":#{target},"method":"vanish","event":{}}))
        end
        update = JSON.parse(read_reply(wire))
        update["type"].should eq("update")
        update["componentId"].should eq(counter.component_id)
        update["state"]["count"].should eq(1)
        read_reply(wire).should eq(error_reply("Method not found: vanish"))
      ensure
        LimitHandler.unregister_component(counter.component_id)
      end
    end

    it "preserves action errors on both transports and leaves the socket usable" do
      component = LimitComponent.new
      LimitHandler.register_component(component)
      begin
        action = %({"type":"action","componentId":#{component.component_id.to_json},"method":"increment","event":{}})
        handler = LimitHandler.new
        failed = post_reply(handler, IO::Memory.new(action))
        failed.status.should eq(HTTP::Status::BAD_REQUEST)
        failed.body.should eq(failure_json("Counter unavailable"))
        wire = exchange_frames(handler) do |client|
          client.send(action)
          client.send(%({"type":"ping"}))
        end
        read_reply(wire).should contain("Action failed: Counter unavailable")
        read_reply(wire).should eq(%({"type":"pong"}))
      ensure
        LimitHandler.unregister_component(component.component_id)
      end
    end

    context "at the boundary: HTTP fallback" do
      it "passes a minimal action to component lookup within a custom limit" do
        action = %({"componentId":"a","method":"b"})
        handler = LimitHandler.new(max_body_bytes: action.bytesize.to_u32)
        post_action(handler, IO::Memory.new(action)).should eq(HTTP::Status::NOT_FOUND)
        expect_body_refused(handler, IO::Memory.new(action + " "), action.bytesize.to_u32)
      end

      it "dispatches a 65,536-byte action" do
        component = LimitComponent.new
        LimitHandler.register_component(component)
        begin
          post_action(LimitHandler.new, padded_action(component, 65_536_u32)).should eq(HTTP::Status::OK)
        ensure
          LimitHandler.unregister_component(component.component_id)
        end
      end

      it "dispatches a 65,536-byte action that declares its length" do
        component = LimitComponent.new
        LimitHandler.register_component(component)
        begin
          headers = HTTP::Headers{"Content-Length" => "65536"}
          post_action(LimitHandler.new, padded_action(component, 65_536_u32), headers).should eq(HTTP::Status::OK)
        ensure
          LimitHandler.unregister_component(component.component_id)
        end
      end
    end

    context "just past the boundary: HTTP fallback" do
      it "rejects missing and empty bodies" do
        post_action(LimitHandler.new, nil).should eq(HTTP::Status::BAD_REQUEST)
        post_action(LimitHandler.new, IO::Memory.new).should eq(HTTP::Status::BAD_REQUEST)
        {nil, IO::Memory.new}.each do |body|
          post_reply(LimitHandler.new, body).body.should match(/\A\{"success":false,"error":"Expected BeginObject but was EOF at line 1, column 1\\n/)
        end
      end

      it "refuses the first extra byte even without a content length" do
        body = padded_action(LimitComponent.new, 65_537_u32)
        reply = post_reply(LimitHandler.new, body)
        reply.status.should eq(HTTP::Status::PAYLOAD_TOO_LARGE)
        reply.headers["Connection"].should eq("close")
        reply.body.should eq(failure_json("HTTP action body exceeds 65536 bytes"))
        body.pos.should eq(65_537)
      end

      it "refuses a declared 65,537-byte body before reading it" do
        body = padded_action(LimitComponent.new, 65_537_u32)
        headers = HTTP::Headers{"Content-Length" => "65537"}
        expect_body_refused(LimitHandler.new, body, 65_536_u32, headers)
        body.pos.should eq(0)
      end

      it "refuses a body longer than its declared length once it passes the limit" do
        body = padded_action(LimitComponent.new, 65_537_u32)
        headers = HTTP::Headers{"Content-Length" => "10"}
        expect_body_refused(LimitHandler.new, body, 65_536_u32, headers)
        body.pos.should eq(65_537)
      end

      it "refuses declared lengths above Int64::MAX up to UInt64::MAX with 413" do
        {"9223372036854775808", "18446744073709551615"}.each do |length|
          body = IO::Memory.new("x")
          reply = post_reply(LimitHandler.new, body, HTTP::Headers{"Content-Length" => length})
          reply.status.should eq(HTTP::Status::PAYLOAD_TOO_LARGE)
          reply.headers["Connection"].should eq("close")
          reply.body.should eq(failure_json("HTTP action body exceeds 65536 bytes"))
          body.pos.should eq(0)
        end
      end

      it "rejects an unparsable or conflicting Content-Length with 400" do
        list_of_headers = {"18446744073709551616", "-1", "abc"}.map { |length| HTTP::Headers{"Content-Length" => length} }
        conflicting = HTTP::Headers.new
        conflicting.add("Content-Length", "2")
        conflicting.add("Content-Length", "3")
        (list_of_headers.to_a << conflicting).each do |headers|
          body = IO::Memory.new("{}")
          reply = post_reply(LimitHandler.new, body, headers)
          reply.status.should eq(HTTP::Status::BAD_REQUEST)
          reply.body.should eq(failure_json("Content-Length must be one unsigned decimal integer"))
          body.pos.should eq(0)
        end
      end

      it "rejects malformed JSON and invalid UTF-8 with 400" do
        {
          IO::Memory.new("{")               => "Unexpected token: <EOF> at line 1, column 2",
          IO::Memory.new(Bytes[0xff, 0xfe]) => "Unexpected char '\uFFFD' at line 1, column 1",
        }.each do |body, message|
          reply = post_reply(LimitHandler.new, body)
          reply.status.should eq(HTTP::Status::BAD_REQUEST)
          reply.body.should eq(failure_json(message))
        end
      end

      it "stops reading an unbounded stream after a single extra byte" do
        body = IO::Memory.new("x" * 100_000)
        expect_body_refused(LimitHandler.new(max_body_bytes: 1_u32), body, 1_u32)
        body.pos.should eq(2)
      end

      it "refuses a huge declared body before reading it" do
        body = IO::Memory.new("x")
        headers = HTTP::Headers{"Content-Length" => "9223372036854775807"}
        expect_body_refused(LimitHandler.new, body, 65_536_u32, headers)
        body.pos.should eq(0)
      end

      it "rejects a missing or empty componentId before component lookup" do
        [%({"method":"refresh"}), %({"componentId":"","method":"refresh"})].each do |action|
          reply = post_reply(LimitHandler.new, IO::Memory.new(action))
          reply.status.should eq(HTTP::Status::BAD_REQUEST)
          reply.body.should eq(failure_json("componentId must be nonempty"))
          reply.status.should_not eq(HTTP::Status::NOT_FOUND)
        end
      end

      it "rejects a missing or empty method before component lookup" do
        [%({"componentId":"a"}), %({"componentId":"a","method":""})].each do |action|
          reply = post_reply(LimitHandler.new, IO::Memory.new(action))
          reply.status.should eq(HTTP::Status::BAD_REQUEST)
          reply.body.should eq(failure_json("method must be nonempty"))
        end
      end
    end

    context "at the boundary: WebSocket messages" do
      it "echoes empty and 125-byte ping frames independently of the data budget" do
        wire = exchange_frames(LimitHandler.new(max_message_bytes: 1_u32)) do |client|
          client.ping
          client.ping("p" * 125)
        end
        buffer = Bytes.new(125)
        empty = wire.receive(buffer)
        empty.opcode.should eq(Wire::Opcode::PONG)
        empty.size.should eq(0)
        reply = wire.receive(buffer)
        reply.opcode.should eq(Wire::Opcode::PONG)
        reply.size.should eq(125)
        String.new(buffer).should eq("p" * 125)
      end

      # Before Crystal 1.22.0, HTTP::WebSocket#run ignored continuation frames and wrote a ping
      # into the same buffer as a fragmented message, so a fragmented message never arrived whole
      # (crystal-lang/crystal, src/http/web_socket.cr at 1.21.1). The handler cannot repair that,
      # so accepting fragments runs on 1.22.0+; the fragment byte count is checked on every version.
      {% if compare_versions(Crystal::VERSION, "1.22.0") >= 0 %}
        it "accepts a 15-byte ping split over two fragments at a custom limit" do
          wire = exchange_frames(LimitHandler.new(max_message_bytes: 15_u32)) do |client|
            client.send(%({"type":).to_slice, :text, Wire::Flags::None)
            client.send(%("ping"}).to_slice, :continuation)
          end
          read_reply(wire).should eq(%({"type":"pong"}))
        end

        it "accepts a split 15-byte ping across a control frame at a custom limit" do
          wire = exchange_frames(LimitHandler.new(max_message_bytes: 15_u32)) do |client|
            client.send(%({"type":).to_slice, :text, Wire::Flags::None)
            client.ping("echo")
            client.send(%("ping"}).to_slice, :continuation)
            client.send(%({"type":"ping"} ))
          end
          wire.receive(Bytes.new(125)).opcode.should eq(Wire::Opcode::PONG)
          read_reply(wire).should eq(%({"type":"pong"}))
          close_frame(wire).should eq({1009_u16, "WebSocket message exceeds 15 bytes"})
        end
      {% else %}
        pending "accepts a 15-byte ping split over two fragments at a custom limit (needs Crystal 1.22.0+)"
        pending "accepts a split 15-byte ping across a control frame at a custom limit (needs Crystal 1.22.0+)"
      {% end %}

      it "accepts exactly 65,536 bytes and resets the budget before the next message" do
        wire = exchange_frames(LimitHandler.new) do |client|
          client.send(padded_ping(65_536_u32))
          client.send(%({"type":"ping"}))
        end
        read_reply(wire).should eq(%({"type":"pong"}))
        read_reply(wire).should eq(%({"type":"pong"}))
      end
    end

    context "just past the boundary: WebSocket messages" do
      it "reports an empty text message as a processing error" do
        wire = exchange_frames(LimitHandler.new, &.send(""))
        read_reply(wire).should match(/\A\{"type":"error","message":"Failed to process message: Expected BeginObject but was EOF at line 1, column 1\\n/)
      end

      it "reports malformed JSON and invalid UTF-8 and keeps the socket usable" do
        wire = exchange_frames(LimitHandler.new) do |client|
          client.send("{")
          client.send("[]")
          client.send("null")
          client.send(Bytes[0xff, 0xfe], :text)
          client.send(%({"type":"ping"}))
        end
        {"Unexpected token: <EOF> at line 1, column 2",
         "Expected BeginObject but was BeginArray at line 1, column 2\n  parsing #{INCOMING} at line 1, column 1",
         "Expected BeginObject but was Null at line 1, column 1\n  parsing #{INCOMING} at line 0, column 0",
         "Unexpected char '\uFFFD' at line 1, column 1"}.each do |message|
          read_reply(wire).should eq(error_reply("Failed to process message: #{message}"))
        end
        read_reply(wire).should eq(%({"type":"pong"}))
      end

      it "reports each missing action field and an unknown type with its own error" do
        wire = exchange_frames(LimitHandler.new) do |client|
          client.send(%({"type":"action","componentId":"c","method":"m"}))
          client.send(%({"type":"action","componentId":"c","method":"m","event":null}))
          client.send(%({"type":"action","method":"m","event":{}}))
          client.send(%({"type":"action","componentId":"","method":"m","event":{}}))
          client.send(%({"type":"action","componentId":"c","event":{}}))
          client.send(%({"type":"action","componentId":"c","method":"","event":{}}))
          client.send(%({"type":"bogus"}))
        end
        read_reply(wire).should eq(error_reply("Failed to process message: Missing event"))
        read_reply(wire).should eq(error_reply("Component not found: c"))
        2.times { read_reply(wire).should eq(error_reply("Failed to process message: componentId must be nonempty")) }
        2.times { read_reply(wire).should eq(error_reply("Failed to process message: method must be nonempty")) }
        read_reply(wire).should eq(error_reply("Unknown message type: bogus"))
      end

      it "refuses a 16-byte ping split over two fragments at a custom limit" do
        wire = exchange_frames(LimitHandler.new(max_message_bytes: 15_u32)) do |client|
          client.send(%({"type":).to_slice, :text, Wire::Flags::None)
          client.send(%("ping"} ).to_slice, :continuation)
        end
        close_frame(wire).should eq({1009_u16, "WebSocket message exceeds 15 bytes"})
      end

      it "closes on the first chunk of a 100,000-byte frame without reading the rest" do
        input = IO::Memory.new
        Wire.new(input, masked: true, sync_close: false).send("x" * 100_000)
        input.rewind
        output = IO::Memory.new
        upgrade_socket(LimitHandler.new(max_message_bytes: 1_u32), IO::Stapled.new(input, output))
        input.pos.should be < 100_000
        output.rewind
        close_frame(Wire.new(output, masked: true, sync_close: false)).should eq({1009_u16, "WebSocket message exceeds 1 bytes"})
      end

      it "refuses a 126-byte or fragmented control frame" do
        oversized = exchange_frames(LimitHandler.new, &.ping("p" * 126))
        close_frame(oversized).should eq({1002_u16, ""})
        unfinished = exchange_frames(LimitHandler.new) do |client|
          client.send("p".to_slice, :ping, Wire::Flags::None)
        end
        close_frame(unfinished).should eq({1002_u16, ""})
      end

      it "refuses a 4,097-byte ping and 126-byte or fragmented pong and close frames" do
        close_frame(exchange_frames(LimitHandler.new, &.ping("p" * 4_097))).should eq({1002_u16, ""})
        close_frame(exchange_frames(LimitHandler.new, &.pong("p" * 126))).should eq({1002_u16, ""})
        close_frame(exchange_frames(LimitHandler.new, &.send(Bytes.new(126), :close))).should eq({1002_u16, ""})
        unfinished = exchange_frames(LimitHandler.new) do |client|
          client.send("p".to_slice, :pong, Wire::Flags::None)
        end
        close_frame(unfinished).should eq({1002_u16, ""})
      end

      it "counts binary messages against the same budget" do
        wire = exchange_frames(LimitHandler.new(max_message_bytes: 1_u32)) do |client|
          client.send(Bytes.new(1))
          client.ping
          client.send(Bytes.new(2))
        end
        wire.receive(Bytes.new(125)).opcode.should eq(Wire::Opcode::PONG)
        close_frame(wire).should eq({1009_u16, "WebSocket message exceeds 1 bytes"})
      end

      it "closes on 65,537 bytes of UTF-8 text" do
        wire = exchange_frames(LimitHandler.new) { |client| client.send(padded_ping(65_537_u32)) }
        close_frame(wire).should eq({1009_u16, "WebSocket message exceeds 65536 bytes"})
      end

      it "counts continuation bytes even before a final fragment arrives" do
        wire = exchange_frames(LimitHandler.new) do |client|
          client.send(padded_ping(65_536_u32).to_slice, :text, Wire::Flags::None)
          client.send(" ".to_slice, :continuation, Wire::Flags::None)
        end
        close_frame(wire).should eq({1009_u16, "WebSocket message exceeds 65536 bytes"})
      end
    end
  end
end

# Park each upgraded connection on its next read so the default capacity can
# be exercised without requiring 2,048 open file descriptors on the test host.
private class OpenSessionInput < IO::Memory
  getter? waiting = false

  def initialize(index : UInt16, @ready : Channel(Bool), @release : Channel(Nil))
    super()
    Wire.new(self, masked: true, sync_close: false).send(%({"type":"register","sessionId":"slot-#{index}","components":[]}))
    rewind
  end

  def read(slice : Bytes) : Int32
    count = super
    if count.zero?
      @waiting = true
      @ready.send(true)
      @release.receive?
    end
    count
  end
end

private def with_live_socket(handler : LimitHandler, & : Wire ->) : Nil
  UNIXSocket.pair do |server, client|
    client.read_timeout = 10.seconds
    finished = Channel(Exception?).new(1)
    spawn(name: "Reactive session under test") do
      upgrade_socket(handler, server)
      finished.send(nil)
    rescue ex
      finished.send(ex)
    ensure
      server.close
    end
    begin
      yield Wire.new(client, masked: true, sync_close: false)
    ensure
      client.close
      if error = finished.receive
        raise error
      end
    end
  end
end

private def register_session(wire : Wire, session_id : String) : String
  wire.send(%({"type":"register","sessionId":#{session_id.to_json},"components":[]}))
  read_reply(wire)
end

describe Components::Reactive::ReactiveHandler do
  describe ".active_sessions" do
    it "counts registered sessions and excludes a socket that only pings" do
      with_live_socket(LimitHandler.new) do |client|
        client.send(%({"type":"ping"}))
        read_reply(client).should contain("pong")
        LimitHandler.active_sessions.should eq(0)
        register_session(client, "ready").should contain("registered")
        LimitHandler.active_sessions.should eq(1)
      end
    end

    context "at the boundary: one socket per session" do
      it "keeps one ID per live socket and frees it on disconnect" do
        handler = LimitHandler.new
        handler.max_sessions.should eq(1_024_u16)
        LimitHandler.active_sessions.should eq(0)
        with_live_socket(handler) do |client|
          register_session(client, "first").should contain(%("type":"registered"))
          LimitHandler.active_sessions.should eq(1)
          register_session(client, "second").should contain(%("sessionId":"second"))
          LimitHandler.active_sessions.should eq(1)
          register_session(client, "a").should eq(%({"sessionId":"a","type":"registered","components":[]}))
          LimitHandler.active_sessions.should eq(1)
        end
        LimitHandler.active_sessions.should eq(0)
      end

      it "hands a shared ID to the newer socket and keeps it when the older one leaves" do
        component = LimitComponent.new
        LimitHandler.register_component(component)
        subscribe = %({"type":"register","sessionId":"shared","components":[#{component.component_id.to_json}]})
        begin
          with_live_socket(LimitHandler.new) do |newer|
            with_live_socket(LimitHandler.new) do |older|
              older.send(subscribe)
              read_reply(older).should contain("registered")
              newer.send(subscribe)
              read_reply(newer).should contain("registered")
              LimitHandler.active_sessions.should eq(1)
              register_session(older, "other").should contain(%("sessionId":"other"))
              LimitHandler.active_sessions.should eq(2)
            end
            LimitHandler.active_sessions.should eq(1)
            LimitHandler.broadcast_update(component.component_id, "kept")
            read_reply(newer).should contain(%("html":"kept"))
          end
          LimitHandler.active_sessions.should eq(0)
        ensure
          LimitHandler.unregister_component(component.component_id)
        end
      end

      it "keeps the newer socket's ID when the older one disconnects without re-registering" do
        component = LimitComponent.new
        LimitHandler.register_component(component)
        subscribe = %({"type":"register","sessionId":"shared","components":[#{component.component_id.to_json}]})
        begin
          with_live_socket(LimitHandler.new) do |newer|
            with_live_socket(LimitHandler.new) do |older|
              older.send(subscribe)
              read_reply(older).should contain("registered")
              newer.send(subscribe)
              read_reply(newer).should contain("registered")
            end
            LimitHandler.active_sessions.should eq(1)
            LimitHandler.broadcast_update(component.component_id, "still here")
            read_reply(newer).should contain(%("html":"still here"))
          end
          LimitHandler.active_sessions.should eq(0)
        ensure
          LimitHandler.unregister_component(component.component_id)
        end
      end
    end

    context "at the boundary: default session capacity" do
      it "holds 1,024 registered sessions and refuses the next socket before registration" do
        handler = LimitHandler.new
        ready = Channel(Bool).new(1_024)
        release = Channel(Nil).new
        finished = Channel(Nil).new(1_024)
        1_024_u16.times do |index|
          input = OpenSessionInput.new(index, ready, release)
          spawn(name: "Open reactive session #{index}") do
            upgrade_socket(handler, IO::Stapled.new(input, IO::Memory.new))
          ensure
            ready.send(false) unless input.waiting?
            finished.send(nil)
          end
        end
        begin
          1_024.times { ready.receive.should be_true }
          LimitHandler.active_sessions.should eq(1_024)
          close_frame(exchange_frames(handler, &.send(""))).should eq({1013_u16, "Open sessions cannot exceed 1024"})
          LimitHandler.active_sessions.should eq(1_024)
        ensure
          release.close
          1_024.times { finished.receive }
        end
        LimitHandler.active_sessions.should eq(0)
      end
    end

    context "at the boundary: two open sessions" do
      it "admits the last socket, refuses a third with 1013 and reuses the released slot" do
        handler = LimitHandler.new(max_sessions: 2_u16)
        with_live_socket(handler) do |first|
          register_session(first, "one").should contain(%("type":"registered"))
          with_live_socket(handler) do |second|
            register_session(second, "two").should contain(%("type":"registered"))
            LimitHandler.active_sessions.should eq(2)
            refused = exchange_frames(handler, &.send(%({"type":"ping"})))
            close_frame(refused).should eq({1013_u16, "Open sessions cannot exceed 2"})
            LimitHandler.active_sessions.should eq(2)
          end
          LimitHandler.active_sessions.should eq(1)
          with_live_socket(handler) do |replacement|
            register_session(replacement, "replacement").should contain(%("type":"registered"))
            LimitHandler.active_sessions.should eq(2)
          end
        end
        LimitHandler.active_sessions.should eq(0)
      end
    end

    context "just past the boundary: no session slots" do
      it "refuses the first socket at zero" do
        handler = LimitHandler.new(max_sessions: 0_u16)
        close_frame(exchange_frames(handler, &.send(""))).should eq({1013_u16, "Open sessions cannot exceed 0"})
        LimitHandler.active_sessions.should eq(0)
      end

      it "takes no slot for a refused handshake" do
        handler = LimitHandler.new(max_sessions: 1_u16)
        headers = HTTP::Headers{"Host" => "localhost", "Connection" => "Upgrade", "Upgrade" => "websocket", "Sec-WebSocket-Version" => "13"}
        response = HTTP::Server::Response.new(IO::Memory.new)
        handler.call(HTTP::Server::Context.new(HTTP::Request.new("GET", "/components/ws", headers), response))
        response.status.should eq(HTTP::Status::BAD_REQUEST)
        response.upgrade_handler.should be_nil
        read_reply(exchange_frames(handler, &.send(%({"type":"ping"})))).should eq(%({"type":"pong"}))
      end

      it "counts open sockets before registration and releases them after a size refusal" do
        handler = LimitHandler.new(max_sessions: 1_u16, max_message_bytes: 15_u32)
        with_live_socket(handler) do |first|
          first.send(%({"type":"ping"}))
          read_reply(first).should eq(%({"type":"pong"}))
          close_frame(exchange_frames(handler, &.send(""))).should eq({1013_u16, "Open sessions cannot exceed 1"})
          first.send(%({"type":"ping"} ))
          close_frame(first).should eq({1009_u16, "WebSocket message exceeds 15 bytes"})
        end
        read_reply(exchange_frames(handler, &.send(%({"type":"ping"})))).should eq(%({"type":"pong"}))
      end

      it "rejects missing components and non-string IDs before mutating the registry" do
        with_live_socket(LimitHandler.new) do |client|
          client.send(%({"type":"register","sessionId":"a"}))
          read_reply(client).should eq(error_reply("Failed to process message: Missing components"))
          client.send(%({"type":"register","sessionId":null,"components":[]}))
          read_reply(client).should eq(error_reply("Failed to process message: sessionId must be nonempty"))
          client.send(%({"type":"register","sessionId":1,"components":[]}))
          read_reply(client).should eq(error_reply("Failed to process message: Expected String but was Int at line 1, column 33\n  parsing #{INCOMING}#sessionId at line 1, column 20"))
          LimitHandler.active_sessions.should eq(0)
        end
      end

      it "rejects empty and missing IDs before mutating the registry" do
        with_live_socket(LimitHandler.new) do |client|
          error = register_session(client, "")
          error.should_not contain("registered")
          error.should contain("sessionId must be nonempty")
          client.send(%({"type":"register","components":[]}))
          read_reply(client).should contain("sessionId must be nonempty")
          LimitHandler.active_sessions.should eq(0)
        end
      end
    end
  end

  describe ".register_component" do
    it "makes a registered component available for an HTTP action" do
      component = LimitComponent.new
      LimitHandler.register_component(component)
      begin
        post_action(LimitHandler.new, padded_action(component, 256_u32)).should eq(HTTP::Status::OK)
      ensure
        LimitHandler.unregister_component(component.component_id)
      end
      post_action(LimitHandler.new, padded_action(component, 256_u32)).should eq(HTTP::Status::NOT_FOUND)
    end

    context "at the boundary: default component capacity" do
      it "admits 10,000 components, permits an existing ID and refuses the next new ID" do
        initial = LimitHandler.registered_components
        list_of_components = Array.new(10_000 - initial) { LimitComponent.new }
        extra = LimitComponent.new
        begin
          list_of_components.each { |component| LimitHandler.register_component(component) }
          LimitHandler.registered_components.should eq(10_000)
          LimitHandler.register_component(list_of_components.last)
          expect_raises(LimitHandler::CapacityError, /\ARegistered components cannot exceed 10000\z/) do
            LimitHandler.register_component(extra)
          end
          LimitHandler.registered_components.should eq(10_000)
          LimitHandler.unregister_component(list_of_components.last.component_id)
          LimitHandler.registered_components.should eq(9_999)
          LimitHandler.register_component(extra)
          LimitHandler.registered_components.should eq(10_000)
        ensure
          list_of_components.each { |component| LimitHandler.unregister_component(component.component_id) }
          LimitHandler.unregister_component(extra.component_id)
        end
        LimitHandler.registered_components.should eq(initial)
      end
    end

    context "just past the boundary: a custom shared component cap" do
      it "keeps the explicit cap across default handlers and rejects lowering it past occupancy" do
        initial = LimitHandler.registered_components.to_u16
        limit = initial + 1_u16
        component = LimitComponent.new
        extra = LimitComponent.new
        begin
          LimitHandler.new(max_components: limit)
          LimitHandler.register_component(component)
          LimitHandler.new
          expect_raises(LimitHandler::CapacityError, /\ARegistered components cannot exceed #{limit}\z/) do
            LimitHandler.register_component(extra)
          end
          expect_raises(LimitHandler::CapacityError, /\Amax_components #{initial} is below the registered count #{limit}\z/) do
            LimitHandler.new(max_components: initial)
          end
          LimitHandler.registered_components.should eq(limit)
          LimitHandler.unregister_component(component.component_id)
          LimitHandler.new(max_components: initial)
          expect_raises(LimitHandler::CapacityError, /\ARegistered components cannot exceed #{initial}\z/) do
            LimitHandler.register_component(extra)
          end
          LimitHandler.registered_components.should eq(initial)
        ensure
          LimitHandler.unregister_component(component.component_id)
          LimitHandler.unregister_component(extra.component_id)
          LimitHandler.new(max_components: LimitHandler::DEFAULT_MAX_COMPONENTS)
        end
      end

      it "raises CapacityError from ReactiveComponent#register when the registry is full" do
        initial = LimitHandler.registered_components.to_u16
        component = LimitReactiveComponent.new
        begin
          LimitHandler.new(max_components: initial)
          expect_raises(LimitHandler::CapacityError, /\ARegistered components cannot exceed #{initial}\z/) do
            component.register
          end
          LimitHandler.component_registered?(component.component_id).should be_false
        ensure
          component.unregister
          LimitHandler.new(max_components: LimitHandler::DEFAULT_MAX_COMPONENTS)
        end
      end
    end
  end

  describe ".broadcast_update" do
    it "routes a component update to the registered socket" do
      component = LimitComponent.new
      LimitHandler.register_component(component)
      begin
        with_live_socket(LimitHandler.new) do |client|
          client.send(%({"type":"register","sessionId":"viewer","components":[#{component.component_id.to_json}]}))
          read_reply(client).should contain("registered")
          LimitHandler.broadcast_update(component.component_id, "updated")
          read_reply(client).should contain(%("html":"updated"))
        end
      ensure
        LimitHandler.unregister_component(component.component_id)
      end
    end

    context "at the boundary: a single remaining slot" do
      it "sends no update to an empty subscription list" do
        with_live_socket(LimitHandler.new(max_sessions: 1_u16)) do |client|
          register_session(client, "viewer").should contain("registered")
          LimitHandler.broadcast_update("missing", "ignored")
          client.send(%({"type":"ping"}))
          read_reply(client).should eq(%({"type":"pong"}))
        end
      end
    end

    context "just past the boundary: a replaced subscription" do
      it "stops sending to the component removed on re-registration" do
        component = LimitComponent.new
        LimitHandler.register_component(component)
        begin
          with_live_socket(LimitHandler.new) do |client|
            client.send(%({"type":"register","sessionId":"viewer","components":[#{component.component_id.to_json}]}))
            read_reply(client).should contain("registered")
            register_session(client, "viewer").should contain("registered")
            LimitHandler.broadcast_update(component.component_id, "stale")
            client.send(%({"type":"ping"}))
            reply = read_reply(client)
            reply.should_not contain("stale")
            reply.should eq(%({"type":"pong"}))
          end
        ensure
          LimitHandler.unregister_component(component.component_id)
        end
      end
    end
  end
end

private class ReactivePet < Components::Reactive::ReactiveComponent
  getter? adopted = false

  def render_content : String
    status = UI::Label.new(adopted? ? "Adopted" : "Looking").identified("status")
    render_view(UI::VStack.new.identified("list") << status)
  end

  property? broadcast = false

  def increment(_event : JSON::Any) : Nil
    @adopted = true
    if broadcast?
      set_state("status", JSON::Any.new("Adopted"))
    else
      mark_changed!
    end
  end
end

private struct PatchReply
  include JSON::Serializable
  getter events : Array(UI::PatchEvent)
end

describe UI::Web::ReactiveView do
  describe "#render_view" do
    it "delivers the same change and cancellation over HTTP, socket actions and broadcasts" do
      %w(http socket broadcast).each do |transport|
        pet = ReactivePet.new
        pet.broadcast = transport != "socket"
        pet.register
        begin
          pet.render
          calls = [] of String
          pet.on_patch("status") { |event| calls << event.view_id; event.prevent_default }
          pet.on_patch("list") { |event| calls << "list"; event.stop_propagation }
          pet.on_patch { calls << "screen" }
          action = %({"type":"action","componentId":#{pet.component_id.to_json},"method":"increment","event":{}})
          if transport == "http"
            payload = post_reply(LimitHandler.new, IO::Memory.new(action)).body
          else
            wire = exchange_frames(LimitHandler.new) do |client|
              client.send(%({"type":"register","sessionId":"pets","components":[#{pet.component_id.to_json}]}))
              client.send(action)
            end
            read_reply(wire).should contain("registered")
            buffer = Bytes.new(8_192)
            packet = wire.receive(buffer)
            payload = String.new(buffer[0, packet.size])
          end
          payload.should contain(%("kind":"property_changed"))
          reply = PatchReply.from_json(payload)
          reply.events.size.should eq(1)
          event = reply.events.first
          {event.view_id, event.path, event.property_name, event.old_value, event.new_value}.should eq({"status", [0_u32], "text", "Looking", "Adopted"})
          event.default_prevented?.should be_true
          event.propagation_stopped?.should be_true
          calls.should eq(%w(status list))
        ensure
          pet.unregister
        end
      end
    end

    context "at the boundary" do
      it "sends no initial or unchanged events and retains the same screen" do
        pet = ReactivePet.new
        pet.render
        pet.patch_events.should be_empty
        pet.render
        pet.patch_events.should be_empty
      end
    end

    context "just past the boundary" do
      it "does not replay an event after removing its listener" do
        pet = ReactivePet.new
        pet.render
        listener = pet.on_patch { |event| event.prevent_default }
        pet.remove_patch_listener(listener)
        pet.render_view(UI::Label.new("Next"))
        pet.patch_events.first.default_prevented?.should be_false
        pet.render_view(UI::Label.new("Next"))
        pet.patch_events.should be_empty
      end
    end
  end
end

describe Components::Reactive::ReactiveComponent do
  describe "#push_update" do
    it "consumes the current dirty batch once" do
      pet = ReactivePet.new
      pet.render
      pet.increment(JSON::Any.new(nil))
      pet.changed?.should be_true
      pet.push_update
      pet.changed?.should be_false
      pet.patch_events.first.new_value.should eq("Adopted")
    end

    context "at the boundary" do
      it "clears a dirty batch with no visible change" do
        pet = ReactivePet.new
        pet.render
        pet.mark_changed!
        pet.push_update
        pet.patch_events.should be_empty
        pet.changed?.should be_false
      end
    end

    context "just past the boundary" do
      it "skips a clean component" do
        pet = ReactivePet.new
        pet.push_update
        pet.patch_events.should be_empty
      end
    end
  end

  describe "#update_state" do
    it "defers the only patch until the outer batch returns" do
      pet = ReactivePet.new
      pet.render
      pet.update_state do
        pet.auto_update.should be_false
        pet.update_state { pet.increment(JSON::Any.new(nil)) }
        pet.patch_events.should be_empty
      end
      pet.auto_update.should be_true
      pet.patch_events.size.should eq(1)
    end

    context "at the boundary" do
      it "keeps manual mode across an empty batch" do
        pet = ReactivePet.new
        pet.auto_update = false
        pet.update_state { }
        pet.auto_update.should be_false
      end
    end

    context "just past the boundary" do
      it "restores automatic mode when a batch fails" do
        pet = ReactivePet.new
        expect_raises(ArgumentError, "Refused") { pet.update_state { raise ArgumentError.new("Refused") } }
        pet.auto_update.should be_true
      end
    end
  end

  describe "#broadcast_update" do
    it "publishes a typed batch on demand" do
      pet = ReactivePet.new
      pet.render
      pet.increment(JSON::Any.new(nil))
      pet.broadcast_update
      pet.patch_events.first.kind.property_changed?.should be_true
    end

    context "at the boundary" do
      it "can mount during the first broadcast" do
        pet = ReactivePet.new
        pet.broadcast_update
        pet.patch_events.should be_empty
      end
    end

    context "just past the boundary" do
      it "does not replay a previous broadcast" do
        pet = ReactivePet.new
        pet.render
        pet.increment(JSON::Any.new(nil))
        pet.broadcast_update
        pet.broadcast_update
        pet.patch_events.should be_empty
      end
    end
  end
end

describe Components::Reactive::ReactiveSession do
  describe "#get_component" do
    it "returns the retained component and its registrations" do
      session = Components::Reactive::ReactiveSession.new(HTTP::WebSocket.new(IO::Memory.new))
      pet = ReactivePet.new
      pet.render
      seen = [] of String
      pet.on_patch { |event| seen << event.view_id }
      session.register_component("pet", pet)
      retained = session.get_component("pet")
      retained.should be(pet)
      if retained.is_a?(ReactivePet)
        retained.increment(JSON::Any.new(nil))
        retained.render
      end
      seen.should eq(["status"])
      session.cleanup
      session.get_component("pet").should be_nil
    end

    context "at the boundary" do
      it "returns nil until a subscription has a component" do
        session = Components::Reactive::ReactiveSession.new(HTTP::WebSocket.new(IO::Memory.new))
        session.register_component("pet")
        session.get_component("pet").should be_nil
        pet = ReactivePet.new
        pet.on_patch("status") { }
        session.set_component("pet", pet)
        retained = session.get_component("pet").as?(ReactivePet)
        retained.try(&.listener_count).should eq(1)
      end
    end

    context "just past the boundary" do
      it "cannot find an unregistered ID" do
        session = Components::Reactive::ReactiveSession.new(HTTP::WebSocket.new(IO::Memory.new))
        pet = ReactivePet.new
        pet.on_patch { }
        session.register_component("pet", pet)
        session.get_component("missing").should be_nil
        pet.listener_count.should eq(1)
      end
    end
  end

  describe "#send_message" do
    it "serializes event flags on the wire" do
      io = IO::Memory.new
      session = Components::Reactive::ReactiveSession.new(HTTP::WebSocket.new(io))
      change = UI::PatchEvent.new(:inserted, "a", [1_u32])
      change.prevent_default
      session.send_message(Components::Reactive::ViewUpdate.new("pet", "", nil, [change]))
      io.rewind
      reply = PatchReply.from_json(read_reply(Wire.new(io, masked: true)))
      reply.events.first.default_prevented?.should be_true
    end

    context "at the boundary" do
      it "preserves an empty event batch" do
        io = IO::Memory.new
        session = Components::Reactive::ReactiveSession.new(HTTP::WebSocket.new(io))
        session.send_message(Components::Reactive::ViewUpdate.new("pet", "", nil, [] of UI::PatchEvent))
        io.rewind
        PatchReply.from_json(read_reply(Wire.new(io, masked: true))).events.should be_empty
      end
    end

    context "just past the boundary" do
      it "leaves a closed connection untouched" do
        io = IO::Memory.new
        session = Components::Reactive::ReactiveSession.new(HTTP::WebSocket.new(io))
        io.close
        session.send_message(Components::Reactive::ViewUpdate.new("pet", "", nil, nil))
        io.to_s.should be_empty
      end
    end
  end
end
