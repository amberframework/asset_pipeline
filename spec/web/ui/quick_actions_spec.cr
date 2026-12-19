require "spec"
require "../../../src/ui"

describe UI::QuickActionsCatalog do
  it "collects shortcut item metadata into a manifest" do
    catalog = UI::QuickActionsCatalog.new
    catalog.add_action(
      type: "com.assetpipeline.capture",
      title: "Capture Preview",
      subtitle: "Open today's HIG batch",
      system_image: "camera.viewfinder",
      user_info: {"slug" => "activity-rings"}
    )

    manifest = catalog.to_json
    manifest.should contain("com.assetpipeline.capture")
    manifest.should contain("camera.viewfinder")
    manifest.should contain("activity-rings")
  end

  it "exports a plist fragment for UIApplicationShortcutItems" do
    catalog = UI::QuickActionsCatalog.new
    catalog.add_action(
      type: "com.assetpipeline.review",
      title: "Review Status",
      system_image: "checklist"
    )

    plist = UI::HomeScreenQuickActions.export_plist_fragment(catalog)
    plist.should contain("UIApplicationShortcutItemType")
    plist.should contain("com.assetpipeline.review")
    plist.should contain("checklist")
  end

  it "can be applied and cleared as system-owned Home Screen metadata" do
    catalog = UI::QuickActionsCatalog.new
    catalog.add_action(
      type: "com.assetpipeline.compose",
      title: "Compose",
      system_image: "square.and.pencil"
    )

    catalog.apply.should be_false
    catalog.is_applied.should be_false
    catalog.clear
    catalog.actions.should be_empty
    catalog.is_applied.should be_false
  end
end

describe UI::QuickAction do
  describe "#initialize" do
    it "keeps a type and a title" do
      action = UI::QuickAction.new("compose", "New Message")
      {action.type, action.title}.should eq({"compose", "New Message"})
    end

    context "at the boundary: a one-character type and title" do
      it "accepts both" do
        action = UI::QuickAction.new("a", "b")
        {action.type, action.title}.should eq({"a", "b"})
      end
    end

    context "just past the boundary: empty and whitespace-only type and title" do
      it "refuses each with ArgumentError" do
        ["", " \t\n"].each do |blank|
          expect_raises(ArgumentError, /quick action type cannot be blank/) { UI::QuickAction.new(blank, "b") }
          expect_raises(ArgumentError, /quick action title cannot be blank/) { UI::QuickAction.new("a", blank) }
        end
      end
    end
  end
end
