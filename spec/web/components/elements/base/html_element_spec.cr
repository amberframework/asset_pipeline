require "../../../spec_helper"
require "../../../../../src/components/elements/base/html_element"
require "../../../../../src/components/elements/base/void_element"
require "../../../../../src/components/elements/base/container_element"

# Test implementations
class TestVoidElement < Components::Elements::VoidElement
  def initialize(**attrs)
    super("test-void", **attrs)
  end
end

class TestContainerElement < Components::Elements::ContainerElement
  def initialize(**attrs)
    super("test-container", **attrs)
  end
end

describe Components::Elements::HTMLElement do
  describe "attribute management" do
    it "sets attributes during initialization" do
      element = TestContainerElement.new(id: "test", class: "foo bar")
      element["id"].should eq("test")
      element["class"].should eq("foo bar")
    end

    it "sets and gets attributes" do
      element = TestContainerElement.new
      element.set_attribute("data-test", "value")
      element["data-test"].should eq("value")
    end

    it "removes attributes" do
      element = TestContainerElement.new(id: "test")
      element.remove_attribute("id")
      element["id"].should be_nil
    end

    it "validates ID attributes" do
      element = TestContainerElement.new

      expect_raises(ArgumentError, "ID cannot be empty") do
        element.set_attribute("id", "")
      end

      expect_raises(ArgumentError, "ID cannot contain ASCII whitespace") do
        element.set_attribute("id", "test id")
      end
    end

    it "validates tabindex attributes" do
      element = TestContainerElement.new

      element.set_attribute("tabindex", "0")
      element["tabindex"].should eq("0")

      element.set_attribute("tabindex", "-1")
      element["tabindex"].should eq("-1")

      expect_raises(ArgumentError, "tabindex must be an integer") do
        element.set_attribute("tabindex", "abc")
      end
    end
  end

  describe "class management" do
    it "adds classes" do
      element = TestContainerElement.new
      element.add_class("foo bar")
      element["class"].should eq("foo bar")

      element.add_class("baz")
      element["class"].should eq("foo bar baz")
    end

    it "prevents duplicate classes" do
      element = TestContainerElement.new
      element.add_class("foo bar")
      element.add_class("foo baz")
      element["class"].should eq("foo bar baz")
    end

    it "removes classes" do
      element = TestContainerElement.new(class: "foo bar baz")
      element.remove_class("bar")
      element["class"].should eq("foo baz")

      element.remove_class("foo baz")
      element["class"].should be_nil
    end

    it "checks for specific classes" do
      element = TestContainerElement.new(class: "foo bar")
      element.has_class?("foo").should be_true
      element.has_class?("bar").should be_true
      element.has_class?("baz").should be_false
    end
  end

  describe "style management" do
    it "adds styles" do
      element = TestContainerElement.new
      element.add_style("color: red")
      element["style"].should eq("color: red")

      element.add_style("font-size: 14px")
      element["style"].should eq("color: red; font-size: 14px")
    end
  end

  describe "rendering" do
    it "escapes attribute values" do
      element = TestContainerElement.new(title: "Test \"Quote\" & <Tag>")
      element.render.should contain("title=\"Test &quot;Quote&quot; &amp; &lt;Tag&gt;\"")
    end

    it "escapes HTML content" do
      element = TestContainerElement.new
      element << "<script>alert('XSS')</script>"
      element.render.should contain("&lt;script&gt;alert(&#39;XSS&#39;)&lt;/script&gt;")
    end
  end
end

describe Components::Elements::VoidElement do
  it "renders as self-closing tag" do
    element = TestVoidElement.new(id: "test")
    element.render.should eq("<test-void id=\"test\">")
  end

  it "cannot have children" do
    element = TestVoidElement.new

    expect_raises(ArgumentError, "Void element <test-void> cannot have children") do
      element << "content"
    end

    expect_raises(ArgumentError, "Void element <test-void> cannot have children") do
      element.add_child("content")
    end
  end

  it "reports as void element" do
    element = TestVoidElement.new
    element.void_element?.should be_true
    element.can_have_children?.should be_false
  end
end

describe Components::Elements::ContainerElement do
  it "renders with opening and closing tags" do
    element = TestContainerElement.new(id: "test")
    element.render.should eq("<test-container id=\"test\"></test-container>")
  end

  it "adds and renders children" do
    element = TestContainerElement.new
    element << "Hello"
    element << TestContainerElement.new(class: "nested")

    rendered = element.render
    rendered.should contain("Hello")
    rendered.should contain("<test-container class=\"nested\">")
  end

  it "supports method chaining" do
    element = TestContainerElement.new
      .set_attribute("id", "test")
      .add_class("foo")
      .add_style("color: red")
    element << "Content"

    element["id"].should eq("test")
    element["class"].should eq("foo")
    element["style"].should eq("color: red")
    element.children_count.should eq(1)
  end

  it "builds content with blocks" do
    element = TestContainerElement.new.build do |e|
      e << "Line 1"
      e << TestContainerElement.new(class: "nested")
      e << "Line 2"
    end

    element.children_count.should eq(3)
  end

  it "can be initialized and have content added" do
    element = TestContainerElement.new(id: "test")
    element << "Hello World"
    element.children_count.should eq(1)
    element.render.should eq("<test-container id=\"test\">Hello World</test-container>")
  end

  it "clears children" do
    element = TestContainerElement.new
    element << "One" << "Two" << "Three"
    element.children_count.should eq(3)

    element.clear
    element.children_count.should eq(0)
    element.empty?.should be_true
  end

  it "reports as container element" do
    element = TestContainerElement.new
    element.void_element?.should be_false
    element.can_have_children?.should be_true
  end
