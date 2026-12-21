require "../../spec_helper"
require "io/stapled"
require "../../../../src/components/base/stateful_component"
require "../../../../src/components/elements/grouping/div"
require "../../../../src/components/reactive/reactive_handler"

private alias LimitHandler = Components::Reactive::ReactiveHandler
private alias Wire = HTTP::WebSocket::Protocol

private class LimitComponent < Components::Component
  def render_content : String
    "ready"
  end

  def increment(_event : JSON::Any) : Nil
    raise "Counter unavailable"
  end
end

private def post_action(handler : LimitHandler, body : IO?, headers : HTTP::Headers = HTTP::Headers.new) : HTTP::Status
  request = HTTP::Request.new("POST", "/components/action", headers, body)
  response = HTTP::Server::Response.new(IO::Memory.new)
  handler.call(HTTP::Server::Context.new(request, response))
  response.close
  response.status
end

private def padded_action(component : LimitComponent, bytes : Int32) : IO::Memory
  action = %({"componentId":"#{component.component_id}","method":"refresh","event":"é"})
  IO::Memory.new(action + " " * (bytes - action.bytesize))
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

private def close_code(wire : Wire) : UInt16
  buffer = Bytes.new(125)
  packet = wire.receive(buffer)
  packet.opcode.should eq(Wire::Opcode::CLOSE)
  IO::Memory.new(buffer[0, packet.size]).read_bytes(UInt16, IO::ByteFormat::NetworkEndian)
end

