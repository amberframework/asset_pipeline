require "../../spec_helper"
require "../../../../src/components/safe/safe_url"

describe Components::SafeURL do
  describe "adversarial: script-executing schemes must come out inert" do
    it "rejects javascript: (the canonical href-sink payload)" do
      expect_raises(Components::SafeURL::UnsafeURLError, /scheme "javascript" is not allowed/) do
        Components::SafeURL.parse!("javascript:alert(document.cookie)")
      end
    end

    it "rejects JavaScript: with mixed case (scheme match is case-insensitive)" do
      expect_raises(Components::SafeURL::UnsafeURLError) do
        Components::SafeURL.parse!("JaVaScRiPt:alert(1)")
      end
    end

    it "rejects vbscript:" do
      expect_raises(Components::SafeURL::UnsafeURLError) do
        Components::SafeURL.parse!("vbscript:msgbox(1)")
      end
    end

    it "rejects data: (not on the v1 allowlist)" do
      expect_raises(Components::SafeURL::UnsafeURLError) do
        Components::SafeURL.parse!("data:text/html,<script>alert(1)</script>")
      end
    end

    it "rejects file:" do
      expect_raises(Components::SafeURL::UnsafeURLError) do
        Components::SafeURL.parse!("file:///etc/passwd")
      end
    end

    it "defeats the java\\tscript: control-character bypass (browsers strip control chars before scheme-sniffing)" do
      expect_raises(Components::SafeURL::UnsafeURLError) do
        Components::SafeURL.parse!("java\tscript:alert(1)")
      end
    end

    it "defeats the newline-injected bypass" do
      expect_raises(Components::SafeURL::UnsafeURLError) do
        Components::SafeURL.parse!("java\nscript:alert(1)")
      end
    end

    it "defeats a null-byte-embedded bypass" do
      expect_raises(Components::SafeURL::UnsafeURLError) do
        Components::SafeURL.parse!("java\u0000script:alert(1)")
      end
    end

    it "defeats a leading-whitespace bypass" do
      expect_raises(Components::SafeURL::UnsafeURLError) do
        Components::SafeURL.parse!("   javascript:alert(1)")
      end
    end

    it ".parse returns nil instead of raising for unsafe input" do
      Components::SafeURL.parse("javascript:alert(1)").should be_nil
    end
  end

  describe "allowed URLs" do
    it "allows https:" do
      Components::SafeURL.parse!("https://example.com/path?x=1").to_s.should eq("https://example.com/path?x=1")
    end

    it "allows http:" do
      Components::SafeURL.parse!("http://example.com").to_s.should eq("http://example.com")
    end

    it "allows mailto:" do
      Components::SafeURL.parse!("mailto:person@example.com").to_s.should eq("mailto:person@example.com")
    end

    it "allows tel:" do
      Components::SafeURL.parse!("tel:+15555550100").to_s.should eq("tel:+15555550100")
    end

    it "allows an absolute path with no scheme" do
      Components::SafeURL.parse!("/dashboard?tab=billing").to_s.should eq("/dashboard?tab=billing")
    end

    it "allows a protocol-relative URL" do
      Components::SafeURL.parse!("//cdn.example.com/app.js").to_s.should eq("//cdn.example.com/app.js")
    end

    it "allows a fragment-only URL" do
      Components::SafeURL.parse!("#section-2").to_s.should eq("#section-2")
    end

    it "allows a bare relative path" do
      Components::SafeURL.parse!("dashboard.html").to_s.should eq("dashboard.html")
    end
  end

  describe ".unsafe (the loud, explicit opt-out)" do
    it "allows a non-allowlisted scheme only via the reasoned escape hatch" do
      Components::SafeURL.unsafe("myapp://open", reason: "spec: app-custom URI scheme").to_s.should eq("myapp://open")
    end

    it "requires a non-empty reason" do
      expect_raises(ArgumentError, "requires a non-empty") do
        Components::SafeURL.unsafe("myapp://open", reason: "")
      end
    end
  end

  describe "falsifiability" do
    it "empty URL raises" do
      expect_raises(Components::SafeURL::UnsafeURLError, "empty URL") do
        Components::SafeURL.parse!("")
      end
    end
  end
end

describe Components::SafeURL do
  describe ".parse! scheme allowlist" do
    it "treats a colon after a digit-led name as a relative URL" do
      Components::SafeURL.parse!("1a:x").to_s.should eq("1a:x")
    end

    context "at the boundary: each allowed scheme in any case" do
      it "accepts each allowed scheme in any case" do
        {"http://x", "HTTPS://x", "mailto:a@b.c", "Tel:+1"}.each do |url|
          Components::SafeURL.parse!(url).to_s.should eq(url)
        end
      end
    end

    context "just past the boundary: a one-letter scheme and a scheme one step from the list" do
      it "refuses a one-letter scheme and a scheme one step from the list" do
        expect_raises(Components::SafeURL::UnsafeURLError, /scheme "a" is not allowed/) { Components::SafeURL.parse!("a:x") }
        expect_raises(Components::SafeURL::UnsafeURLError, /scheme "ftp" is not allowed/) { Components::SafeURL.parse!("ftp://x") }
      end
    end
  end

  describe ".parse! control-character stripping" do
    it "strips U+001F and keeps an inner U+0020" do
      Components::SafeURL.parse!("h\u{1F}ttps://x/a b").to_s.should eq("https://x/a b")
    end

    context "at the boundary: a one-character URL, U+007E kept, U+0080 kept" do
      it "accepts a one-character URL, alone and after a stripped control character" do
        Components::SafeURL.parse!("/").to_s.should eq("/")
        Components::SafeURL.parse!("\u{1F}/").to_s.should eq("/")
      end

      it "keeps U+007E, strips U+007F and keeps U+0080" do
        Components::SafeURL.parse!("/~\u{7F}\u{80}").to_s.should eq("/~\u{80}")
      end
    end

    context "just past the boundary: nothing left after stripping" do
      it "refuses an empty URL" do
        expect_raises(Components::SafeURL::UnsafeURLError, /empty URL/) { Components::SafeURL.parse!("") }
      end

      it "refuses a URL that is only control characters and spaces" do
        expect_raises(Components::SafeURL::UnsafeURLError, /empty URL/) { Components::SafeURL.parse!("\u{1F}\u{7F} ") }
      end
    end
  end

  describe ".unsafe reason" do
    it "keeps the URL it vouches for" do
      Components::SafeURL.unsafe("custom:x", reason: "a custom scheme").to_s.should eq("custom:x")
    end

    context "at the boundary: a one-character reason" do
      it "accepts a one-character reason" do
        Components::SafeURL.unsafe("custom:x", reason: "r").to_s.should eq("custom:x")
      end
    end

    context "just past the boundary: an empty and a whitespace-only reason" do
      it "refuses an empty and a whitespace-only reason" do
        {"", " "}.each do |reason|
          expect_raises(ArgumentError, /\ASafeURL\.unsafe requires a non-empty `reason:`\z/) { Components::SafeURL.unsafe("custom:x", reason: reason) }
        end
      end
    end
  end
end
