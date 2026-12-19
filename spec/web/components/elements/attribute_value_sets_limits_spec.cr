require "../../spec_helper"
require "../../../../src/components/elements/embedded/img"
require "../../../../src/components/elements/embedded/media"
require "../../../../src/components/elements/forms/form"
require "../../../../src/components/elements/forms/input"
require "../../../../src/components/elements/document/link"
require "../../../../src/components/elements/text/text_semantics"

# Each value in *list_of_accepted_values* is kept as given; *refused_value* raises ArgumentError
# matching *message*. The block sets one value and returns what the element kept.
private def expect_value_set(list_of_accepted_values : Enumerable(String), refused_value : String, message : Regex, & : String -> String?) : Nil
  list_of_accepted_values.each { |value| (yield value).should eq(value) }
  expect_raises(ArgumentError, message) { yield refused_value }
end

private CROSSORIGIN_VALUES = {"anonymous", "use-credentials"}
private PRELOAD_VALUES     = {"none", "metadata", "auto"}
private INPUT_TYPES        = {"text", "password", "email", "number", "tel", "url", "search", "date", "time",
                              "datetime-local", "month", "week", "color", "checkbox", "radio", "file", "submit",
                              "reset", "button", "hidden", "image", "range"}

describe Components::Elements::Img do
  it "keeps loading to lazy and eager" do
    expect_value_set({"lazy", "eager"}, "Lazy", /Invalid loading value: Lazy/) { |value| Components::Elements::Img.new(loading: value)["loading"] }
  end

  it "keeps decoding to sync, async and auto" do
    expect_value_set({"sync", "async", "auto"}, "deferred", /Invalid decoding value: deferred/) { |value| Components::Elements::Img.new(decoding: value)["decoding"] }
  end

  it "keeps crossorigin to anonymous and use-credentials" do
    expect_value_set(CROSSORIGIN_VALUES, "", /Invalid crossorigin value: $/) { |value| Components::Elements::Img.new(crossorigin: value)["crossorigin"] }
  end
end

describe Components::Elements::Video do
  it "keeps preload to none, metadata and auto" do
    expect_value_set(PRELOAD_VALUES, "all", /Invalid preload value: all/) { |value| Components::Elements::Video.new(preload: value)["preload"] }
  end

  it "keeps crossorigin to anonymous and use-credentials" do
    expect_value_set(CROSSORIGIN_VALUES, "true", /Invalid crossorigin value: true/) { |value| Components::Elements::Video.new(crossorigin: value)["crossorigin"] }
  end
end

describe Components::Elements::Audio do
  it "keeps preload to none, metadata and auto" do
    expect_value_set(PRELOAD_VALUES, "all", /Invalid preload value: all/) { |value| Components::Elements::Audio.new(preload: value)["preload"] }
  end

  it "keeps crossorigin to anonymous and use-credentials" do
    expect_value_set(CROSSORIGIN_VALUES, "true", /Invalid crossorigin value: true/) { |value| Components::Elements::Audio.new(crossorigin: value)["crossorigin"] }
  end
end

describe Components::Elements::Track do
  it "keeps kind to the five text track kinds" do
    expect_value_set({"subtitles", "captions", "descriptions", "chapters", "metadata"}, "caption", /Invalid track kind: caption/) { |value| Components::Elements::Track.new(kind: value)["kind"] }
  end
end

describe Components::Elements::Iframe do
  it "keeps loading to lazy and eager" do
    expect_value_set({"lazy", "eager"}, "auto", /Invalid loading value: auto/) { |value| Components::Elements::Iframe.new(loading: value)["loading"] }
  end
end

describe Components::Elements::Form do
  it "keeps enctype to the three form encodings" do
    expect_value_set({"application/x-www-form-urlencoded", "multipart/form-data", "text/plain"}, "application/json", /Invalid enctype: application\/json/) { |value| Components::Elements::Form.new(enctype: value)["enctype"] }
  end

  it "keeps autocomplete to on and off" do
    expect_value_set({"on", "off"}, "ON", /Invalid autocomplete value: ON/) { |value| Components::Elements::Form.new(autocomplete: value)["autocomplete"] }
  end

  it "keeps method to GET and POST in any case" do
    expect_value_set({"GET", "get", "POST", "Post"}, "PUT", /Invalid form method: PUT/) { |value| Components::Elements::Form.new(method: value)["method"] }
  end

  it "keeps method dialog in any case" do
    expect_value_set({"dialog", "DIALOG"}, "dialogue", /Invalid form method: dialogue/) { |value| Components::Elements::Form.new(method: value)["method"] }
  end
end

describe Components::Elements::Input do
  it "keeps type to the 22 listed input types, compared case-sensitively" do
    expect_value_set(INPUT_TYPES, "datetime", /Invalid input type: datetime/) { |value| Components::Elements::Input.new(type: value)["type"] }
    expect_raises(ArgumentError, /Invalid input type: Text/) { Components::Elements::Input.new(type: "Text") }
  end
end

describe "MIME type attributes" do
  it "keep a one-character type and subtype on source, embed, object and link" do
    Components::Elements::Source.new(type: "a/b")["type"].should eq("a/b")
    Components::Elements::Embed.new(type: "a/b")["type"].should eq("a/b")
    Components::Elements::Object.new(type: "a/b")["type"].should eq("a/b")
    Components::Elements::Link.new(type: "a/b")["type"].should eq("a/b")
  end

  it "refuse an empty type, an empty subtype and a parameter" do
    {"/b", "a/", "text/html; charset=utf-8"}.each do |value|
      expect_raises(ArgumentError, /Invalid MIME type format/) { Components::Elements::Source.new(type: value) }
      expect_raises(ArgumentError, /Invalid MIME type format/) { Components::Elements::Embed.new(type: value) }
      expect_raises(ArgumentError, /Invalid MIME type format/) { Components::Elements::Object.new(type: value) }
      expect_raises(ArgumentError, /Invalid MIME type format/) { Components::Elements::Link.new(type: value) }
    end
  end
end

describe Components::Elements::Link do
  it "keeps a preload's as to the twelve destinations" do
    destinations = {"audio", "document", "embed", "fetch", "font", "image", "object", "script", "style", "track", "video", "worker"}
    expect_value_set(destinations, "iframe", /Invalid 'as' value for preload: iframe/) { |value| Components::Elements::Link.preload("/a", value)["as"] }
  end
end

describe "required non-empty values" do
  it "keep a one-character param name and value and refuse an empty one" do
    Components::Elements::Param.new(name: "n", value: "v")["value"].should eq("v")
    expect_raises(ArgumentError, /param element requires both name and value attributes/) { Components::Elements::Param.new(name: "") }
    expect_raises(ArgumentError, /param element requires both name and value attributes/) { Components::Elements::Param.new(value: "") }
  end

  it "keep a one-character data value and refuse an empty one" do
    Components::Elements::Data.new(value: "1")["value"].should eq("1")
    expect_raises(ArgumentError, /data element requires a value attribute/) { Components::Elements::Data.new(value: "") }
  end
end
