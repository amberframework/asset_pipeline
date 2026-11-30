require "../../spec_helper"
require "../../../../src/ui"
require "../../../../src/ui/validation_scenes/surfaces_catalog_page"

# The surfaces wave's catalog pages (BUILD_PLAN C5) are generated from the
# same `SurfacesScene` the macOS capture renders; the committed pages must
# match what `scripts/regenerate_surfaces_catalog.cr` writes.
private alias CatalogPage = UI::ValidationScenes::SurfacesCatalogPage

# A lane run with one effect row: a known failure on the 40-row screen, a
# failed gate on the 120-row screen, and one crossed gate on another row.
private def fixture_run(entry : CatalogPage::Entry) : CatalogPage::MeasuredRun
  known_failure = CatalogPage::MeasuredGate.new("first_mount_ms", "96.6", "<= 50.0", :known_failure, "81.2", "<= 102")
  passed = CatalogPage::MeasuredGate.new("taps that reached the handler", "40", ">= 40", :pass)
  failed = CatalogPage::MeasuredGate.new("main-thread stalls over 16 ms", "2", "<= 0", :fail)
  CatalogPage::MeasuredRun.new(
    "0123abcd", "m4-mini-01", "FAIL (1 of 385 gates crossed)", "surfaces-lane-0123abcd.md",
    [CatalogPage::CrossedGate.new("toggle_failure", "input_queue_mean_ms", "measured 6.0, slower than the baseline 1.7 (allowed <= 3.7)")],
    CatalogPage::PlainRow.new("press", [CatalogPage::MeasuredGate.new("first_mount_ms", "82.1", "<= 50.0", :known_failure, "81.2", "<= 102")]),
    {entry.lane_row => CatalogPage::MeasuredRow.new([passed, known_failure], [passed, failed])})
end

describe UI::ValidationScenes::SurfacesCatalogPage do
  root = File.expand_path("../../../..", __DIR__)

  it "matches every committed page" do
    UI::ValidationScenes::SurfacesCatalogPage.pages(root).each do |file_name, html|
      path = File.join(root, UI::ValidationScenes::SurfacesCatalogPage::OUTPUT_DIRECTORY, file_name)
      File.exists?(path).should be_true
      File.read(path).should eq(html)
    end
  end

  it "gives each effect its timing, Reduce Motion form, web-only part and Linux look" do
    UI::ValidationScenes::SurfacesCatalogPage.pages(root).each do |_file_name, html|
      %w[Timing Reduce\ Motion Web\ only macOS\ and\ iOS Linux].each { |term| html.should contain("<dt>#{term}</dt>") }
    end
  end

  it "shows the portrait cut to the face a Mac found" do
    avatar_page = UI::ValidationScenes::SurfacesCatalogPage.pages(root).find! { |file_name, _| file_name.starts_with?("45-") }[1]
    avatar_page.should contain(%(data-ap-avatar-crop="face"))
    avatar_page.should contain(%(data-ap-avatar-crop="center"))
  end

  it "keeps the page three quarters of the window wide" do
    UI::ValidationScenes::SurfacesCatalogPage.pages(root).first[1].should contain("width: min(100%, 75vw)")
  end
  describe ".gate_tables" do
    entry = CatalogPage::LIST_OF_ENTRIES.first
    html = CatalogPage.gate_tables(entry, fixture_run(entry))

    it "shows a known failure with its baseline and allowance, not as a failure" do
      html.should contain("<td>first mount of the 40-row screen (ms)</td><td>96.6</td><td>&lt;= 50.0</td><td>known failure (baseline 81.2, allowed &lt;= 102)</td>")
    end

    it "says under the table that the known failure belongs to the screen" do
      html.should contain(%(<p class="gates-note">First mount is a known failure of the 40-row screen itself (the plain press row measures 82.1 ms); the effect is held at its baseline of 81.2 ms (allowed &lt;= 102).</p>))
    end

    it "names the run, its verdict and the committed excerpt in the caption" do
      html.should contain("lane run of commit 0123abcd on m4-mini-01")
      html.should contain("The run failed overall on one gate outside C5: toggle_failure / input_queue_mean_ms")
      html.should contain(%(<a href="surfaces-lane-0123abcd.md">))
    end

    it "shows the 120-row screen and its failed gate" do
      html.should contain("<caption>120-row screen (#{entry.lane_row}_120), same run</caption>")
      html.should contain("<td>2</td><td>&lt;= 0</td><td>fail</td>")
      html.should contain(%(<p class="gates-note">1 of 2 gates failed.</p>))
    end

    it "says when a row has not been recorded" do
      CatalogPage.gate_tables(entry, nil).should contain("has not been recorded yet")
    end
  end

  it "reads both screens of every effect, and the excerpt it cites, from the committed JSON" do
    run = CatalogPage::MeasuredRun.from_json(File.read(File.join(root, CatalogPage::MEASURED_PATH)))
    CatalogPage::LIST_OF_ENTRIES.each do |entry|
      measured = run.rows[entry.lane_row]
      measured.list_of_gates.should_not be_empty
      measured.list_of_gates_120.should_not be_empty
    end
    File.exists?(File.join(root, CatalogPage::OUTPUT_DIRECTORY, run.excerpt)).should be_true
  end
end
