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

private CROSSORIGIN_VALUES = ["anonymous", "use-credentials", ""]
private PRELOAD_VALUES     = ["none", "metadata", "auto", ""]
private INPUT_TYPES        = ["text", "password", "email", "number", "tel", "url", "search", "date", "time",
                              "datetime-local", "month", "week", "color", "checkbox", "radio", "file", "submit",
                              "reset", "button", "hidden", "image", "range"]

# Each value in *list_of_values* is kept as given. The block sets one value and returns what the element kept.
private def expect_values_kept(list_of_values : Array(String), & : String -> String?) : Nil
  list_of_values.each { |value| (yield value).should eq(value) }
end

# HTML Living Standard §2.3.3 and Infra §4.7. Compare keywords using ASCII
# case only, and keep the supplied spelling for rendering.
private def expect_keywords(element : Components::Elements::HTMLElement, name : String,
                            list_of_values : Array(String), error_prefix : String) : Nil
  element.set_attribute(name, nil)[name].should be_nil
  list_of_values.each do |keyword|
    {keyword, keyword.upcase}.each do |value|
      element.set_attribute(name, value)[name].should eq(value)
    end
    before = GC.stats.total_bytes
    16_u8.times { element.set_attribute(name, keyword) }
    (GC.stats.total_bytes - before).should be < 131072_u64
    element.set_attribute(name, keyword.upcase)
    invalid = "#{keyword}!"
    error = expect_raises(ArgumentError) { element.set_attribute(name, invalid) }
    error.message.should eq("#{error_prefix}: #{invalid}")
    element[name].should eq(keyword.upcase)
  end
end

