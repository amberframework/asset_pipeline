require "../../spec_helper"
require "../../../../src/ui"

# C6a, disclosure, overlays and toasts: the Crystal API (`UI::Accordion`,
# `UI::Snackbar`'s close and countdown, `UI::Popover#trigger_label`,
# `UI::ShareButton`, `UI::Effects::StateCursor`) and the HTML the web
# renderer writes for each state. The motion itself is measured by the web
# lane (spec/web_latency/overlay_pages_probe.cr).
module OverlaysSpecSupport
  def self.render(view : UI::View) : String
    UI::Web::Renderer.new.render(view)
  end

  def self.faq(open_index : Int32? = 0) : UI::Accordion
    faq = UI::Accordion.new(group_name: "faq", open_index: open_index)
    faq.add_section("Cost") { |section| section.content << UI::Label.new("Twelve dollars").as(UI::View) }
    faq.add_section("Cancel") { |section| section.content << UI::Label.new("Any time").as(UI::View) }
    faq.add_section("Trial") { |section| section.content << UI::Label.new("Fourteen days").as(UI::View) }
    faq
  end
end

describe UI::Accordion do
  describe "#open_index=" do
    it "opens one section and closes the others" do
      faq = OverlaysSpecSupport.faq
      faq.list_of_sections.map(&.expanded).should eq([true, false, false])
      faq.open_index = 2
      faq.list_of_sections.map(&.expanded).should eq([false, false, true])
    end

    it "closes every section with nil" do
      faq = OverlaysSpecSupport.faq
      faq.open_index = nil
      faq.list_of_sections.none?(&.expanded).should be_true
    end

    it "raises for a section it does not have" do
      expect_raises(UI::Accordion::SectionOutOfRangeError) { OverlaysSpecSupport.faq.open_index = 3 }
    end
  end

  describe "#add_section" do
    it "gives each section the accordion's group name" do
      OverlaysSpecSupport.faq.list_of_sections.map(&.group_name).uniq.should eq(["faq"])
    end

    it "opens a section added later when the open index names it" do
      faq = UI::Accordion.new(group_name: "later", open_index: 1)
      faq.add_section(UI::DisclosureGroup.new("First"))
      faq.open_index.should be_nil
      faq.add_section(UI::DisclosureGroup.new("Second"))
      faq.add_section(UI::DisclosureGroup.new("Third"))
      faq.open_index.should eq(1)
      faq.list_of_sections.map(&.expanded).should eq([false, true, false])
    end
  end

  describe "#open_index_after_header_click" do
    it "opens the clicked section, or closes it when it was open" do
      faq = OverlaysSpecSupport.faq
      faq.open_index_after_header_click(1).should eq(1)
      faq.open_index_after_header_click(0).should be_nil
    end
  end

  describe "#fallback_view" do
    it "stacks the sections with their expanded flags" do
      stack = OverlaysSpecSupport.faq.fallback_view.as(UI::VStack)
      stack.children.size.should eq(3)
    end
  end

  describe "web rendering" do
    it "writes one <details> per section sharing the group name, the open one marked open" do
      html = OverlaysSpecSupport.render(OverlaysSpecSupport.faq)
      html.should contain(%(data-component="accordion"))
      html.scan(%(<details class="ap-disclosure" data-component="disclosure" name="faq")).size.should eq(3)
      html.scan(%( open="")).size.should eq(1)
      html.scan("<summary").size.should eq(3)
    end

    it "writes every section's content, closed or open, so it can open in the browser" do
      html = OverlaysSpecSupport.render(OverlaysSpecSupport.faq(open_index: nil))
      html.should contain("Fourteen days")
      html.should_not contain(%( open=""))
    end

    it "draws the chevron from the shipped icon, hidden from assistive technology" do
      html = OverlaysSpecSupport.render(OverlaysSpecSupport.faq)
      html.should contain(%(class="ap-icon ap-disclosure__chevron" viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"))
    end
  end
end

describe UI::DisclosureGroup do
  it "renders on its own with no name" do
    group = UI::DisclosureGroup.new("Advanced", expanded: true)
    html = OverlaysSpecSupport.render(group)
    html.should contain("<details")
    html.should_not contain("name=")
    html.should contain(%( open=""))
  end
end

describe UI::Snackbar do
  describe "#duration" do
    it "reads and writes the countdown in seconds through dismiss_after" do
      toast = UI::Snackbar.new("Saved")
      toast.duration.should eq(4.0)
      toast.duration = 2.5
      toast.dismiss_after.should eq(2.5.seconds)
      toast.duration = 0.0
      toast.dismiss_after.should be_nil
      toast.duration.should eq(0.0)
    end
  end

  describe "web rendering" do
    it "writes the toast hidden until presented, with its countdown" do
      html = OverlaysSpecSupport.render(UI::Snackbar.new("Saved"))
      html.should contain(%(data-component="toast"))
      html.should contain(%(data-ap-effect="toast"))
      html.should contain(%(data-ap-toast-dismiss-after="4000"))
      html.should contain(%( hidden=""))
      html.should contain(%(role="status"))
    end

    it "writes an X close button with its accessible name and a 44-point hit area" do
      toast = UI::Snackbar.new("Saved")
      toast.is_presented = true
      toast.close_button_label = "Dismiss"
      html = OverlaysSpecSupport.render(toast)
      html.should_not contain(%( hidden=""))
      html.should contain(%(class="ap-toast__close" data-ap-toast-leave="close" aria-label="Dismiss"))
      html.should contain("min-width: 44.0px; min-height: 44.0px")
      html.should contain(%(class="ap-icon ap-toast__close-icon"))
    end

    it "writes the action, and leaves out the close button when asked" do
      toast = UI::Snackbar.new("Deleted", action_label: "Undo")
      toast.has_close_button = false
      toast.dismiss_after = nil
      toast.pauses_on_hover = false
      html = OverlaysSpecSupport.render(toast)
      html.should contain(%(data-ap-toast-leave="action"))
      html.should_not contain("ap-toast__close")
      html.should contain(%(data-ap-toast-dismiss-after="0"))
      html.should contain(%(data-ap-toast-pauses-on-hover="false"))
    end
  end
end

describe UI::Tooltip do
  it "writes an anchored role=tooltip bubble on the preferred side" do
    {top: "top", bottom: "bottom", leading: "inline-start", trailing: "inline-end"}.each do |side, area|
      tip = UI::Tooltip.new("Rated 4.9")
      tip.position = side
      tip.content = UI::Button.new("4.9")
      html = OverlaysSpecSupport.render(tip)
      html.should contain(%(role="tooltip" data-ap-floating="" style="position-area: #{area}"))
      html.should contain(%(data-ap-effect="anchored"))
    end
  end

  it "writes its delay as a custom property" do
    tip = UI::Tooltip.new("Help")
    tip.delay = 0.25
    OverlaysSpecSupport.render(tip).should contain("--ap-tooltip-delay: 250ms")
  end
end

describe UI::MenuButton do
  it "writes a trigger whose popovertarget names its [popover] menu" do
    menu = UI::MenuButton.new("Actions")
    menu.id = "actions"
    menu.is_pull_down = true
    menu.add_item("Rename")
    menu.add_item("Delete", is_destructive: true)
    html = OverlaysSpecSupport.render(menu)
    html.should contain(%(popovertarget="actions-menu"))
    html.should contain(%(id="actions-menu" popover="" role="menu"))
    html.should contain("--ap-stagger-count: 2")
    html.should contain("--ap-stagger-index: 1")
    html.should contain("data-ap-destructive")
    html.should_not contain("aria-checked")
  end

  it "marks a pop-up menu's selected item" do
    menu = UI::MenuButton.new("Sort")
    menu.add_item("Newest")
    menu.add_item("Oldest")
    menu.selected_index = 1
    html = OverlaysSpecSupport.render(menu)
    html.scan(%(aria-checked="true")).size.should eq(1)
    html.scan(%(role="menuitemradio")).size.should eq(2)
  end

  it "closes the menu when an item is chosen" do
    menu = UI::MenuButton.new("Actions")
    menu.id = "actions"
    menu.add_item("Rename")
    OverlaysSpecSupport.render(menu).should contain(%(popovertarget="actions-menu" popovertargetaction="hide"))
  end

  it "writes no menu when it has no items" do
    OverlaysSpecSupport.render(UI::MenuButton.new("Empty")).should_not contain("popover")
  end
end

describe UI::Popover do
  it "renders the surface on its own without a trigger label" do
    popover = UI::Popover.new(UI::Label.new("Details"))
    html = OverlaysSpecSupport.render(popover)
    html.should contain(%(data-component="popover"))
    html.should_not contain("popovertarget")
    html.should contain(%( hidden=""))
  end

  it "opens from its trigger on the side away from its arrow edge" do
    popover = UI::Popover.new(UI::Label.new("Details"), :top)
    popover.id = "info"
    popover.trigger_label = "Info"
    html = OverlaysSpecSupport.render(popover)
    html.should contain(%(popovertarget="info-popover"))
    html.should contain(%(id="info-popover" popover=""))
    html.should contain("position-area: bottom")
  end
end

describe UI::ShareButton do
  it "writes the share effect with the link, the title and the labels" do
    share = UI::ShareButton.new("https://example.com/i/1", title: "Invoice 1")
    share.text = "From Maple"
    html = OverlaysSpecSupport.render(share)
    html.should contain(%(data-ap-effect="share"))
    html.should contain(%(data-ap-share-url="https://example.com/i/1"))
    html.should contain(%(data-ap-share-title="Invoice 1"))
    html.should contain(%(data-ap-share-text="From Maple"))
    html.should contain(%(data-ap-share-copied-label="Link copied"))
    html.should contain(%(class="ap-icon ap-share-button__icon"))
  end

  it "falls back to a plain button with the same label and id" do
    share = UI::ShareButton.new("https://example.com", label: "Send")
    share.id = "send"
    button = share.fallback_view.as(UI::Button)
    button.label.should eq("Send")
    button.id.should eq("send")
  end
end

describe UI::Sheet do
  it "rises in when presented and stays hidden otherwise" do
    sheet = UI::Sheet.new(UI::Label.new("Sign in"))
    OverlaysSpecSupport.render(sheet).should contain(%( hidden=""))
    sheet.is_presented = true
    html = OverlaysSpecSupport.render(sheet)
    html.should contain(%(class="ap-sheet" data-component="sheet" data-ap-effect="sheet" role="dialog" aria-modal="true"))
    html.should_not contain(%( hidden=""))
  end

  it "takes its dialog name from the accessibility label" do
    sheet = UI::Sheet.new(UI::Label.new("Sign in"))
    sheet.accessibility_label = "Sign in"
    OverlaysSpecSupport.render(sheet).should contain(%(aria-modal="true" aria-label="Sign in"))
  end
end

describe UI::Effects::StateCursor do
  it "runs off the main thread and names its cursor for CSS" do
    UI::Effects::StateCursor.runs_on.should eq(UI::Effect::RunsOn::RenderServer)
    attributes = UI::Effects::StateCursor.new(cursor: :grab).web_attributes
    attributes.effect_name.should eq("state-cursor")
    attributes.list_of_custom_properties.map(&.to_css).should eq(["--ap-cursor: grab"])
  end

  it "maps every cursor to a CSS keyword" do
    UI::Effects::StateCursor::Cursor.values.map(&.css_keyword).should eq(["default", "pointer", "text", "grab", "crosshair"])
  end

  it "is written on the control by the web renderer" do
    html = OverlaysSpecSupport.render(UI::Button.new("Go").with_effect(UI::Effects::StateCursor.new))
    html.should contain(%(data-ap-effect="state-cursor"))
    html.should contain("--ap-cursor: pointer")
  end
end

describe UI::Web::InlineIcon do
  it "inlines each icon the overlays draw from the shipped sprite" do
    sprite = File.read(File.expand_path("../../../../public/icons/ap-icons.svg", __DIR__))
    UI::Web::InlineIcon::LIST_OF_BODIES.each do |icon_name, body|
      sprite.should contain(%(<symbol id="ap-icon-#{icon_name}" viewBox="0 0 24 24">#{body}</symbol>))
    end
  end

  # Without ap-overlays.css an icon would otherwise fill its container.
  it "gives each inline icon an intrinsic size" do
    UI::Web::InlineIcon.svg("close", "x").to_s.should contain(%(width="20" height="20"))
  end
end

describe "ap-overlays.css" do
  css = File.read(File.expand_path("../../../../public/css/ap-overlays.css", __DIR__))
  tokens = File.read(File.expand_path("../../../../src/ui/design_tokens/dist/web_tokens.css", __DIR__))

  it "names only motion tokens that exist" do
    css.scan(/var\((--ap-motion-[a-z0-9-]+)/).map { |match| match[1] }.uniq.each do |token_name|
      tokens.should contain("#{token_name}:")
    end
  end

  it "writes no duration of its own other than 0 ms (the tooltip delay comes from Tooltip#delay)" do
    css.gsub("var(--ap-tooltip-delay, 500ms)", "").scan(/\b(\d+(?:\.\d+)?)(ms|s)\b/).each do |match|
      "#{match[1]}#{match[2]}".should eq("0ms") unless match[1] == "0"
    end
  end

  # A position-area that pairs a physical keyword (bottom) with a logical
  # one (span-inline-end) is invalid, computes to none, and leaves the menu
  # in the window's corner instead of beside its trigger.
  it "writes each position-area in one keyword family (all logical)" do
    physical = {"top", "bottom", "left", "right", "center"}
    list_of_position_areas = css.scan(/position-area:\s*([^;]+);/).map { |match| match[1].strip }
    list_of_position_areas.should_not be_empty
    list_of_position_areas.each do |position_area|
      keywords = position_area.split
      next if keywords == ["none"]
      next if keywords.size == 1
      keywords.none? { |keyword| physical.includes?(keyword.sub("span-", "")) }.should be_true
    end
  end

  it "has a Reduce Motion block for the moves" do
    css.should contain("@media (prefers-reduced-motion: reduce)")
    css.should contain("--ap-motion-duration-reduced-motion")
  end

  it "keeps overlays inside the window" do
    css.should contain("position-try-fallbacks: flip-block, flip-inline, flip-block flip-inline")
    css.should contain("max-inline-size: calc(100vw - 16px)")
    css.should contain("max-block-size: calc(100vh - 16px)")
  end
end

describe UI::Accordion do
  describe "#open_index=" do
    # The API declares open_index as Int32?, so these edges stay Int32.
    it "opens a middle section" do
      faq = OverlaysSpecSupport.faq(open_index: nil)
      faq.open_index = 1
      faq.open_index.should eq(1)
    end

    context "at the boundary: the first and last sections, and nil" do
      it "accepts 0 and the last section's index" do
        faq = OverlaysSpecSupport.faq(open_index: nil)
        faq.open_index = 0
        faq.open_index.should eq(0)
        faq.open_index = 2
        faq.open_index.should eq(2)
      end

      it "takes nil on an accordion with no sections" do
        empty = UI::Accordion.new(group_name: "empty")
        empty.open_index = nil
        empty.open_index.should be_nil
      end
    end

    context "just past the boundary: -1, the section count, and any index with no sections" do
      it "refuses -1 and the section count and keeps the open section" do
        faq = OverlaysSpecSupport.faq(open_index: nil)
        faq.open_index = 2
        expect_raises(UI::Accordion::SectionOutOfRangeError, /\Aopen_index -1 is outside the accordion's 3 sections/) do
          faq.open_index = -1
        end
        expect_raises(UI::Accordion::SectionOutOfRangeError, /\Aopen_index 3 is outside the accordion's 3 sections/) do
          faq.open_index = 3
        end
        faq.open_index.should eq(2)
      end

      it "refuses index 0 on an accordion with no sections" do
        empty = UI::Accordion.new(group_name: "empty")
        expect_raises(UI::Accordion::SectionOutOfRangeError, /\Aopen_index 0 is outside the accordion's 0 sections/) do
          empty.open_index = 0
        end
      end
    end
  end
end
