require "../../spec_helper"
require "../../../../scripts/value_motion_catalog"

# The value motion catalog pages (BUILD_PLAN C3) are generated from the
# effects' own Crystal: the committed pages must be what the generator
# writes today, so a change to an effect shows up on its page.
describe ValueMotionCatalog do
  it "matches the committed pages (regenerate with scripts/regenerate_value_motion_catalog.cr)" do
    ValueMotionCatalog.pages.each do |file_name, html|
      path = File.join(ValueMotionCatalog::OUTPUT_DIRECTORY, file_name)
      File.exists?(path).should be_true
      File.read(path).should eq(html)
    end
  end

  it "has a page for each effect, each with a demo, a timing table and a Reduce Motion form" do
    pages = ValueMotionCatalog.pages
    pages.keys.sort.should eq(["09-32-rolling-price.html", "51-drawn-check-mark.html", "stepper-roll.html"])
    ValueMotionCatalog.list_of_entries.each do |entry|
      entry.list_of_demos.should_not be_empty
      entry.list_of_timing_rows.should_not be_empty
      entry.reduced_motion.should_not be_empty
    end
  end

  it "loads ap-controls.js and ap-controls.css on every page" do
    ValueMotionCatalog.pages.each_value do |html|
      html.should contain(%(src="../../../../public/js/ap-controls.js"))
      html.should contain("public/css/ap-controls.css")
    end
  end
end
