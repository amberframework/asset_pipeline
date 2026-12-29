require "./spec_helper"
require "json"

# validation/build_index.py shows Apple's picture for each page. The pictures are
# not in this repository (issue #244), so a page without its local picture links
# to Apple's own page.

private VALIDATION_DIRECTORY = File.expand_path("../../.claude/skills/apple-platform-guide/validation", __DIR__)
private RENDER_PROGRAM       = "import json, sys; sys.path.insert(0, sys.argv[1]); import build_index; print(build_index.render_hig_ref(json.loads(sys.argv[2])))"
private APPLE_PAGES          = "https://developer.apple.com/design/human-interface-guidelines/"
private NO_REFERENCE         = "<span class='missing'>no HIG ref</span>"

private def render_hig_ref(row : Hash(String, String?)) : String
  output = IO::Memory.new
  error = IO::Memory.new
  status = Process.run("python3", ["-B", "-c", RENDER_PROGRAM, VALIDATION_DIRECTORY, row.to_json], output: output, error: error)
  raise "build_index.py failed: #{error}" unless status.success?
  output.to_s.chomp
end

describe "build_index.py render_hig_ref" do
  it "links to Apple's page when the local picture is absent" do
    render_hig_ref({"slug" => "sheets", "hig_ref_image" => "../apple-hig/images/absent.png"} of String => String?)
      .should eq("<a href='#{APPLE_PAGES}sheets'>Apple's page</a>")
  end

  it "shows the local picture when there is one" do
    render_hig_ref({"slug" => "sheets", "hig_ref_image" => "README.md"} of String => String?)
      .should eq("<a href='README.md'><img class='small' src='README.md'></a>")
  end

  it "says so when the page has no picture, an empty one or null" do
    render_hig_ref({"slug" => "sheets"} of String => String?).should eq(NO_REFERENCE)
    render_hig_ref({"slug" => "sheets", "hig_ref_image" => ""} of String => String?).should eq(NO_REFERENCE)
    render_hig_ref({"slug" => "sheets", "hig_ref_image" => nil} of String => String?).should eq(NO_REFERENCE)
  end

  it "links to Apple's list of pages for an empty slug" do
    render_hig_ref({"slug" => "", "hig_ref_image" => "absent.png"} of String => String?).should eq("<a href='#{APPLE_PAGES}'>Apple's page</a>")
  end

  it "escapes a slug and a picture name inside the link" do
    render_hig_ref({"slug" => "a'b<c>&\"d", "hig_ref_image" => "absent.png"} of String => String?)
      .should eq("<a href='#{APPLE_PAGES}a&#x27;b&lt;c&gt;&amp;&quot;d'>Apple's page</a>")
    render_hig_ref({"slug" => "sheets", "hig_ref_image" => "x'y/../README.md"} of String => String?)
      .should eq("<a href='x&#x27;y/../README.md'><img class='small' src='x&#x27;y/../README.md'></a>")
  end
end
