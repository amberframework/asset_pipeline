require "http/server"
require "http/server/handlers/websocket_handler"
require "json"
require "./reactive_session"
require "./action_registry"
require "../base/component"

module Components
  module Reactive
    # HTTP Handler for reactive components
    # This handler can be added to any Crystal web framework's middleware pipeline
    #
    # Example usage in Amber:
    #   pipeline :web do
    #     plug Components::Reactive::ReactiveHandler.new
    #   end
    #
    # The handler manages:
    # 1. WebSocket connections for real-time updates
    # 2. HTTP POST requests for component actions (non-WebSocket fallback)
    # 3. Component lifecycle and state management
    class ReactiveHandler
      include HTTP::Handler

      # Only the application-defined event passes through to ActionRegistry as opaque JSON.
      private struct IncomingMessage
        include JSON::Serializable

        @[JSON::Field(key: "type")]
        getter message_type : String = ""
        @[JSON::Field(key: "sessionId")]
        getter session_id : String = ""
        @[JSON::Field(key: "components")]
        getter list_of_components : Array(String)?
        @[JSON::Field(key: "componentId")]
        getter component_id : String = ""
        getter method : String = ""
        @[JSON::Field(presence: true)]
        getter event : JSON::Any?

        @[JSON::Field(ignore: true)]
        getter? event_present : Bool = false

        def validate_action! : Nil
          raise ArgumentError.new("componentId must be nonempty") if component_id.empty?
          raise ArgumentError.new("method must be nonempty") if method.empty?
        end
      end

      private struct SocketReply
        include JSON::Serializable

        @[JSON::Field(key: "sessionId")]
        getter session_id : String?
        @[JSON::Field(key: "componentId")]
        getter component_id : String?

        def initialize(@type : String, @message : String? = nil, *, @session_id : String? = nil,
                       @components : Array(String)? = nil, @component_id : String? = nil,
                       @html : String? = nil, @state : JSON::Any? = nil)
        end
      end

      private struct ActionReply
        include JSON::Serializable

        @success : Bool = true
        @[JSON::Field(key: "componentId")]
        getter component_id : String
        @[JSON::Field(emit_null: true)]
        getter state : JSON::Any?

        def initialize(@component_id : String, @html : String, @state : JSON::Any?, @events : Array(UI::PatchEvent)?)
        end
      end

      private struct ActionFailure
        include JSON::Serializable

        @success : Bool = false

        def initialize(@error : String)
        end
      end

      DEFAULT_MAX_MESSAGE_BYTES = 65_536_u32
      DEFAULT_MAX_BODY_BYTES    = 65_536_u32
      # IO::Memory requires each write to leave its size strictly below Int32::MAX.
      MAX_PAYLOAD_BYTES = 2_147_483_646_u32

      # Protocol#receive runs before WebSocket appends each fragment to its buffer.
      private class BoundedProtocol < HTTP::WebSocket::Protocol
        @received = 0_u32

        def initialize(io : IO, @limit : UInt32)
          super(io, sync_close: false)
        end

        def receive(buffer : Bytes) : PacketInfo
          packet = super(buffer)
          if packet.opcode.text? || packet.opcode.binary?
            size = packet.size.to_u32
            if size > @limit - @received
              close(HTTP::WebSocket::CloseCode::MessageTooBig, "WebSocket message exceeds #{@limit} bytes")
              raise IO::Error.new("WebSocket message exceeds #{@limit} bytes")
            end
            @received = packet.final ? 0_u32 : @received + size
          elsif !packet.final || packet.size > 125
            close(HTTP::WebSocket::CloseCode::ProtocolError)
            raise IO::Error.new("WebSocket control frames must be final and at most 125 bytes")
          end
          packet
        end
      end

      DEFAULT_MAX_SESSIONS   =  1_024_u16
      DEFAULT_MAX_COMPONENTS = 10_000_u16

      # Raised when registration or configuration would exceed the shared capacity.
      class CapacityError < Exception
      end

      # Application callbacks may raise their own exceptions. Preserve the cause
      # while reporting the existing transport-specific error to the client.
      private class ActionError < Exception
      end

      # Configuration
      getter max_sessions : UInt16
      property websocket_path : String
      property action_path_prefix : String
      property? enable_http_fallback : Bool

      # Preserves the original reader for middleware using the configuration API.
      def enable_http_fallback : Bool
        enable_http_fallback?
      end

      # Class-level session management
      @@sessions = {} of String => ReactiveSession
      @@sessions_mutex = Mutex.new
      @@open_sessions = 0_u16

      # Component instances by ID
      @@components = {} of String => Component
      @@components_mutex = Mutex.new
      @@max_components : UInt16 = DEFAULT_MAX_COMPONENTS

      # Limits each complete WebSocket message and HTTP action body independently.
      # *max_sessions* controls admission against the open socket count, including
      # unregistered connections. Explicit *max_components* changes the shared
      # class registry used by ReactiveComponent#register. Omission preserves it.
      def initialize(
        @websocket_path : String = "/components/ws",
        @action_path_prefix : String = "/components/action",
        @enable_http_fallback : Bool = true,
        *,
        @max_message_bytes : UInt32 = DEFAULT_MAX_MESSAGE_BYTES,
        @max_body_bytes : UInt32 = DEFAULT_MAX_BODY_BYTES,
        @max_sessions : UInt16 = DEFAULT_MAX_SESSIONS,
        max_components : UInt16? = nil,
      )
        validate_byte_limit!("max_message_bytes", @max_message_bytes)
        validate_byte_limit!("max_body_bytes", @max_body_bytes)
        configure_component_capacity(max_components) if max_components
      end

      private def configure_component_capacity(limit : UInt16) : Nil
        @@components_mutex.synchronize do
          if limit < @@components.size
            raise CapacityError.new("max_components #{limit} is below the registered count #{@@components.size}")
          end
          @@max_components = limit
        end
      end

      private def validate_byte_limit!(input : String, limit : UInt32) : Nil
        if limit > MAX_PAYLOAD_BYTES
          raise ArgumentError.new("#{input} must be at most #{MAX_PAYLOAD_BYTES} bytes, got #{limit}")
        end
      end

      # Upgrades WebSocket requests on the configured path, dispatches POST actions
      # under the action prefix when the HTTP fallback is on, and passes every
      # other request to the next handler.
      def call(context : HTTP::Server::Context) : Nil
        request = context.request

        case
        when websocket_upgrade?(request)
          handle_websocket(context)
        when component_action?(request)
          handle_http_action(context)
        else
          call_next(context)
        end
      end

      private def websocket_upgrade?(request : HTTP::Request) : Bool
        request.path == @websocket_path &&
          request.headers["Upgrade"]? == "websocket"
      end

      private def component_action?(request : HTTP::Request) : Bool
        @enable_http_fallback &&
          request.method == "POST" &&
          request.path.starts_with?(@action_path_prefix)
      end

      private def handle_websocket(context : HTTP::Server::Context) : Nil
        # Let the standard handler validate the handshake and write its headers.
        # Only replace the receive loop after a successful upgrade.
        HTTP::WebSocketHandler.new { }.call(context)
        return unless context.response.status == HTTP::Status::SWITCHING_PROTOCOLS
        context.response.upgrade_handler = Proc(IO, Nil).new { |io| run_socket(io) }
      end

      private def run_socket(io : IO) : Nil
        socket = HTTP::WebSocket.new(BoundedProtocol.new(io, @max_message_bytes))
        session = ReactiveSession.new(socket)
        unless reserve_session?
          socket.close(HTTP::WebSocket::CloseCode::TryAgainLater, "Open sessions cannot exceed #{@max_sessions}")
          return
        end
        begin
          socket.on_message { |message| handle_websocket_message(session, message) }
          socket.run
        ensure
          cleanup_session(session)
        end
      end

      private def reserve_session? : Bool
        @@sessions_mutex.synchronize do
          return false if @@open_sessions >= @max_sessions
          @@open_sessions += 1_u16
          true
        end
      end

      private def handle_websocket_message(session : ReactiveSession, message : String) : Nil
        incoming = IncomingMessage.from_json(message)
        case incoming.message_type
        when "register"
          handle_register(session, incoming)
        when "action"
          handle_action(session, incoming)
        when "ping"
          session.socket.send(SocketReply.new("pong").to_json)
        else
          send_error(session, "Unknown message type: #{incoming.message_type}")
        end
      rescue ex : ActionError
        send_error(session, ex.message || "Action failed")
      rescue ex : JSON::ParseException | ArgumentError
        send_error(session, "Failed to process message: #{ex.message}")
      end

      private def send_error(session : ReactiveSession, message : String) : Nil
        session.socket.send(SocketReply.new("error", message).to_json)
      end

      private def handle_register(session : ReactiveSession, incoming : IncomingMessage) : Nil
        session_id = incoming.session_id
        raise ArgumentError.new("sessionId must be nonempty") if session_id.empty?
        list_of_ids = incoming.list_of_components || raise ArgumentError.new("Missing components")

        @@sessions_mutex.synchronize do
          # One socket owns one ID, including across repeated registration.
          release_session_id(session)
          session.id = session_id
          @@sessions[session_id] = session
        end

        # Registration carries the current subscription list.
        session.cleanup
        list_of_ids.each do |component_id|
          if component = get_component(component_id)
            session.register_component(component_id, component)
          end
        end
        session.socket.send(SocketReply.new("registered", session_id: session_id, components: list_of_ids).to_json)
      end

      private def handle_action(session : ReactiveSession, incoming : IncomingMessage) : Nil
        incoming.validate_action!
        raise ArgumentError.new("Missing event") unless incoming.event_present?
        if component = get_component(incoming.component_id)
          execute_component_action(component, incoming.method, incoming.event || JSON::Any.new(nil), session)
        else
          send_error(session, "Component not found: #{incoming.component_id}")
        end
      end

      private def handle_http_action(context : HTTP::Server::Context) : Nil
        response = context.response
        response.content_type = "application/json"
        request = context.request
        # Compare as UInt64 so a declared length above Int64::MAX is refused, not overflowed.
        if (declared_body_bytes(request.headers) || 0_u64) > @max_body_bytes
          return refuse_body(response)
        end
        buffer = IO::Memory.new
        if body = request.body
          copied = IO.copy(body, buffer, @max_body_bytes)
          return refuse_body(response) if copied == @max_body_bytes && body.read_byte
        end
        incoming = IncomingMessage.from_json(buffer.to_s)
        incoming.validate_action!
        if component = get_component(incoming.component_id)
          result = execute_component_action_http(component, incoming.method, incoming.event)
          response.print(result.to_json)
        else
          response.status = HTTP::Status::NOT_FOUND
          response.print(ActionFailure.new("Component not found").to_json)
        end
      rescue ex : JSON::ParseException | ArgumentError | IO::Error | ActionError
        context.response.status = HTTP::Status::BAD_REQUEST
        context.response.print(ActionFailure.new(ex.message || "Invalid action").to_json)
      end

      private def declared_body_bytes(headers : HTTP::Headers) : UInt64?
        HTTP.content_length(headers)
      rescue ArgumentError
        raise ArgumentError.new("Content-Length must be one unsigned decimal integer")
      end

      private def refuse_body(response : HTTP::Server::Response) : Nil
        response.status = HTTP::Status::PAYLOAD_TOO_LARGE
        response.headers["Connection"] = "close"
        response.print(ActionFailure.new("HTTP action body exceeds #{@max_body_bytes} bytes").to_json)
      end

      private def execute_component_action(
        component : Component,
        method : String,
        event_data : JSON::Any,
        session : ReactiveSession,
      ) : Nil
        unless ActionRegistry.execute(component, method, event_data) || dispatch_action(component, method, event_data)
          send_error(session, "Method not found: #{method}")
          return
        end

        # Send update if component changed
        if component.is_a?(StatefulComponent) && component.changed?
          html = component.render.to_s
          events = component.patch_events if component.responds_to?(:patch_events)
          session.send_message(ViewUpdate.new(component.component_id, html, component.state_to_json, events))

          component.reset_changed
        end
      rescue ex
        raise ActionError.new("Action failed: #{ex.message}", cause: ex)
      end

      private def execute_component_action_http(
        component : Component,
        method : String,
        event_data : JSON::Any?,
      ) : ActionReply
        # Keep automatic state setters from consuming the patch in a
        # broadcast before this request can include it in its own reply.
        if component.responds_to?(:auto_update=)
          automatic = component.auto_update
          component.auto_update = false
        end
        unless ActionRegistry.execute(component, method, event_data)
          if event_data
            if method == "receive_message"
              component.receive_message(event_data) if component.responds_to?(:receive_message)
            else
              dispatch_action(component, method, event_data)
            end
          end
        end

        state = nil
        if component.is_a?(StatefulComponent)
          state = component.state_to_json
          component.reset_changed
        end

        html = component.render.to_s
        events = component.patch_events if component.responds_to?(:patch_events)
        ActionReply.new(component.component_id, html, state, events)
      rescue ex
        raise ActionError.new(ex.message, cause: ex)
      ensure
        if component.responds_to?(:auto_update=) && !automatic.nil?
          component.auto_update = automatic
        end
      end

      private def dispatch_action(component : Component, method : String, event_data : JSON::Any) : Bool
        case method
        when "increment"
          component.increment(event_data) if component.responds_to?(:increment)
        when "search"
          component.search(event_data) if component.responds_to?(:search)
        when "send_message"
          component.send_message(event_data) if component.responds_to?(:send_message)
        when "update_draft"
          component.update_draft(event_data) if component.responds_to?(:update_draft)
        else
          return false
        end
        true
      end

      # Called under the session mutex. A reconnect can already own this ID.
      private def release_session_id(session : ReactiveSession) : Nil
        if @@sessions[session.id]? == session
          @@sessions.delete(session.id)
        end
      end

      private def cleanup_session(session : ReactiveSession) : Nil
        @@sessions_mutex.synchronize do
          release_session_id(session)
          @@open_sessions -= 1_u16
        end
        session.cleanup
      end

      # Component management

      private def get_component(component_id : String) : Component?
        @@components_mutex.synchronize do
          @@components[component_id]?
        end
      end

      # Registers or replaces a component by ID. Only a new ID consumes capacity.
      def self.register_component(component : Component) : Nil
        @@components_mutex.synchronize do
          if @@components.size >= @@max_components && !@@components.has_key?(component.component_id)
            raise CapacityError.new("Registered components cannot exceed #{@@max_components}")
          end
          @@components[component.component_id] = component
        end
      end

      # Whether a component with *component_id* is registered now. Specs use
      # it to check their own components without counting everyone else's.
      def self.component_registered?(component_id : String) : Bool
        @@components_mutex.synchronize do
          @@components.has_key?(component_id)
        end
      end

      # Releases a component slot if this ID was registered.
      def self.unregister_component(component_id : String) : Nil
        @@components_mutex.synchronize do
          @@components.delete(component_id)
        end
      end

      # Broadcasts a render and its optional patch batch to subscribers only.
      def self.broadcast_update(component_id : String, html : String, state : JSON::Any? = nil, events : Array(UI::PatchEvent)? = nil) : Nil
        update = ViewUpdate.new(component_id, html, state, events)
        @@sessions_mutex.synchronize do
          @@sessions.each_value do |session|
            session.send_message(update) if session.has_component?(component_id)
          end
        end
      end

      def self.send_to_session(session_id : String, message : Hash | NamedTuple) : Nil
        @@sessions_mutex.synchronize do
          if session = @@sessions[session_id]?
            session.send_message(message)
          end
        end
      end

      # Returns the number of registered session IDs.
      def self.active_sessions : Int32
        @@sessions_mutex.synchronize do
          @@sessions.size
        end
      end

      # Returns the current number of distinct component IDs.
      def self.registered_components : Int32
        @@components_mutex.synchronize do
          @@components.size
        end
      end
    end
  end
end
