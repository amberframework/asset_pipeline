require "spec"
require "../application"
require "./support/story_body"

private def dispatch(request : HTTP::Request) : HTTP::Client::Response
  output = IO::Memory.new
  response = HTTP::Server::Response.new(output)
  Amber::Server.handler.call(HTTP::Server::Context.new(request, response))
  response.close
  output.rewind
  HTTP::Client::Response.from_io(output)
end

private def editor_headers : HTTP::Headers
  page = dispatch(HTTP::Request.new("GET", "/", HTTP::Headers{"Host" => "127.0.0.1"}))
  page.status.should eq(HTTP::Status::OK)
  cookie = page.headers["Set-Cookie"].partition(';')[0]
  token = page.body.partition(%(<meta name="_csrf" content="))[2].partition('"')[0]
  token.empty?.should be_false
  HTTP::Headers{
    "Host"         => "127.0.0.1",
    "Cookie"       => cookie,
    "Content-Type" => "application/json",
    "X-CSRF-TOKEN" => token,
  }
end

private def lookup_request(headers : HTTP::Headers, document : String = %({"story_id":255}), path : String = "/stories/find") : HTTP::Request
  headers["Content-Length"] = document.bytesize.to_s
  HTTP::Request.new("POST", path, headers, StoryBody.new(document))
end

# Checks the exact bytes retained by either Amber reader after CSRF consumed the stream.
private def assert_empty_document(request : HTTP::Request, expected : String) : Nil
  if original = request.params["_json"]?
    original.should eq(expected)
  else
    request.read_document_body.should eq(expected)
  end
end

describe StoryController do
  describe "loopback access" do
    it "refuses a neighboring Host before starting an editor session" do
      request = HTTP::Request.new("GET", "/", HTTP::Headers{"Host" => "127.0.0.2"})
      dispatch(request).status.should eq(HTTP::Status::FORBIDDEN)
    end

    it "refuses a neighboring Host even with a valid session and token" do
      headers = editor_headers
      headers["Host"] = "127.0.0.2"
      dispatch(lookup_request(headers)).status.should eq(HTTP::Status::FORBIDDEN)
    end

    it "refuses a GET without a Host" do
      dispatch(HTTP::Request.new("GET", "/")).status.should eq(HTTP::Status::FORBIDDEN)
    end

    it "refuses an authenticated POST without a Host" do
      headers = editor_headers
      headers.delete("Host")
      dispatch(lookup_request(headers)).status.should eq(HTTP::Status::FORBIDDEN)
    end
  end

  describe "#preview" do
    context "at the boundary of the three-byte minimum" do
      it "decodes the default story from the smallest accepted empty object" do
        request = lookup_request(editor_headers, "{ }", "/stories/preview")
        body = request.body
        raise "Missing story stream" unless body.is_a?(StoryBody)
        body.pos.should eq(0)
        body.exhausted?.should be_false
        result = dispatch(request)
        body.pos.should eq(3)
        body.exhausted?.should be_true
        assert_empty_document(request, "{ }")
        result.status.should eq(HTTP::Status::OK)
        result.body.should eq(StorySummary.new(255_u8, "Review chapter one").to_json)
      end
    end

    it "keeps the original bytes and the default story at every accepted body length" do
      (3_u8..64_u8).each do |size|
        document = "{\t}".ljust(size)
        request = lookup_request(editor_headers, document, "/stories/preview")
        result = dispatch(request)
        result.status.should eq(HTTP::Status::OK)
        result.body.should eq(StorySummary.new(255_u8, "Review chapter one").to_json)
        assert_empty_document(request, document)
      end
    end

    context "just past the boundary of the declared body length" do
      it "refuses a preview one byte over the document budget" do
        request = lookup_request(editor_headers, "{ }".ljust(65), "/stories/preview")
        result = dispatch(request)
        result.status.should eq(HTTP::Status::BAD_REQUEST)
        result.body.should eq("Request parameters exceed the max_document_body_bytes limit of 64.")
      end

      it "refuses a preview with no declared length" do
        request = lookup_request(editor_headers, "{ }", "/stories/preview")
        request.headers.delete("Content-Length")
        result = dispatch(request)
        result.status.should eq(HTTP::Status::BAD_REQUEST)
        result.body.should be_empty
      end
    end

    it "checks access when the caller overrides the default" do
      request = lookup_request(editor_headers, %({"story_id":254}), "/stories/preview")
      result = dispatch(request)
      result.status.should eq(HTTP::Status::FORBIDDEN)
      result.body.should be_empty
    end

    it "accepts an explicit maximum ID and checks access at zero" do
      request = lookup_request(editor_headers, %({"story_id":255}), "/stories/preview")
      dispatch(request).status.should eq(HTTP::Status::OK)
      first = lookup_request(editor_headers, %({"story_id":0}), "/stories/preview")
      result = dispatch(first)
      result.status.should eq(HTTP::Status::FORBIDDEN)
      result.body.should be_empty
    end

    it "requires the masked token even when the input has no fields" do
      headers = editor_headers
      headers.delete("X-CSRF-TOKEN")
      dispatch(lookup_request(headers, "{ }", "/stories/preview")).status.should eq(HTTP::Status::FORBIDDEN)
    end

    it "refuses the two-byte object below the sample's minimum" do
      request = lookup_request(editor_headers, "{}", "/stories/preview")
      result = dispatch(request)
      result.status.should eq(HTTP::Status::BAD_REQUEST)
      result.body.should be_empty
      request.params["_json"]?.should be_nil
    end

    it "refuses a missing body even when all fields have defaults" do
      request = lookup_request(editor_headers, "", "/stories/preview")
      result = dispatch(request)
      result.status.should eq(HTTP::Status::BAD_REQUEST)
      if request.params.responds_to?(:json_as)
        result.body.should eq("The JSON request body is empty.")
      else
        result.body.should be_empty
      end
    end

    it "refuses an ID one below the UInt8 minimum instead of applying the default" do
      request = lookup_request(editor_headers, %({"story_id":-1}), "/stories/preview")
      result = dispatch(request)
      result.status.should eq(HTTP::Status::BAD_REQUEST)
      result.body.should be_empty
      request.params["_json"]?.should eq(%({"story_id":-1}))
    end

    it "refuses an ID one above the UInt8 maximum" do
      request = lookup_request(editor_headers, %({"story_id":256}), "/stories/preview")
      result = dispatch(request)
      result.status.should eq(HTTP::Status::BAD_REQUEST)
      result.body.should be_empty
    end

    it "refuses a null ID instead of applying the default" do
      request = lookup_request(editor_headers, %({"story_id":null}), "/stories/preview")
      result = dispatch(request)
      result.status.should eq(HTTP::Status::BAD_REQUEST)
      result.body.should be_empty
    end
  end

  {"/stories/preview", "/stories/find"}.each do |path|
    it "rejects the first extra byte of a complete story at #{path}" do
      document = %({"story_id":255} )
      request = lookup_request(editor_headers, document, path)
      request.headers["Content-Length"] = "16"
      body = request.body
      raise "Missing story stream" unless body.is_a?(StoryBody)
      body.exhausted?.should be_false
      body.pos.should eq(0)
      result = dispatch(request)
      body.exhausted?.should be_true
      body.pos.should eq(17)
      result.status.should eq(HTTP::Status::BAD_REQUEST)
      result.body.should be_empty
    end

    it "refuses a four-byte object declared as three at #{path}" do
      request = lookup_request(editor_headers, "{  }", path)
      request.headers["Content-Length"] = "3"
      result = dispatch(request)
      result.status.should eq(HTTP::Status::BAD_REQUEST)
      result.body.should be_empty
    end

    it "enforces the budget at byte 65 even with 64 declared at #{path}" do
      request = lookup_request(editor_headers, "{ }".ljust(65), path)
      request.headers["Content-Length"] = "64"
      result = dispatch(request)
      result.status.should eq(HTTP::Status::BAD_REQUEST)
      result.body.should eq("Request parameters exceed the max_document_body_bytes limit of 64.")
    end

    it "refuses a short stream at #{path} after the final byte" do
      request = lookup_request(editor_headers, "{}", path)
      request.headers["Content-Length"] = "3"
      body = request.body
      raise "Missing story stream" unless body.is_a?(StoryBody)
      body.exhausted?.should be_false
      result = dispatch(request)
      body.exhausted?.should be_true
      body.pos.should eq(2)
      result.status.should eq(HTTP::Status::BAD_REQUEST)
      result.body.should be_empty
    end

    {"€", "éé"}.each do |text|
      it "reads the #{text.bytesize}-byte short Unicode input at #{path} just once" do
        request = lookup_request(editor_headers, text, path)
        body = request.body
        raise "Missing story stream" unless body.is_a?(StoryBody)
        body.pos.should eq(0)
        body.exhausted?.should be_false
        result = dispatch(request)
        body.pos.should eq(text.bytesize)
        body.exhausted?.should be_true
        result.status.should eq(HTTP::Status::BAD_REQUEST)
        if request.params.responds_to?(:json_as)
          result.body.should eq("Invalid JSON request document.")
        else
          result.body.should be_empty
        end
      end
    end
  end

  describe "#find" do
    context "just past the boundary of a required story ID" do
      it "refuses every permitted body length when the ID is absent" do
        (3_u8..64_u8).each do |size|
          document = "{\t}".ljust(size)
          request = lookup_request(editor_headers, document)
          result = dispatch(request)
          result.status.should eq(HTTP::Status::BAD_REQUEST)
          result.body.should be_empty
          assert_empty_document(request, document)
        end
      end

      it "refuses a cached empty object because the story ID is required" do
        request = lookup_request(editor_headers, "{ }")
        result = dispatch(request)
        result.status.should eq(HTTP::Status::BAD_REQUEST)
        result.body.should be_empty
        assert_empty_document(request, "{ }")
      end
    end

    context "at the boundary of the 64-byte budget" do
      it "uses the original story ID after Amber CSRF exhausts the stream" do
        document = %({"story_id":255}).ljust(64)
        request = lookup_request(editor_headers, document)
        body = request.body
        raise "Missing story stream" unless body.is_a?(StoryBody)
        body.pos.should eq(0)
        body.exhausted?.should be_false

        result = dispatch(request)
        body.exhausted?.should be_true
        body.pos.should eq(document.bytesize)
        request.params["_json"]?.should eq(document)
        result.status.should eq(HTTP::Status::OK)
        result.body.should eq(StorySummary.new(255_u8, "Review chapter one").to_json)
      end
    end

    it "refuses a missing token" do
      headers = editor_headers
      headers.delete("X-CSRF-TOKEN")
      request = lookup_request(headers)
      dispatch(request).status.should eq(HTTP::Status::FORBIDDEN)
      # Even this refused request parsed the document before reaching the action.
      request.params["_json"]?.should eq(%({"story_id":255}))
    end

    it "refuses another session's masked token" do
      headers = editor_headers
      headers["X-CSRF-TOKEN"] = editor_headers["X-CSRF-TOKEN"]
      dispatch(lookup_request(headers)).status.should eq(HTTP::Status::FORBIDDEN)
    end

    it "refuses a missing session" do
      headers = editor_headers
      headers.delete("Cookie")
      dispatch(lookup_request(headers)).status.should eq(HTTP::Status::UNAUTHORIZED)
    end

    it "denies access to the neighboring story" do
      dispatch(lookup_request(editor_headers, %({"story_id":254}))).status.should eq(HTTP::Status::FORBIDDEN)
    end

    it "refuses a query parameter that shadows the cached document" do
      request = lookup_request(editor_headers, %({"story_id":254}), "/stories/find?_json=%7B%22story_id%22%3A255%7D")
      dispatch(request).status.should eq(HTTP::Status::BAD_REQUEST)
    end

    it "refuses an unknown document length" do
      request = lookup_request(editor_headers)
      request.headers.delete("Content-Length")
      dispatch(request).status.should eq(HTTP::Status::BAD_REQUEST)
    end

    {
      "one byte over budget"       => %({"story_id":255}).ljust(65),
      "missing body"               => "",
      "missing ID"                 => "{}",
      "quoted ID"                  => %({"story_id":"255"}),
      "extra field"                => %({"story_id":255,"extra":1}),
      "ID outside UInt8"           => %({"story_id":256}),
      "malformed JSON during CSRF" => %({"story_id":),
      "shadowed document"          => %({"story_id":254,"_json":{"story_id":255}}),
    }.each do |label, document|
      it "refuses #{label}" do
        dispatch(lookup_request(editor_headers, document)).status.should eq(HTTP::Status::BAD_REQUEST)
      end
    end
  end
end

describe StoryBody do
  it "marks EOF on the first empty read after the last byte and refuses another read" do
    body = StoryBody.new("x")
    buffer = Bytes.new(1)
    body.read(Bytes.new(0)).should eq(0)
    body.exhausted?.should be_false
    body.read(buffer).should eq(1)
    body.pos.should eq(1)
    body.exhausted?.should be_false
    body.read(buffer).should eq(0)
    body.exhausted?.should be_true
    expect_raises(IO::Error, "Read the story body after EOF") { body.read(buffer) }
    body.pos.should eq(1)
  end
end
