require "../../../spec_helper"
require "../../../../../src/components/elements/document/html"
require "../../../../../src/components/elements/document/head"
require "../../../../../src/components/elements/document/body"
require "../../../../../src/components/elements/document/title"
require "../../../../../src/components/elements/document/meta"
require "../../../../../src/components/elements/document/link"
require "../../../../../src/components/elements/document/style"
require "../../../../../src/components/elements/document/script"

describe "Document Elements" do
  describe Components::Elements::Html do
    it "renders html element" do
      html = Components::Elements::Html.new(lang: "en")
      html.render.should eq("<!DOCTYPE html><html lang=\"en\"></html>")
    end

    it "validates language tags" do
      # Valid language tags
      Components::Elements::Html.new(lang: "en")
      Components::Elements::Html.new(lang: "en-US")
      Components::Elements::Html.new(lang: "zh-Hans-CN")

      # Invalid language tag
      expect_raises(ArgumentError, "Invalid language tag format: e") do
        Components::Elements::Html.new(lang: "e")
      end
    end
  end

  describe Components::Elements::Head do
    it "renders head element" do
      head = Components::Elements::Head.new
      head.render.should eq("<head></head>")
    end
  end

  describe Components::Elements::Body do
    it "renders body element" do
      body = Components::Elements::Body.new(class: "main")
      body.render.should eq("<body class=\"main\"></body>")
    end

    it "rejects inline event-handler attributes (SafeHTML v1 on* ban)" do
      expect_raises(ArgumentError, "inline event-handler attribute") do
        Components::Elements::Body.new(onload: "init()")
      end
    end
  end

  describe Components::Elements::Title do
    it "renders title element with text" do
      title = Components::Elements::Title.new
      title << "Page Title"
      title.render.should eq("<title>Page Title</title>")
    end

    it "only accepts text content" do
      title = Components::Elements::Title.new
      title << "Valid Text"

      expect_raises(ArgumentError, "Title element can only contain text content") do
        title << Components::Elements::Html.new
      end
    end
  end

  describe Components::Elements::Meta do
    it "renders meta element" do
      meta = Components::Elements::Meta.new(charset: "UTF-8")
      meta.render.should eq("<meta charset=\"UTF-8\">")
    end

    it "provides convenience constructors" do
      Components::Elements::Meta.charset.render.should eq("<meta charset=\"UTF-8\">")
      Components::Elements::Meta.viewport.render.should eq("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0\">")
      Components::Elements::Meta.description("Test").render.should eq("<meta name=\"description\" content=\"Test\">")
      Components::Elements::Meta.keywords("test,crystal").render.should eq("<meta name=\"keywords\" content=\"test,crystal\">")
      Components::Elements::Meta.author("John Doe").render.should eq("<meta name=\"author\" content=\"John Doe\">")
      Components::Elements::Meta.http_equiv("refresh", "30").render.should eq("<meta http-equiv=\"refresh\" content=\"30\">")
    end

    it "is a void element" do
      meta = Components::Elements::Meta.new
      meta.void_element?.should be_true

      expect_raises(ArgumentError, "Void element <meta> cannot have children") do
        meta << "content"
      end
    end
  end

  describe Components::Elements::Link do
    it "renders link element" do
      link = Components::Elements::Link.new(rel: "stylesheet", href: "style.css")
      link.render.should eq("<link rel=\"stylesheet\" href=\"style.css\">")
    end

    it "provides convenience constructors" do
      Components::Elements::Link.stylesheet("app.css").render
        .should eq("<link rel=\"stylesheet\" href=\"app.css\">")

      Components::Elements::Link.icon("favicon.ico").render
        .should eq("<link rel=\"icon\" href=\"favicon.ico\" type=\"image/x-icon\">")

      Components::Elements::Link.manifest("app.json").render
        .should eq("<link rel=\"manifest\" href=\"app.json\">")

      Components::Elements::Link.preconnect("https://fonts.googleapis.com").render
        .should eq("<link rel=\"preconnect\" href=\"https://fonts.googleapis.com\">")

      Components::Elements::Link.preload("font.woff2", "font").render
        .should eq("<link rel=\"preload\" href=\"font.woff2\" as=\"font\">")
    end

    it "validates preload 'as' attribute" do
      expect_raises(ArgumentError, "Invalid 'as' value for preload: invalid") do
        link = Components::Elements::Link.new(rel: "preload", href: "test.js")
        link.set_attribute("as", "invalid")
      end
    end

    it "validates MIME types" do
      Components::Elements::Link.new(type: "text/css")
      Components::Elements::Link.new(type: "application/json")

      expect_raises(ArgumentError, "Invalid MIME type format: invalid/") do
        Components::Elements::Link.new(type: "invalid/")
      end
    end
  end

  describe Components::Elements::Style do
    # SafeHTML v1 (docs/SAFE_HTML_V1.md §3.8): a plain `String` child is
    # banned — `</style>` breaks out of the element and lets a following
    # `<script>` execute, exactly like the `<script>`-body ban. Use
    # `Style.css(css, reason:)`. See
    # `spec/web/components/safe/style_element_safety_spec.cr` for the full
    # adversarial suite.
    it "renders style element with CSS via the static-CSS door" do
      style = Components::Elements::Style.css("body { margin: 0; }", reason: "spec: static CSS literal")
      style.render.should eq("<style>body { margin: 0; }</style>")
    end

    it "Style.css requires a non-empty reason" do
      expect_raises(ArgumentError, "requires a non-empty") do
        Components::Elements::Style.css("h1 { color: blue; }", reason: "")
      end
    end

    it "rejects a plain String child" do
      style = Components::Elements::Style.new

      expect_raises(ArgumentError, "does not accept a plain String child") do
        style << ".class > div { color: red; }"
      end
    end

    it "only accepts CSS text (via Style.css), not other HTML elements" do
      style = Components::Elements::Style.new

      expect_raises(ArgumentError, "Style element should only contain CSS text") do
        style << Components::Elements::Html.new
      end
    end

    it "does not escape CSS content vouched through Style.css" do
      style = Components::Elements::Style.css(".class > div { color: red; }", reason: "spec: static CSS literal")
      style.render.should contain(".class > div { color: red; }")
    end
  end

  describe Components::Elements::Script do
    it "renders script element with JavaScript via the static-JS door" do
      script = Components::Elements::Script.static("console.log('Hello');", reason: "spec: static JS literal")
      script.render.should eq("<script>console.log('Hello');</script>")
    end

    it "can be initialized with JavaScript content via the static-JS door" do
      script = Components::Elements::Script.static("alert('Hi');", reason: "spec: static JS literal")
      script.render.should eq("<script>alert('Hi');</script>")
    end

    it "rejects a plain String child (SafeHTML v1 script-interpolation ban)" do
      script = Components::Elements::Script.new

      expect_raises(ArgumentError, "does not accept a plain String child") do
        script << "console.log('should be banned');"
      end
    end

    it "only accepts text content" do
      script = Components::Elements::Script.new

      expect_raises(ArgumentError, "Script element should only contain JavaScript text") do
        script << Components::Elements::Html.new
      end
    end

    # HTML Living Standard §2.3.2 (boolean attributes).
    it "validates boolean attributes" do
      script = Components::Elements::Script.new(async: "AsYnC", defer: "")
      script["async"].should eq("AsYnC")
      script["defer"].should eq("")

      expect_raises(ArgumentError, "async is a boolean attribute") do
        Components::Elements::Script.new(async: "yes")
      end
    end

    it "validates crossorigin attribute" do
      Components::Elements::Script.new(crossorigin: "anonymous")
      Components::Elements::Script.new(crossorigin: "use-credentials")

      expect_raises(ArgumentError, "Invalid crossorigin value: invalid") do
        Components::Elements::Script.new(crossorigin: "invalid")
      end
    end

    it "does not escape JavaScript content on the static-JS door" do
      script = Components::Elements::Script.static("if (x < 10 && y > 5) { alert('test'); }", reason: "spec: static JS literal")
      script.render.should contain("if (x < 10 && y > 5) { alert('test'); }")
    end

    it "serializes data via the typed json_data helper and neutralizes </script> breakout" do
      script = Components::Elements::Script.json_data("page-data", {name: "</script><script>alert(1)</script>"})
      rendered = script.render
      rendered.should contain(%(<script id="page-data" type="application/json">))
      rendered.should_not contain("</script><script>alert(1)")
      rendered.should contain("<\\/script")
    end
  end

  describe "Building a complete HTML document" do
    it "can build a full HTML5 document structure" do
      html = Components::Elements::Html.new(lang: "en").build do |doc|
        doc << Components::Elements::Head.new.build do |head|
          head << Components::Elements::Meta.charset
          head << Components::Elements::Meta.viewport
          title = Components::Elements::Title.new
          title << "Test Page"
          head << title
          head << Components::Elements::Link.stylesheet("/css/app.css")
        end

        doc << Components::Elements::Body.new.build do |body|
          body << Components::Elements::Script.static("console.log('Loaded');", reason: "spec: static JS literal")
        end
      end

      rendered = html.render
      rendered.should contain("<html lang=\"en\">")
      rendered.should contain("<meta charset=\"UTF-8\">")
      rendered.should contain("<title>Test Page</title>")
      rendered.should contain("<link rel=\"stylesheet\" href=\"/css/app.css\">")
      rendered.should contain("<script>console.log('Loaded');</script>")
    end
  end
