require "spec"
require "../../../../src/ui"
require "../../../../src/ui/renderers/web_renderer"

private def render(view : UI::View) : String
  renderer = UI::Web::Renderer.new
  view.accept(renderer)
  renderer.output
end

# The editable element of a rendered text area or editor, from its opening
# tag to its closing tag.
private def editable(html : String) : String
  match = html.match(/<div[^>]*contenteditable="true"[^>]*>(.*?)<\/div>/m)
  raise "No editable element in #{html}" unless match
  match[0]
end

private def content(html : String) : String
  match = editable(html).match(/<div[^>]*>(.*?)<\/div>/m)
  raise "No editable content in #{html}" unless match
  match[1]
end

# A placeholder describes an empty field. It is never part of the value, so
# typing into the field cannot extend it and the browser never posts it.
describe UI::Web::Renderer do
  describe "#visit(UI::TextArea)" do
    it "puts the placeholder in an attribute and leaves an empty field empty" do
      notes = UI::TextArea.new("Add care notes")
      html = render(notes)
      editable(html).should contain(%(aria-placeholder="Add care notes"))
      content(html).should eq("")
    end

    it "holds the record's text as the value beside the placeholder" do
      notes = UI::TextArea.new("Add care notes")
      notes.text = "Curious Dutch rabbit."
      html = render(notes)
      content(html).should eq("Curious Dutch rabbit.")
      editable(html).should contain(%(aria-placeholder="Add care notes"))
    end

    it "emits no placeholder attribute without a placeholder" do
      editable(render(UI::TextArea.new)).should_not contain("aria-placeholder")
    end
  end

  describe "#visit(UI::TextEditor)" do
    it "puts the placeholder in an attribute and leaves an empty editor empty" do
      html = render(UI::TextEditor.new("Write code here"))
      editable(html).should contain(%(aria-placeholder="Write code here"))
      content(html).should eq("")
    end
  end

  describe "#inject_theme_css" do
    it "draws the placeholder only while the editable field is empty" do
      css = UI::Web::Renderer.new.inject_theme_css
      css.should contain("[contenteditable][aria-placeholder]:empty::before")
      css.should contain("content: attr(aria-placeholder)")
    end
  end
end
