require "../../spec_helper"
require "../../../../src/components/reactive/reactive_handler"
require "../../../../src/components/reactive/reactive_component"
require "../../../../src/components/elements/grouping/div"

# Test reactive component
class TestReactiveComponent < Components::Reactive::ReactiveComponent
  def initialize(**attrs)
    super
  end

  protected def initialize_state
    set_state("count", 0)
  end

  def render_content : String
    Components::Elements::Div.new(class: "test-component").build do |div|
      div << "Count: #{get_state("count").try(&.as_i?) || 0}"
    end.render
  end

  def increment(event : JSON::Any)
    count = get_state("count").try(&.as_i?) || 0
    set_state("count", JSON::Any.new(count + 1))
  end
end

describe Components::Reactive::ReactiveHandler do
  it "implements HTTP::Handler interface" do
    handler = Components::Reactive::ReactiveHandler.new
    handler.is_a?(HTTP::Handler).should be_true
  end

  it "can be configured with custom paths" do
    handler = Components::Reactive::ReactiveHandler.new(
      websocket_path: "/custom/ws",
      action_path_prefix: "/custom/action",
      enable_http_fallback: false
    )

    handler.websocket_path.should eq("/custom/ws")
    handler.action_path_prefix.should eq("/custom/action")
    handler.enable_http_fallback.should be_false
  end

  it "passes through non-matching requests" do
    handler = Components::Reactive::ReactiveHandler.new

    # Create a simple next handler
    next_called = false
    handler.next = HTTP::Handler::HandlerProc.new do |context|
      next_called = true
      context.response.print("passed through")
    end

    # Test with non-matching request
    io = IO::Memory.new
    request = HTTP::Request.new("GET", "/other/path")
    response = HTTP::Server::Response.new(io)
    context = HTTP::Server::Context.new(request, response)

    handler.call(context)

    next_called.should be_true
  end

  it "handles HTTP fallback for component actions" do
    handler = Components::Reactive::ReactiveHandler.new

    # Register a test component
    component = TestReactiveComponent.new
    Components::Reactive::ReactiveHandler.register_component(component)

    # Create POST request to action endpoint
    body = {
      componentId: component.component_id,
      method:      "increment",
      event:       {} of String => JSON::Any,
    }.to_json

    io = IO::Memory.new
    request = HTTP::Request.new(
      "POST",
      "/components/action/#{component.component_id}",
      HTTP::Headers{"Content-Type" => "application/json"},
      body
    )
    response = HTTP::Server::Response.new(io)
    context = HTTP::Server::Context.new(request, response)

    handler.call(context)
    response.close

    # Check response
    response.status.should eq(HTTP::Status::OK)

    # Parse the full HTTP response from the IO to extract just the body
    io.rewind
    parsed_response = HTTP::Client::Response.from_io(io)
    result = JSON.parse(parsed_response.body)
    result["success"].as_bool.should be_true
    result["componentId"].as_s.should eq(component.component_id)
    result["html"].as_s.should contain("Count: 1")
  end

  it "returns error for unknown components" do
    handler = Components::Reactive::ReactiveHandler.new

    # Create POST request for non-existent component
    body = {
      componentId: "unknown-component",
      method:      "someMethod",
      event:       {} of String => JSON::Any,
    }.to_json

    io = IO::Memory.new
    request = HTTP::Request.new(
      "POST",
      "/components/action/unknown",
      HTTP::Headers{"Content-Type" => "application/json"},
      body
    )
    response = HTTP::Server::Response.new(io)
    context = HTTP::Server::Context.new(request, response)

    handler.call(context)
    response.close

    # Check error response
    response.status.should eq(HTTP::Status::NOT_FOUND)

    # Parse the full HTTP response from the IO to extract just the body
    io.rewind
    parsed_response = HTTP::Client::Response.from_io(io)
    result = JSON.parse(parsed_response.body)
    result["success"].as_bool.should be_false
    result["error"].as_s.should eq("Component not found")
  end

  describe ".component_registered?" do
    it "answers true for a component it holds" do
      component = TestReactiveComponent.new
      begin
        Components::Reactive::ReactiveHandler.register_component(component)
        Components::Reactive::ReactiveHandler.component_registered?(component.component_id).should be_true
      ensure
        Components::Reactive::ReactiveHandler.unregister_component(component.component_id)
      end
    end

    context "at the boundary: two components registered, then one unregistered" do
      it "manages component registration" do
        component1 = TestReactiveComponent.new
        component2 = TestReactiveComponent.new
        begin
          Components::Reactive::ReactiveHandler.register_component(component1)
          Components::Reactive::ReactiveHandler.register_component(component2)
          Components::Reactive::ReactiveHandler.component_registered?(component1.component_id).should be_true
          Components::Reactive::ReactiveHandler.component_registered?(component2.component_id).should be_true

          Components::Reactive::ReactiveHandler.unregister_component(component1.component_id)
          Components::Reactive::ReactiveHandler.component_registered?(component1.component_id).should be_false
          Components::Reactive::ReactiveHandler.component_registered?(component2.component_id).should be_true
        ensure
          Components::Reactive::ReactiveHandler.unregister_component(component1.component_id)
          Components::Reactive::ReactiveHandler.unregister_component(component2.component_id)
        end
      end
    end

    context "just past the boundary: an id that was never registered and an empty id" do
      it "answers false" do
        Components::Reactive::ReactiveHandler.component_registered?("component-0-0").should be_false
        Components::Reactive::ReactiveHandler.component_registered?("").should be_false
      end
    end
  end

  it "gives every component built in one burst its own id, so registration counts each one (#193)" do
    list_of_ids = Array.new(10_000) { TestReactiveComponent.new.component_id }
    list_of_ids.uniq.size.should eq(list_of_ids.size)
    list_of_ids.each(&.should(match(/\Acomponent-\d+-[0-9a-f]{1,16}\z/)))
  end
end