end

describe Components::Elements::Html do
  # HTML Living Standard §3.2.6.2 (lang) and RFC 5646 §2.1 (Language-Tag).
  describe "#lang" do
    it "renders an explicitly unknown language and leaves an omitted one absent" do
      html = Components::Elements::Html.new
      html.set_attribute("lang", nil)["lang"].should be_nil
      Components::Elements::Html.new(lang: "").render.should contain(%(lang=""))
    end

    it "bounds the bytes allocated by repeated id and language updates" do
      html = Components::Elements::Html.new(id: "a", lang: "en")
      html.set_attribute("lang", "zh-cmn-Hans-CN")
      before = GC.stats.total_bytes
      32_u8.times { html.set_attribute("id", "b").set_attribute("lang", "zh-cmn-Hans-CN") }
      (GC.stats.total_bytes - before).should be < 262144_u64
      html["lang"].should eq("zh-cmn-Hans-CN")
    end

    context "at the boundary of a language tag" do
      it "accepts 2–8 letter primary subtags and up to three extlangs after 2–3 letters" do
        {"en", "eng", "engl", "abcde", "abcdefgh", "zh-cmn", "abc-def-ghi-jkl"}.each do |tag|
          Components::Elements::Html.new(lang: tag)["lang"].should eq(tag)
        end
      end

      it "keeps script, region, variant, extension and private-use edges" do
        {"en-US", "en-Latn", "es-419", "zh-cmn-Hans-CN", "de-1901", "en-abcde", "en-12345678",
         "de-a-ab-0-12345678", "en-x-a", "X-12345678", "x-klingon", "en-Latn-US-1996-u-ca-gregory-x-a"}.each do |tag|
          Components::Elements::Html.new(lang: tag)["lang"].should eq(tag)
        end
      end

      it "keeps all irregular and regular grandfathered tags in either ASCII case" do
        %w[en-GB-oed i-ami i-bnn i-default i-enochian i-hak i-klingon i-lux i-mingo i-navajo
          i-pwn i-tao i-tay i-tsu sgn-BE-FR sgn-BE-NL sgn-CH-DE art-lojban cel-gaulish no-bok
          no-nyn zh-guoyu zh-hakka zh-min zh-min-nan zh-xiang].each do |tag|
          {tag, tag.upcase}.each { |value| Components::Elements::Html.new(lang: value)["lang"].should eq(value) }
        end
      end
    end

    context "just past the boundary of a language tag" do
      it "refuses invalid lengths, token order, non-ASCII letters and incomplete sequences" do
        html = Components::Elements::Html.new(lang: "en")
        {" ", "e", "abcdefghi", "en-", "en\n", "en_US", "en-123456789", "en-abc-def-ghi-jkl",
         "abcd-efg", "en-A1bc", "en-Latn-12", "en-Latn-A2aa", "en-US-Latn", "en-US-abc",
         "en-U", "en-a-b", "en-u-123456789", "x", "x-", "en-x", "x-123456789", "i-unknown",
         "i-Klingon", "éñ"}.each do |tag|
          error = expect_raises(ArgumentError) { html.set_attribute("lang", tag) }
          error.message.should eq("Invalid language tag format: #{tag}")
          html["lang"].should eq("en")
        end
      end

      it "keeps a four-digit variant after a region when a three-digit replacement is refused" do
        html = Components::Elements::Html.new(lang: "en-US-1234")
        html["lang"].should eq("en-US-1234")
        error = expect_raises(ArgumentError) { html.set_attribute("lang", "en-US-123") }
        error.message.should eq("Invalid language tag format: en-US-123")
        html["lang"].should eq("en-US-1234")
      end
    end
  end

  describe "#xmlns" do
    it "keeps the XHTML namespace" do
      Components::Elements::Html.new(xmlns: "http://www.w3.org/1999/xhtml")["xmlns"].should eq("http://www.w3.org/1999/xhtml")
    end

    context "at the boundary: exactly the XHTML namespace" do
      it "accepts only the XHTML namespace" do
        Components::Elements::Html.new(xmlns: "http://www.w3.org/1999/xhtml")["xmlns"].should eq("http://www.w3.org/1999/xhtml")
      end
    end

    context "just past the boundary: a trailing slash, and empty" do
      it "refuses a trailing slash and an empty value" do
        {"http://www.w3.org/1999/xhtml/", ""}.each do |xmlns|
          expect_raises(ArgumentError, /\AInvalid xmlns value\. Use 'http:\/\/www\.w3\.org\/1999\/xhtml' for XHTML\z/) { Components::Elements::Html.new(xmlns: xmlns) }
        end
      end
    end
  end
end