describe Components::Elements::Img do
  # HTML Living Standard §2.5.7.
  describe "#loading" do
    it "keeps loading lazy" do
      value = "lazy"
      Components::Elements::Img.new(loading: value)["loading"].should eq(value)
    end

    context "at the boundary of the loading keyword set" do
      it "keeps each loading keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Img.new, "loading", ["lazy", "eager"], "Invalid loading value")
        Components::Elements::Img.new(loading: "Lazy")["loading"].should eq("Lazy")
      end
    end

    context "just past the boundary of the loading keyword set" do
      it "refuses unknown values with the original spelling" do
        ["auto", "", " lazy"].each do |value|
          expect_raises(ArgumentError, /\AInvalid loading value: #{Regex.escape(value)}\z/) { Components::Elements::Img.new(loading: value)["loading"] }
        end
      end
    end
  end

  # HTML Living Standard §4.8.4.3.4.
  describe "#decoding" do
    it "keeps decoding async" do
      value = "async"
      Components::Elements::Img.new(decoding: value)["decoding"].should eq(value)
    end

    context "at the boundary of the decoding keyword set" do
      it "keeps each decoding keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Img.new, "decoding", ["sync", "async", "auto"], "Invalid decoding value")
        Components::Elements::Img.new(decoding: "Sync")["decoding"].should eq("Sync")
      end
    end

    context "just past the boundary of the decoding keyword set" do
      it "refuses unknown values with the original spelling" do
        ["deferred", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid decoding value: #{Regex.escape(value)}\z/) { Components::Elements::Img.new(decoding: value)["decoding"] }
        end
      end
    end
  end

  # HTML Living Standard §2.5.4.
  describe "#crossorigin" do
    it "keeps crossorigin anonymous" do
      value = "anonymous"
      Components::Elements::Img.new(crossorigin: value)["crossorigin"].should eq(value)
    end

    context "at the boundary of the crossorigin keyword set" do
      it "keeps each crossorigin keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Img.new, "crossorigin", CROSSORIGIN_VALUES, "Invalid crossorigin value")
        Components::Elements::Img.new(crossorigin: "Anonymous")["crossorigin"].should eq("Anonymous")
      end
    end

    context "just past the boundary of the crossorigin keyword set" do
      it "refuses unknown values with the original spelling" do
        ["true"].each do |value|
          expect_raises(ArgumentError, /\AInvalid crossorigin value: #{Regex.escape(value)}\z/) { Components::Elements::Img.new(crossorigin: value)["crossorigin"] }
        end
      end
    end
  end
end

describe Components::Elements::Video do
  # HTML Living Standard §4.8.11.5.
  describe "#preload" do
    it "keeps preload metadata" do
      value = "metadata"
      Components::Elements::Video.new(preload: value)["preload"].should eq(value)
    end

    context "at the boundary of the preload keyword set" do
      it "keeps each preload keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Video.new, "preload", PRELOAD_VALUES, "Invalid preload value")
        Components::Elements::Video.new(preload: "None")["preload"].should eq("None")
      end
    end

    context "just past the boundary of the preload keyword set" do
      it "refuses unknown values with the original spelling" do
        ["all"].each do |value|
          expect_raises(ArgumentError, /\AInvalid preload value: #{Regex.escape(value)}\z/) { Components::Elements::Video.new(preload: value)["preload"] }
        end
      end
    end
  end

  # HTML Living Standard §2.5.4.
  describe "#crossorigin" do
    it "keeps crossorigin anonymous" do
      value = "anonymous"
      Components::Elements::Video.new(crossorigin: value)["crossorigin"].should eq(value)
    end

    context "at the boundary of the crossorigin keyword set" do
      it "keeps each crossorigin keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Video.new, "crossorigin", CROSSORIGIN_VALUES, "Invalid crossorigin value")
        Components::Elements::Video.new(crossorigin: "Anonymous")["crossorigin"].should eq("Anonymous")
      end
    end

    context "just past the boundary of the crossorigin keyword set" do
      it "refuses unknown values with the original spelling" do
        ["true"].each do |value|
          expect_raises(ArgumentError, /\AInvalid crossorigin value: #{Regex.escape(value)}\z/) { Components::Elements::Video.new(crossorigin: value)["crossorigin"] }
        end
      end
    end
  end
end

describe Components::Elements::Audio do
  # HTML Living Standard §4.8.11.5.
  describe "#preload" do
    it "keeps preload metadata" do
      value = "metadata"
      Components::Elements::Audio.new(preload: value)["preload"].should eq(value)
    end

    context "at the boundary of the preload keyword set" do
      it "keeps each preload keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Audio.new, "preload", PRELOAD_VALUES, "Invalid preload value")
        Components::Elements::Audio.new(preload: "None")["preload"].should eq("None")
      end
    end

    context "just past the boundary of the preload keyword set" do
      it "refuses unknown values with the original spelling" do
        ["all"].each do |value|
          expect_raises(ArgumentError, /\AInvalid preload value: #{Regex.escape(value)}\z/) { Components::Elements::Audio.new(preload: value)["preload"] }
        end
      end
    end
  end

  # HTML Living Standard §2.5.4.
  describe "#crossorigin" do
    it "keeps crossorigin anonymous" do
      value = "anonymous"
      Components::Elements::Audio.new(crossorigin: value)["crossorigin"].should eq(value)
    end

    context "at the boundary of the crossorigin keyword set" do
      it "keeps each crossorigin keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Audio.new, "crossorigin", CROSSORIGIN_VALUES, "Invalid crossorigin value")
        Components::Elements::Audio.new(crossorigin: "Anonymous")["crossorigin"].should eq("Anonymous")
      end
    end

    context "just past the boundary of the crossorigin keyword set" do
      it "refuses unknown values with the original spelling" do
        ["true"].each do |value|
          expect_raises(ArgumentError, /\AInvalid crossorigin value: #{Regex.escape(value)}\z/) { Components::Elements::Audio.new(crossorigin: value)["crossorigin"] }
        end
      end
    end
  end
end

describe Components::Elements::Track do
  # HTML Living Standard §4.8.10.
  describe "#kind" do
    it "keeps kind captions" do
      value = "captions"
      Components::Elements::Track.new(kind: value)["kind"].should eq(value)
    end

    context "at the boundary of the kind keyword set" do
      it "keeps each kind keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Track.new, "kind", ["subtitles", "captions", "descriptions", "chapters", "metadata"], "Invalid track kind")
        Components::Elements::Track.new(kind: "Captions")["kind"].should eq("Captions")
      end
    end

    context "just past the boundary of the kind keyword set" do
      it "refuses unknown values with the original spelling" do
        ["caption", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid track kind: #{Regex.escape(value)}\z/) { Components::Elements::Track.new(kind: value)["kind"] }
        end
      end
    end
  end
end

describe Components::Elements::Iframe do
  # HTML Living Standard §2.5.7.
  describe "#loading" do
    it "keeps loading lazy" do
      value = "lazy"
      Components::Elements::Iframe.new(loading: value)["loading"].should eq(value)
    end

    context "at the boundary of the loading keyword set" do
      it "keeps each loading keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Iframe.new, "loading", ["lazy", "eager"], "Invalid loading value")
        Components::Elements::Iframe.new(loading: "Lazy")["loading"].should eq("Lazy")
      end
    end

    context "just past the boundary of the loading keyword set" do
      it "refuses unknown values with the original spelling" do
        ["auto", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid loading value: #{Regex.escape(value)}\z/) { Components::Elements::Iframe.new(loading: value)["loading"] }
        end
      end
    end
  end
end

describe Components::Elements::Form do
  # HTML Living Standard §4.10.19.6.
  describe "#enctype" do
    it "keeps enctype multipart/form-data" do
      value = "multipart/form-data"
      Components::Elements::Form.new(enctype: value)["enctype"].should eq(value)
    end

    context "at the boundary of the enctype keyword set" do
      it "keeps each enctype keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Form.new, "enctype", ["application/x-www-form-urlencoded", "multipart/form-data", "text/plain"], "Invalid enctype")
        Components::Elements::Form.new(enctype: "Text/Plain")["enctype"].should eq("Text/Plain")
      end
    end

    context "just past the boundary of the enctype keyword set" do
      it "refuses unknown values with the original spelling" do
        ["application/json", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid enctype: #{Regex.escape(value)}\z/) { Components::Elements::Form.new(enctype: value)["enctype"] }
        end
      end
    end
  end

  # HTML Living Standard §4.10.3.
  describe "#autocomplete" do
    it "keeps autocomplete off" do
      value = "off"
      Components::Elements::Form.new(autocomplete: value)["autocomplete"].should eq(value)
    end

    context "at the boundary of the autocomplete keyword set" do
      it "keeps each autocomplete keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Form.new, "autocomplete", ["on", "off"], "Invalid autocomplete value")
        Components::Elements::Form.new(autocomplete: "ON")["autocomplete"].should eq("ON")
      end
    end

    context "just past the boundary of the autocomplete keyword set" do
      it "refuses unknown values with the original spelling" do
        ["auto", ""].each do |value|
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
        ["GET", "get", "POST", "Post", "dialog", "DIALOG"].each do |value|
          Components::Elements::Form.new(method: value)["method"].should eq(value)
        end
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
  # HTML Living Standard §4.10.5.
  describe "#type" do
    it "keeps type email" do
      value = "email"
      Components::Elements::Input.new(type: value)["type"].should eq(value)
    end

    context "at the boundary of the type keyword set" do
      it "keeps each type keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Input.new, "type", INPUT_TYPES, "Invalid input type")
        Components::Elements::Input.new(type: "Text")["type"].should eq("Text")
      end
    end

    context "just past the boundary of the type keyword set" do
      it "refuses unknown values with the original spelling" do
        ["datetime", "", "weeK"].each do |value|
          expect_raises(ArgumentError, /\AInvalid input type: #{Regex.escape(value)}\z/) { Components::Elements::Input.new(type: value)["type"] }
        end
      end
    end
  end
end

describe Components::Elements::Button do
  # HTML Living Standard §4.10.6.
  describe "#type" do
    it "keeps type button" do
      value = "button"
      Components::Elements::Button.new(type: value)["type"].should eq(value)
    end

    context "at the boundary of the type keyword set" do
      it "keeps each type keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Button.new, "type", ["submit", "reset", "button"], "Invalid button type")
        Components::Elements::Button.new(type: "Submit")["type"].should eq("Submit")
      end
    end

    context "just past the boundary of the type keyword set" do
      it "refuses unknown values with the original spelling" do
        ["menu", "", "ſubmit"].each do |value|
          expect_raises(ArgumentError, /\AInvalid button type: #{Regex.escape(value)}\z/) { Components::Elements::Button.new(type: value)["type"] }
        end
      end
    end
  end
end

describe Components::Elements::Area do
  # HTML Living Standard §4.8.13.
  describe "#shape" do
    it "keeps shape rect" do
      value = "rect"
      Components::Elements::Area.new(shape: value)["shape"].should eq(value)
    end

    context "at the boundary of the shape keyword set" do
      it "keeps each shape keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Area.new, "shape", ["default", "rect", "circle", "poly"], "Invalid shape value")
        Components::Elements::Area.new(shape: "Rect")["shape"].should eq("Rect")
      end
    end

    context "just past the boundary of the shape keyword set" do
      it "refuses unknown values with the original spelling" do
        ["polygon", ""].each do |value|
          expect_raises(ArgumentError, /\AInvalid shape value: #{Regex.escape(value)}\z/) { Components::Elements::Area.new(shape: value)["shape"] }
        end
      end
    end
  end
end

describe Components::Elements::Script do
  # HTML Living Standard §2.5.4.
  describe "#crossorigin" do
    it "keeps crossorigin anonymous" do
      value = "anonymous"
      Components::Elements::Script.new(crossorigin: value)["crossorigin"].should eq(value)
    end

    context "at the boundary of the crossorigin keyword set" do
      it "keeps each crossorigin keyword in any ASCII case and refuses a one-character miss" do
        expect_keywords(Components::Elements::Script.new, "crossorigin", CROSSORIGIN_VALUES, "Invalid crossorigin value")
        Components::Elements::Script.new(crossorigin: "Anonymous")["crossorigin"].should eq("Anonymous")
      end
    end

    context "just past the boundary of the crossorigin keyword set" do
      it "refuses unknown values with the original spelling" do
        ["true"].each do |value|
          expect_raises(ArgumentError, /\AInvalid crossorigin value: #{Regex.escape(value)}\z/) { Components::Elements::Script.new(crossorigin: value)["crossorigin"] }
        end
      end
    end
  end

  # HTML Living Standard §§2.3.2 and 4.12.1 (script boolean attributes).
  {"async", "defer"}.each do |name|
    describe "##{name}" do
      it "keeps its own name" do
        Components::Elements::Script.new.set_attribute(name, name)[name].should eq(name)
      end

      context "at the boundary of a boolean attribute" do
        it "renders a present empty value or the attribute's own name in any ASCII case" do
          script = Components::Elements::Script.new
          script.set_attribute(name, nil).render.should eq("<script></script>")
          {"", name, name.upcase}.each do |value|
            script.set_attribute(name, value).render.should eq(%(<script #{name}="#{value}"></script>))
          end
        end
      end

      context "just past the boundary of a boolean attribute" do
        it "refuses boolean words, other names and padding before mutation" do
          script = Components::Elements::Script.new.set_attribute(name, "")
          other = name == "async" ? "defer" : "async"
          {"true", "false", "yes", other, " #{name}", "#{name}\n"}.each do |value|
            expect_raises(ArgumentError, /\A#{name} is a boolean attribute\z/) { script.set_attribute(name, value) }
            script[name].should eq("")
          end
        end
      end
    end
  end
end

# MIME Sniffing §§4.1, 4.3–4.4. Author input must be a valid MIME type
# string. RFC 9110 §§5.6.2, 5.6.4, 5.6.6 and 8.3.1 define its grammar.
describe "MIME type attributes" do
  {Components::Elements::Source.new, Components::Elements::Embed.new, Components::Elements::Object.new, Components::Elements::Link.new}.each do |element|
    describe "#{element.tag_name}#type" do
      it "keeps text/html" do
        element.set_attribute("type", "text/html")["type"].should eq("text/html")
      end

      it "bounds allocations for repeated parameterized MIME types" do
        value = "text/html; charset=utf-8"
        element.set_attribute("type", value)
        before = GC.stats.total_bytes
        16_u8.times { element.set_attribute("type", value) }
        (GC.stats.total_bytes - before).should be < 262144_u64
        element["type"].should eq(value)
      end

      context "at the boundary of MIME syntax" do
        it "accepts every HTTP token character on either side of the slash" do
          element.remove_attribute("type")
          element.set_attribute("type", nil)["type"].should be_nil
          "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$%&'*+-.^_`|~".each_char do |char|
            value = "#{char}/#{char}"
            element.set_attribute("type", value)["type"].should eq(value)
          end
        end

        it "keeps token and quoted parameters, escapes and empty parameter slots" do
          {"text/html", "a/b", "-a/b", "a/-b", "text/html; charset=utf-8", %(video/mp4; codecs="avc1.42E01E"),
           "a/b;", "a/b \t; \tkey=\"\";q=\"a;b\\\"c\"", "a/b;p=\"ÿ\""}.each do |value|
            element.set_attribute("type", value)["type"].should eq(value)
          end
        end
      end

      context "just past the boundary of MIME syntax" do
        it "refuses malformed parts and parameters atomically" do
          element.set_attribute("type", "a/b")
          {"", "/b", "a/", "a//b", " a/b", "a/b ", "a/b\n", "a/é", "a/b;k", "a/b;=x", "a/b;k=",
           "a/b;x =y", "a/b;x= y", "a/b;x=\"", "a/b;x=\"a\r\"", "a/b;x=\"Ā\"", "a/b;x=y\n"}.each do |value|
            error = expect_raises(ArgumentError) { element.set_attribute("type", value) }
            error.message.should eq("Invalid MIME type format: #{value}")
            element["type"].should eq("a/b")
          end
        end
      end
    end
  end
end

# HTML Living Standard §§4.2.4 and 4.6.8.20 restrict rel=preload to
# preload destinations. §§2.3.3 and 2.3.7 govern keywords and rel tokens.
describe Components::Elements::Link do
  describe ".preload" do
    it "preloads a font" do
      Components::Elements::Link.preload("/a", "font")["as"].should eq("font")
    end

    context "at the boundary of the preload keyword set" do
      it "keeps every HTML preload destination in ASCII case variants" do
        destinations = %w[fetch font image script style track]
        expect_values_kept(destinations) { |value| Components::Elements::Link.preload("/a", value)["as"] }
        destinations.each do |value|
          Components::Elements::Link.preload("/a", value.upcase)["as"].should eq(value.upcase)
        end
        Components::Elements::Link.preload("/a", "Font").render.should contain(%(as="Font"))
      end
    end

    context "just past the boundary of the preload keyword set" do
      it "refuses empty, unknown and other Fetch destinations" do
        {"", "fonts", "iframe", "json", "video", "worker", "ſcript", " font", "font\n"}.each do |value|
          error = expect_raises(ArgumentError) { Components::Elements::Link.preload("/a", value) }
          error.message.should eq("Invalid 'as' value for preload: #{value}")
        end
      end

      it "validates the pair in either order and preserves the last valid state" do
        link = Components::Elements::Link.new(as: "json", rel: "modulepreload")
        expect_raises(ArgumentError, /\AInvalid 'as' value for preload: json\z/) do
          link.set_attribute("rel", "alternate\tPreLoad")
        end
        link["rel"].should eq("modulepreload")
        link.set_attribute("as", "Font").set_attribute("rel", "PRELOAD")
        expect_raises(ArgumentError, /\AInvalid 'as' value for preload: bad\z/) { link.set_attribute("as", "bad") }
        link["as"].should eq("Font")
        link.remove_attribute("as")
        expect_raises(ArgumentError, /\AInvalid 'as' value for preload: \z/) { link.render }
        link.set_attribute("as", "style").render.should contain(%(as="style"))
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
