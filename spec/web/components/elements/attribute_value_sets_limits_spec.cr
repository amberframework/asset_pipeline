require "../../spec_helper"
require "../../../../src/components/elements/embedded/img"
require "../../../../src/components/elements/embedded/media"
require "../../../../src/components/elements/forms/form"
require "../../../../src/components/elements/forms/input"
require "../../../../src/components/elements/document/link"
require "../../../../src/components/elements/text/text_semantics"
require "../../../../src/components/elements/forms/form_controls"
require "../../../../src/components/elements/void/void_elements"
require "../../../../src/components/elements/document/script"

private CROSSORIGIN_VALUES = ["anonymous", "use-credentials"]
private PRELOAD_VALUES     = ["none", "metadata", "auto"]
private INPUT_TYPES        = ["text", "password", "email", "number", "tel", "url", "search", "date", "time",
                              "datetime-local", "month", "week", "color", "checkbox", "radio", "file", "submit",
                              "reset", "button", "hidden", "image", "range"]

# Each value in *list_of_values* is kept as given. The block sets one value and returns what the element kept.
private def expect_values_kept(list_of_values : Array(String), & : String -> String?) : Nil
  list_of_values.each { |value| (yield value).should eq(value) }
end

# These pin today's value sets. Keywords are matched case-sensitively, and crossorigin="" and
# preload="" are refused, although the HTML Living Standard (2.3.3, 2.5.4, 4.8.11.5) makes keywords
# ASCII case-insensitive and gives "" a state; issue #202 tracks the change. Script async and defer
# accept "true" and "false" and refuse their own names, unlike boolean attributes (2.3.2); issue
# #203 tracks it. The MIME type check is narrower than the MIME Sniffing Standard (#204), and a
# preload's as allows 12 of the Fetch Standard's destinations (#205).
describe Components::Elements::Img do
  describe "#loading" do
    it "keeps loading lazy" do
      value = "lazy"
      Components::Elements::Img.new(loading: value)["loading"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed loading value" do
        expect_values_kept(["lazy", "eager"]) { |value| Components::Elements::Img.new(loading: value)["loading"] }
      end
    end

    context "just past the boundary: a wrong case, an unknown word and empty" do
      it "refuses Lazy, auto and an empty value" do
        ["Lazy", "auto", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid loading value: #{Regex.escape(value)}\z/) { Components::Elements::Img.new(loading: value)["loading"] }
        end
      end
    end
  end

  describe "#decoding" do
    it "keeps decoding async" do
      value = "async"
      Components::Elements::Img.new(decoding: value)["decoding"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed decoding value" do
        expect_values_kept(["sync", "async", "auto"]) { |value| Components::Elements::Img.new(decoding: value)["decoding"] }
      end
    end

    context "just past the boundary: a wrong case, an unknown word and empty" do
      it "refuses Sync, deferred and an empty value" do
        ["Sync", "deferred", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid decoding value: #{Regex.escape(value)}\z/) { Components::Elements::Img.new(decoding: value)["decoding"] }
        end
      end
    end
  end

  describe "#crossorigin" do
    it "keeps crossorigin anonymous" do
      value = "anonymous"
      Components::Elements::Img.new(crossorigin: value)["crossorigin"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed crossorigin value" do
        expect_values_kept(CROSSORIGIN_VALUES) { |value| Components::Elements::Img.new(crossorigin: value)["crossorigin"] }
      end
    end

    context "just past the boundary: a wrong case, an unknown word and empty" do
      it "refuses Anonymous, true and an empty value" do
        ["Anonymous", "true", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid crossorigin value: #{Regex.escape(value)}\z/) { Components::Elements::Img.new(crossorigin: value)["crossorigin"] }
        end
      end
    end
  end
end

describe Components::Elements::Video do
  describe "#preload" do
    it "keeps preload metadata" do
      value = "metadata"
      Components::Elements::Video.new(preload: value)["preload"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed preload value" do
        expect_values_kept(PRELOAD_VALUES) { |value| Components::Elements::Video.new(preload: value)["preload"] }
      end
    end

    context "just past the boundary: a wrong case, an unknown word and empty" do
      it "refuses None, all and an empty value" do
        ["None", "all", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid preload value: #{Regex.escape(value)}\z/) { Components::Elements::Video.new(preload: value)["preload"] }
        end
      end
    end
  end

  describe "#crossorigin" do
    it "keeps crossorigin anonymous" do
      value = "anonymous"
      Components::Elements::Video.new(crossorigin: value)["crossorigin"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed crossorigin value" do
        expect_values_kept(CROSSORIGIN_VALUES) { |value| Components::Elements::Video.new(crossorigin: value)["crossorigin"] }
      end
    end

    context "just past the boundary: a wrong case, an unknown word and empty" do
      it "refuses Anonymous, true and an empty value" do
        ["Anonymous", "true", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid crossorigin value: #{Regex.escape(value)}\z/) { Components::Elements::Video.new(crossorigin: value)["crossorigin"] }
        end
      end
    end
  end
end

describe Components::Elements::Audio do
  describe "#preload" do
    it "keeps preload metadata" do
      value = "metadata"
      Components::Elements::Audio.new(preload: value)["preload"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed preload value" do
        expect_values_kept(PRELOAD_VALUES) { |value| Components::Elements::Audio.new(preload: value)["preload"] }
      end
    end

    context "just past the boundary: a wrong case, an unknown word and empty" do
      it "refuses None, all and an empty value" do
        ["None", "all", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid preload value: #{Regex.escape(value)}\z/) { Components::Elements::Audio.new(preload: value)["preload"] }
        end
      end
    end
  end

  describe "#crossorigin" do
    it "keeps crossorigin anonymous" do
      value = "anonymous"
      Components::Elements::Audio.new(crossorigin: value)["crossorigin"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed crossorigin value" do
        expect_values_kept(CROSSORIGIN_VALUES) { |value| Components::Elements::Audio.new(crossorigin: value)["crossorigin"] }
      end
    end

    context "just past the boundary: a wrong case, an unknown word and empty" do
      it "refuses Anonymous, true and an empty value" do
        ["Anonymous", "true", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid crossorigin value: #{Regex.escape(value)}\z/) { Components::Elements::Audio.new(crossorigin: value)["crossorigin"] }
        end
      end
    end
  end
end

describe Components::Elements::Track do
  describe "#kind" do
    it "keeps kind captions" do
      value = "captions"
      Components::Elements::Track.new(kind: value)["kind"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed kind value" do
        expect_values_kept(["subtitles", "captions", "descriptions", "chapters", "metadata"]) { |value| Components::Elements::Track.new(kind: value)["kind"] }
      end
    end

    context "just past the boundary: a wrong case, a near miss and empty" do
      it "refuses Captions, caption and an empty value" do
        ["Captions", "caption", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid track kind: #{Regex.escape(value)}\z/) { Components::Elements::Track.new(kind: value)["kind"] }
        end
      end
    end
  end
end

describe Components::Elements::Iframe do
  describe "#loading" do
    it "keeps loading lazy" do
      value = "lazy"
      Components::Elements::Iframe.new(loading: value)["loading"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed loading value" do
        expect_values_kept(["lazy", "eager"]) { |value| Components::Elements::Iframe.new(loading: value)["loading"] }
      end
    end

    context "just past the boundary: a wrong case, an unknown word and empty" do
      it "refuses Lazy, auto and an empty value" do
        ["Lazy", "auto", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid loading value: #{Regex.escape(value)}\z/) { Components::Elements::Iframe.new(loading: value)["loading"] }
        end
      end
    end
  end
end

describe Components::Elements::Form do
  describe "#enctype" do
    it "keeps enctype multipart/form-data" do
      value = "multipart/form-data"
      Components::Elements::Form.new(enctype: value)["enctype"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed enctype value" do
        expect_values_kept(["application/x-www-form-urlencoded", "multipart/form-data", "text/plain"]) { |value| Components::Elements::Form.new(enctype: value)["enctype"] }
      end
    end

    context "just past the boundary: a wrong case, an unknown encoding and empty" do
      it "refuses Text/Plain, application/json and an empty value" do
        ["Text/Plain", "application/json", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid enctype: #{Regex.escape(value)}\z/) { Components::Elements::Form.new(enctype: value)["enctype"] }
        end
      end
    end
  end

  describe "#autocomplete" do
    it "keeps autocomplete off" do
      value = "off"
      Components::Elements::Form.new(autocomplete: value)["autocomplete"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed autocomplete value" do
        expect_values_kept(["on", "off"]) { |value| Components::Elements::Form.new(autocomplete: value)["autocomplete"] }
      end
    end

    context "just past the boundary: a wrong case, an unknown word and empty" do
      it "refuses ON, auto and an empty value" do
        ["ON", "auto", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid autocomplete value: #{Regex.escape(value)}\z/) { Components::Elements::Form.new(autocomplete: value)["autocomplete"] }
        end
      end
    end
  end

  describe "#method" do
    it "keeps method post" do
      value = "post"
      Components::Elements::Form.new(method: value)["method"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed method value" do
        expect_values_kept(["GET", "get", "POST", "Post", "dialog", "DIALOG"]) { |value| Components::Elements::Form.new(method: value)["method"] }
      end
    end

    context "just past the boundary: an unknown method, a near miss of dialog and empty" do
      it "refuses PUT, dialogue and an empty value" do
        ["PUT", "dialogue", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid form method: #{Regex.escape(value)}\z/) { Components::Elements::Form.new(method: value)["method"] }
        end
      end
    end
  end
end

describe Components::Elements::Input do
  describe "#type" do
    it "keeps type email" do
      value = "email"
      Components::Elements::Input.new(type: value)["type"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed type value" do
        expect_values_kept(INPUT_TYPES) { |value| Components::Elements::Input.new(type: value)["type"] }
      end
    end

    context "just past the boundary: a wrong case, a retired type and empty" do
      it "refuses Text, datetime and an empty value" do
        ["Text", "datetime", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid input type: #{Regex.escape(value)}\z/) { Components::Elements::Input.new(type: value)["type"] }
        end
      end
    end
  end
end

describe Components::Elements::Button do
  describe "#type" do
    it "keeps type button" do
      value = "button"
      Components::Elements::Button.new(type: value)["type"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed type value" do
        expect_values_kept(["submit", "reset", "button"]) { |value| Components::Elements::Button.new(type: value)["type"] }
      end
    end

    context "just past the boundary: a wrong case, an unknown type and empty" do
      it "refuses Submit, menu and an empty value" do
        ["Submit", "menu", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid button type: #{Regex.escape(value)}\z/) { Components::Elements::Button.new(type: value)["type"] }
        end
      end
    end
  end
end

describe Components::Elements::Area do
  describe "#shape" do
    it "keeps shape rect" do
      value = "rect"
      Components::Elements::Area.new(shape: value)["shape"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed shape value" do
        expect_values_kept(["default", "rect", "circle", "poly"]) { |value| Components::Elements::Area.new(shape: value)["shape"] }
      end
    end

    context "just past the boundary: a wrong case, a long form and empty" do
      it "refuses Rect, polygon and an empty value" do
        ["Rect", "polygon", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid shape value: #{Regex.escape(value)}\z/) { Components::Elements::Area.new(shape: value)["shape"] }
        end
      end
    end
  end
end

describe Components::Elements::Script do
  describe "#crossorigin" do
    it "keeps crossorigin anonymous" do
      value = "anonymous"
      Components::Elements::Script.new(crossorigin: value)["crossorigin"].should eq(value)
    end

    context "at the boundary: each allowed value" do
      it "accepts every allowed crossorigin value" do
        expect_values_kept(CROSSORIGIN_VALUES) { |value| Components::Elements::Script.new(crossorigin: value)["crossorigin"] }
      end
    end

    context "just past the boundary: a wrong case, an unknown word and empty" do
      it "refuses Anonymous, true and an empty value" do
        ["Anonymous", "true", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid crossorigin value: #{Regex.escape(value)}\z/) { Components::Elements::Script.new(crossorigin: value)["crossorigin"] }
        end
      end
    end
  end

  describe "#async and #defer" do
    it "keeps an empty async" do
      Components::Elements::Script.new.set_attribute("async", "")["async"].should eq("")
    end

    context "at the boundary: true, false and empty" do
      it "accepts true, false and an empty value for async and defer" do
        {"async", "defer"}.each do |name|
          expect_values_kept(["true", "false", ""]) { |value| Components::Elements::Script.new.set_attribute(name, value)[name] }
        end
      end
    end

    context "just past the boundary: an unknown word and the attribute's own name" do
      it "refuses yes and the attribute's own name for async and defer" do
        {"async", "defer"}.each do |name|
          {"yes", name}.each do |value|
            expect_raises(ArgumentError, /\A#{name} is a boolean attribute\z/) { Components::Elements::Script.new.set_attribute(name, value) }
          end
        end
      end
    end
  end
end

describe "MIME type attributes" do
  describe "#type" do
    it "keeps text/html" do
      Components::Elements::Source.new(type: "text/html")["type"].should eq("text/html")
    end

    context "at the boundary: a one-character type and subtype" do
      it "accepts a/b on source, embed, object and link" do
        Components::Elements::Source.new(type: "a/b")["type"].should eq("a/b")
        Components::Elements::Embed.new(type: "a/b")["type"].should eq("a/b")
        Components::Elements::Object.new(type: "a/b")["type"].should eq("a/b")
        Components::Elements::Link.new(type: "a/b")["type"].should eq("a/b")
      end
    end

    context "just past the boundary: empty parts, a non-alphanumeric first character, a parameter and a trailing newline" do
      it "refuses an empty value, an empty type or subtype, a non-alphanumeric first character, a parameter and a trailing newline" do
        {"", "/b", "a/", "-a/b", "a/-b", "text/html; charset=utf-8", "a/b\n"}.each do |value|
          message = /\AInvalid MIME type format: #{Regex.escape(value)}\z/
          expect_raises(ArgumentError, message) { Components::Elements::Source.new(type: value) }
          expect_raises(ArgumentError, message) { Components::Elements::Embed.new(type: value) }
          expect_raises(ArgumentError, message) { Components::Elements::Object.new(type: value) }
          expect_raises(ArgumentError, message) { Components::Elements::Link.new(type: value) }
        end
      end
    end
  end
end

describe Components::Elements::Link do
  describe ".preload as" do
    it "keeps as font" do
      Components::Elements::Link.preload("/a", "font")["as"].should eq("font")
    end

    context "at the boundary: each of the twelve destinations" do
      it "accepts every listed destination" do
        destinations = ["audio", "document", "embed", "fetch", "font", "image", "object", "script", "style", "track", "video", "worker"]
        expect_values_kept(destinations) { |value| Components::Elements::Link.preload("/a", value)["as"] }
      end
    end

    context "just past the boundary: a wrong case, an unlisted destination and empty" do
      it "refuses Font, iframe and an empty value" do
        ["Font", "iframe", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid 'as' value for preload: #{Regex.escape(value)}\z/) { Components::Elements::Link.preload("/a", value)["as"] }
        end
      end
    end
  end
end

describe Components::Elements::Param do
  it "keeps a name and a value" do
    param = Components::Elements::Param.new(name: "width", value: "640")
    param["name"].should eq("width")
    param["value"].should eq("640")
  end

  context "at the boundary: a one-character name and value" do
    it "accepts a one-character name and value" do
      param = Components::Elements::Param.new(name: "n", value: "v")
      param["name"].should eq("n")
      param["value"].should eq("v")
    end
  end

  context "just past the boundary: an empty name or value" do
    it "refuses an empty name while the value is valid, and an empty value while the name is valid" do
      expect_raises(ArgumentError, /\Aparam element requires both name and value attributes\z/) { Components::Elements::Param.new(name: "", value: "v") }
      expect_raises(ArgumentError, /\Aparam element requires both name and value attributes\z/) { Components::Elements::Param.new(name: "n", value: "") }
    end
  end
end

describe Components::Elements::Data do
  it "keeps a value" do
    Components::Elements::Data.new(value: "42")["value"].should eq("42")
  end

  context "at the boundary: a one-character value" do
    it "accepts a one-character value" do
      Components::Elements::Data.new(value: "1")["value"].should eq("1")
    end
  end

  context "just past the boundary: an empty value" do
    it "refuses an empty value" do
      expect_raises(ArgumentError, /\Adata element requires a value attribute\z/) { Components::Elements::Data.new(value: "") }
    end
  end
end
