require "../../spec_helper"
require "../../../../src/components/elements/document/script"
require "../../../../src/components/elements/document/style"
require "../../../../src/components/elements/embedded/media"
require "../../../../src/components/safe/safe_html"

describe Components::Elements::Script do
  describe ".static reason" do
    it "keeps the script it vouches for" do
      Components::Elements::Script.static("x();", reason: "a static script").render.should eq("<script>x();</script>")
    end

    context "at the boundary: a one-character reason" do
      it "accepts a one-character reason" do
        Components::Elements::Script.static("x();", reason: "r").render.should eq("<script>x();</script>")
      end
    end

    context "just past the boundary: an empty and a whitespace-only reason" do
      it "refuses an empty and a whitespace-only reason" do
        {"", " "}.each do |reason|
          expect_raises(ArgumentError, /\AScript\.static requires a non-empty `reason:`\z/) { Components::Elements::Script.static("x();", reason: reason) }
        end
      end
    end
  end
end

describe Components::Elements::Style do
  describe ".css reason" do
    it "keeps the CSS it vouches for" do
      Components::Elements::Style.css("a{}", reason: "static CSS").render.should eq("<style>a{}</style>")
    end

    context "at the boundary: a one-character reason" do
      it "accepts a one-character reason" do
        Components::Elements::Style.css("a{}", reason: "r").render.should eq("<style>a{}</style>")
      end
    end

    context "just past the boundary: an empty and a whitespace-only reason" do
      it "refuses an empty and a whitespace-only reason" do
        {"", " "}.each do |reason|
          expect_raises(ArgumentError, /\AStyle\.css requires a non-empty `reason:` /) { Components::Elements::Style.css("a{}", reason: reason) }
        end
      end
    end
  end
end

describe Components::Elements::Iframe do
  describe ".srcdoc reason" do
    it "keeps the HTML it vouches for" do
      Components::Elements::Iframe.srcdoc("<p>x</p>", reason: "static HTML").render.should contain(%(srcdoc="&lt;p&gt;x&lt;/p&gt;"))
    end

    context "at the boundary: a one-character reason" do
      it "accepts a one-character reason" do
        Components::Elements::Iframe.srcdoc("<p>x</p>", reason: "r").render.should contain(%(srcdoc="&lt;p&gt;x&lt;/p&gt;"))
      end
    end

    context "just past the boundary: an empty and a whitespace-only reason" do
      it "refuses an empty and a whitespace-only reason" do
        {"", " "}.each do |reason|
          expect_raises(ArgumentError, /\AIframe\.srcdoc requires a non-empty `reason:` /) { Components::Elements::Iframe.srcdoc("<p>x</p>", reason: reason) }
        end
      end
    end
  end

  describe "#set_srcdoc reason" do
    it "keeps the HTML it vouches for" do
      Components::Elements::Iframe.new.set_srcdoc("<p>x</p>", reason: "static HTML").render.should contain(%(srcdoc="&lt;p&gt;x&lt;/p&gt;"))
    end

    context "at the boundary: a one-character reason" do
      it "accepts a one-character reason" do
        Components::Elements::Iframe.new.set_srcdoc("<p>x</p>", reason: "r").render.should contain(%(srcdoc="&lt;p&gt;x&lt;/p&gt;"))
      end
    end

    context "just past the boundary: an empty and a whitespace-only reason" do
      it "refuses an empty and a whitespace-only reason" do
        {"", " "}.each do |reason|
          expect_raises(ArgumentError, /\AIframe#set_srcdoc requires a non-empty `reason:` /) { Components::Elements::Iframe.new.set_srcdoc("<p>x</p>", reason: reason) }
        end
      end
    end
  end
end

describe Components::SafeHTML do
  describe ".unsafe reason" do
    it "keeps the markup it vouches for" do
      Components::SafeHTML.unsafe("<b>x</b>", reason: "trusted markup").to_s.should eq("<b>x</b>")
    end

    context "at the boundary: a one-character reason" do
      it "accepts a one-character reason" do
        Components::SafeHTML.unsafe("<b>x</b>", reason: "r").to_s.should eq("<b>x</b>")
      end
    end

    context "just past the boundary: an empty and a whitespace-only reason" do
      it "refuses an empty and a whitespace-only reason" do
        {"", " "}.each do |reason|
          expect_raises(ArgumentError, /\ASafeHTML\.unsafe requires a non-empty `reason:` /) { Components::SafeHTML.unsafe("<b>x</b>", reason: reason) }
        end
      end
    end
  end
end