end

describe Components::Elements::HTMLElement do
  describe "#set_attribute" do
    it "keeps a data attribute" do
      TestContainerElement.new.set_attribute("data-a", "x")["data-a"].should eq("x")
    end

    context "at the boundary: one character, U+0021, U+007E and U+00A0" do
      it "accepts a one-character name" do
        TestContainerElement.new.set_attribute("a", "x")["a"].should eq("x")
      end

      it "accepts U+0021, the first character past the C0 controls and space" do
        TestContainerElement.new.set_attribute("data-a!", "x")["data-a!"].should eq("x")
      end

      it "accepts U+007E below DEL and U+00A0 above the C1 controls" do
        TestContainerElement.new.set_attribute("data-a~", "x")["data-a~"].should eq("x")
        TestContainerElement.new.set_attribute("data-a\u{A0}", "x")["data-a\u{A0}"].should eq("x")
      end
    end

    context "just past the boundary: empty, U+0000, U+001F, U+0020, U+007F to U+009F, and the seven syntax characters" do
      it "refuses an empty name" do
        expect_raises(ArgumentError, /\ASafeHTML ban: attribute name cannot be empty\.\z/) { TestContainerElement.new.set_attribute("", "x") }
      end

      it "refuses U+0000, U+001F and U+0020" do
        {"data-a\u{0}", "data-a\u{1F}", "data-a "}.each do |name|
          expect_raises(ArgumentError, /\ASafeHTML ban: malformed attribute name /) { TestContainerElement.new.set_attribute(name, "x") }
        end
      end

      it "refuses U+007F and U+009F" do
        {"data-a\u{7F}", "data-a\u{9F}"}.each do |name|
          expect_raises(ArgumentError, /\ASafeHTML ban: malformed attribute name /) { TestContainerElement.new.set_attribute(name, "x") }
        end
      end

      it "refuses each of / \\ > < \" ' = inside the printable ASCII range" do
        {'/', '\\', '>', '<', '"', '\'', '='}.each do |char|
          expect_raises(ArgumentError, /\ASafeHTML ban: malformed attribute name /) { TestContainerElement.new.set_attribute("data-a#{char}", "x") }
        end
      end
    end
  end

  describe "#set_attribute event-handler ban" do
    it "keeps a name that holds on after its first character" do
      TestContainerElement.new.set_attribute("data-onx", "x")["data-onx"].should eq("x")
    end

    context "at the boundary: on alone and on followed by a digit" do
      it "accepts a two-letter on and an on followed by a digit" do
        TestContainerElement.new.set_attribute("on", "x")["on"].should eq("x")
        TestContainerElement.new.set_attribute("on1", "x")["on1"].should eq("x")
      end
    end

    context "just past the boundary: on followed by one letter" do
      it "refuses on followed by one letter, in any case" do
        expect_raises(ArgumentError, /inline event-handler attribute "onx" is forbidden/) { TestContainerElement.new.set_attribute("onx", "x") }
        expect_raises(ArgumentError, /inline event-handler attribute "ONCLICK" is forbidden/) { TestContainerElement.new.set_attribute("ONCLICK", "x") }
      end
    end
  end

  describe "#tabindex" do
    it "keeps a tabindex of 3" do
      TestContainerElement.new.set_attribute("tabindex", "3")["tabindex"].should eq("3")
    end

    context "at the boundary: -1, 0 and values past Int32::MIN and Int32::MAX" do
      it "accepts -1, 0 and values past Int32::MIN and Int32::MAX, since it is matched and not parsed" do
        {"-1", "0", "-99999999999", "99999999999"}.each do |value|
          TestContainerElement.new.set_attribute("tabindex", value)["tabindex"].should eq(value)
        end
      end
    end

    context "just past the boundary: a plus sign, a decimal and empty" do
      it "refuses an explicit plus sign, a decimal and an empty value" do
        {"+1", "1.0", ""}.each do |value|
          expect_raises(ArgumentError, /\Atabindex must be an integer\z/) { TestContainerElement.new.set_attribute("tabindex", value) }
        end
      end

      it "refuses 1 followed by a newline" do
        expect_raises(ArgumentError, /\Atabindex must be an integer\z/) { TestContainerElement.new.set_attribute("tabindex", "1\n") }
      end
    end
  end

  # HTML Living Standard §3.2.6 (id) and Infra §4.6 (ASCII whitespace).
  describe "#id" do
    it "keeps an id" do
      TestContainerElement.new(id: "main")["id"].should eq("main")
    end

    context "at the boundary of an id" do
      it "keeps a single character, vertical tab and nonbreaking space" do
        element = TestContainerElement.new
        element.set_attribute("id", nil)["id"].should be_nil
        {"main", "a", "\u{B}", "a\u{A0}b"}.each do |value|
          element.set_attribute("id", value)["id"].should eq(value)
        end
      end
    end

    context "just past the boundary of an id" do
      it "refuses an empty id" do
        expect_raises(ArgumentError, /\AID cannot be empty\z/) { TestContainerElement.new.set_attribute("id", "") }
      end

      {"\t", "\n", "\f", "\r", " "}.each do |space|
        it "refuses #{space.inspect} alone and inside an id before changing the element" do
          element = TestContainerElement.new(id: "a")
          {space, "a#{space}b"}.each do |value|
            expect_raises(ArgumentError, /\AID cannot contain ASCII whitespace\z/) { element.set_attribute("id", value) }
            element["id"].should eq("a")
          end
        end
      end
    end
  end
end