private def padded_ping(bytes : Int32) : String
  ping = %({"type":"ping","note":"é"})
  ping + " " * (bytes - ping.bytesize)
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
        post_action(empty, IO::Memory.new("0")).should eq(HTTP::Status::PAYLOAD_TOO_LARGE)
        close_code(exchange_frames(empty, &.send("0"))).should eq(1009_u16)
        largest = LimitHandler.new(max_body_bytes: 2_147_483_646_u32, max_message_bytes: 2_147_483_646_u32)
        post_action(largest, IO::Memory.new("{}")).should eq(HTTP::Status::BAD_REQUEST)
        read_reply(exchange_frames(largest, &.send(%({"type":"ping"})))).should eq(%({"type":"pong"}))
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
      end
    end
  end

  describe "#call" do
    it "processes an ordinary ping on the upgraded connection" do
      wire = exchange_frames(LimitHandler.new, &.send(%({"type":"ping"})))
      read_reply(wire).should eq(%({"type":"pong"}))
    end

    it "preserves action errors on both transports and leaves the socket usable" do
      component = LimitComponent.new
      LimitHandler.register_component(component)
      begin
        action = %({"type":"action","componentId":#{component.component_id.to_json},"method":"increment","event":{}})
        handler = LimitHandler.new
        post_action(handler, IO::Memory.new(action)).should eq(HTTP::Status::BAD_REQUEST)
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
        post_action(handler, IO::Memory.new(action + " ")).should eq(HTTP::Status::PAYLOAD_TOO_LARGE)
      end

      it "dispatches a 65,536-byte action" do
        component = LimitComponent.new
        LimitHandler.register_component(component)
        begin
          post_action(LimitHandler.new, padded_action(component, 65_536)).should eq(HTTP::Status::OK)
        ensure
          LimitHandler.unregister_component(component.component_id)
        end
      end
    end

    context "just past the boundary: HTTP fallback" do
      it "rejects missing and empty bodies" do
        post_action(LimitHandler.new, nil).should eq(HTTP::Status::BAD_REQUEST)
        post_action(LimitHandler.new, IO::Memory.new).should eq(HTTP::Status::BAD_REQUEST)
      end

      it "refuses the first extra byte even without a content length" do
        body = padded_action(LimitComponent.new, 65_537)
        post_action(LimitHandler.new, body).should eq(HTTP::Status::PAYLOAD_TOO_LARGE)
        body.pos.should eq(65_537)
      end

      it "stops reading an unbounded stream after a single extra byte" do
        body = IO::Memory.new("x" * 100_000)
        post_action(LimitHandler.new(max_body_bytes: 1_u32), body).should eq(HTTP::Status::PAYLOAD_TOO_LARGE)
        body.pos.should eq(2)
      end

      it "refuses a huge declared body before reading it" do
        body = IO::Memory.new("x")
        headers = HTTP::Headers{"Content-Length" => "9223372036854775807"}
        post_action(LimitHandler.new, body, headers).should eq(HTTP::Status::PAYLOAD_TOO_LARGE)
        body.pos.should eq(0)
      end

      it "rejects an action with missing fields before component lookup" do
        response = post_action(LimitHandler.new, IO::Memory.new("{}"))
        response.should_not eq(HTTP::Status::NOT_FOUND)
        response.should eq(HTTP::Status::BAD_REQUEST)
      end
    end

    context "at the boundary: WebSocket messages" do
      it "echoes empty and 125-byte ping frames independently of the data budget" do
        wire = exchange_frames(LimitHandler.new(max_message_bytes: 1_u32)) do |client|
          client.ping
          client.ping("p" * 125)
        end
        buffer = Bytes.new(125)
        wire.receive(buffer).size.should eq(0)
        reply = wire.receive(buffer)
        reply.opcode.should eq(Wire::Opcode::PONG)
        reply.size.should eq(125)
        String.new(buffer).should eq("p" * 125)
      end

      # Before Crystal 1.22.0, HTTP::WebSocket#run wrote a ping into the same buffer as a
      # fragmented message and cleared both, so the first fragment was lost (crystal-lang/crystal,
      # src/http/web_socket.cr at 1.21.1). The handler cannot repair that, so this edge runs on 1.22.0+.
      {% if compare_versions(Crystal::VERSION, "1.22.0") >= 0 %}
        it "accepts a split 15-byte ping across a control frame at a custom limit" do
          wire = exchange_frames(LimitHandler.new(max_message_bytes: 15_u32)) do |client|
            client.send(%({"type":).to_slice, :text, Wire::Flags::None)
            client.ping("echo")
            client.send(%("ping"}).to_slice, :continuation)
            client.send(%({"type":"ping"} ))
          end
          wire.receive(Bytes.new(125)).opcode.should eq(Wire::Opcode::PONG)
          read_reply(wire).should eq(%({"type":"pong"}))
          close_code(wire).should eq(1009_u16)
        end
      {% else %}
        pending "accepts a split 15-byte ping across a control frame at a custom limit (needs Crystal 1.22.0+)"
      {% end %}

      it "accepts exactly 65,536 bytes and resets the budget before the next message" do
        wire = exchange_frames(LimitHandler.new) do |client|
          client.send(padded_ping(65_536))
          client.send(%({"type":"ping"}))
        end
        read_reply(wire).should eq(%({"type":"pong"}))
        read_reply(wire).should eq(%({"type":"pong"}))
      end
    end

    context "just past the boundary: WebSocket messages" do
      it "reports an empty text message as a processing error" do
        wire = exchange_frames(LimitHandler.new, &.send(""))
        read_reply(wire).should contain(%("type":"error"))
      end

      it "refuses a 126-byte or fragmented control frame" do
        oversized = exchange_frames(LimitHandler.new, &.ping("p" * 126))
        close_code(oversized).should eq(1002_u16)
        unfinished = exchange_frames(LimitHandler.new) do |client|
          client.send("p".to_slice, :ping, Wire::Flags::None)
        end
        close_code(unfinished).should eq(1002_u16)
      end

      it "counts binary messages against the same budget" do
        wire = exchange_frames(LimitHandler.new(max_message_bytes: 1_u32)) do |client|
          client.send(Bytes.new(1))
          client.ping
          client.send(Bytes.new(2))
        end
        wire.receive(Bytes.new(125)).opcode.should eq(Wire::Opcode::PONG)
        close_code(wire).should eq(1009_u16)
      end

      it "closes on 65,537 bytes of UTF-8 text" do
        wire = exchange_frames(LimitHandler.new) { |client| client.send(padded_ping(65_537)) }
        close_code(wire).should eq(1009_u16)
      end

      it "counts continuation bytes even before a final fragment arrives" do
        wire = exchange_frames(LimitHandler.new) do |client|
          client.send(padded_ping(65_536).to_slice, :text, Wire::Flags::None)
          client.send(" ".to_slice, :continuation, Wire::Flags::None)
        end
        close_code(wire).should eq(1009_u16)
      end
    end
  end
end

# Park each upgraded connection on its next read so the default capacity can
# be exercised without requiring 2,048 open file descriptors on the test host.
private class OpenSessionInput < IO::Memory
  getter? waiting = false

  def initialize(index : Int32, @ready : Channel(Bool), @release : Channel(Nil))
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
        end
        LimitHandler.active_sessions.should eq(0)
      end
    end

    context "at the boundary: default session capacity" do
      it "holds 1,024 registered sessions and refuses the next socket before registration" do
        handler = LimitHandler.new
        ready = Channel(Bool).new(1_024)
        release = Channel(Nil).new
        finished = Channel(Nil).new(1_024)
        1_024.times do |index|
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
          close_code(exchange_frames(handler, &.send(""))).should eq(1013_u16)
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
            close_code(refused).should eq(1013_u16)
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
        close_code(exchange_frames(handler, &.send(""))).should eq(1013_u16)
        LimitHandler.active_sessions.should eq(0)
      end

      it "counts open sockets before registration and releases them after a size refusal" do
        handler = LimitHandler.new(max_sessions: 1_u16, max_message_bytes: 15_u32)
        with_live_socket(handler) do |first|
          first.send(%({"type":"ping"}))
          read_reply(first).should eq(%({"type":"pong"}))
          close_code(exchange_frames(handler, &.send(""))).should eq(1013_u16)
          first.send(%({"type":"ping"} ))
          close_code(first).should eq(1009_u16)
        end
        read_reply(exchange_frames(handler, &.send(%({"type":"ping"})))).should eq(%({"type":"pong"}))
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
        post_action(LimitHandler.new, padded_action(component, 256)).should eq(HTTP::Status::OK)
      ensure
        LimitHandler.unregister_component(component.component_id)
      end
      post_action(LimitHandler.new, padded_action(component, 256)).should eq(HTTP::Status::NOT_FOUND)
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
