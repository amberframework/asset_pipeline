require "spec"
require "random/secure"
require "../../../src/lsp_rules/convention_rule"
require "../../../src/lsp_rules/family_1_naming/controller_class_naming_rule"
require "../../../src/lsp_rules/family_1_naming/screen_class_naming_rule"
require "../../../src/lsp_rules/family_5_partial/spec_platform_directory_rule"

private def controller_diagnostics(class_name : String) : Array(Diagnostic)
  ControllerClassNamingRule.new.check("src/controllers/x.cr", "class #{class_name} < UI::Controller\nend\n")
end

private def screen_diagnostics(class_name : String) : Array(Diagnostic)
  ScreenClassNamingRule.new.check("src/screens/x.cr", "class #{class_name} < UI::Screen\nend\n")
end

private def spec_path_diagnostics(file_path : String) : Array(Diagnostic)
  SpecPlatformDirectoryRule.new.check(file_path, "")
end

describe "convention rule limits" do
  describe "ControllerClassNamingRule#check" do
    context "at the boundary: the shortest accepted class name" do
      it "accepts a class named exactly Controller" do
        controller_diagnostics("Controller").should be_empty
      end
    end

    context "just past the boundary: one letter short or over" do
      it "flags Controlle and Controllers" do
        ["Controlle", "Controllers"].each do |class_name|
          diagnostics = controller_diagnostics(class_name)
          diagnostics.size.should eq(1)
          diagnostics.first.message.should match(/\AClass '#{class_name}' inherits UI::Controller but does not end in 'Controller'\z/)
          diagnostics.first.line.should eq(1)
        end
      end
    end
  end

  describe "ScreenClassNamingRule#check" do
    context "at the boundary: the shortest accepted class name" do
      it "accepts a class named exactly Screen" do
        screen_diagnostics("Screen").should be_empty
      end
    end

    context "just past the boundary: one letter short or over" do
      it "flags Scree and Screens" do
        ["Scree", "Screens"].each do |class_name|
          diagnostics = screen_diagnostics(class_name)
          diagnostics.size.should eq(1)
          diagnostics.first.message.should match(/\AClass '#{class_name}' inherits UI::Screen but does not end in 'Screen'\z/)
          diagnostics.first.line.should eq(1)
        end
      end
    end
  end

  describe "SpecPlatformDirectoryRule#check" do
    context "at the boundary: the allowed directories" do
      it "accepts each platform directory and the root spec helper" do
        ["spec/web/a.cr", "spec/native_macos/a.cr", "spec/native_ios/a.cr", "spec/native_android/a.cr",
         "spec/spec_helper.cr"].each do |file_path|
          spec_path_diagnostics(file_path).should be_empty
        end
      end
    end

    context "just past the boundary: beside the allowed directories" do
      it "flags a sibling directory, a prefix without its slash and another root file" do
        ["spec/webx/a.cr", "spec/web.cr", "spec/other_helper.cr"].each do |file_path|
          diagnostics = spec_path_diagnostics(file_path)
          diagnostics.size.should eq(1)
          diagnostics.first.message.should match(/\ASpec file '#{Regex.escape(file_path)}' lives outside the platform-aware tree\./)
          diagnostics.first.line.should eq(1)
        end
      end
    end

    context "outside the rule's scope" do
      it "ignores files outside spec/ and files that are not Crystal" do
        spec_path_diagnostics("specs/a.cr").should be_empty
        spec_path_diagnostics("spec/a.txt").should be_empty
      end
    end
  end

  describe "ConventionConfig.load" do
    context "at the boundary: a single approved root" do
      it "returns the one configured root in place of the defaults" do
        path = File.join(Dir.tempdir, "lint_conventions_single_#{Random::Secure.hex(6)}.yml")
        File.write(path, "view_subclass:\n  approved_roots: [\"custom/\"]\n")
        begin
          ConventionConfig.load(path).view_subclass_approved_roots.should eq(["custom/"])
        ensure
          File.delete?(path)
        end
      end
    end

    context "just past the boundary: no file or an empty list" do
      it "falls back to the default approved roots when the file is missing" do
        path = File.join(Dir.tempdir, "lint_conventions_missing_#{Random::Secure.hex(6)}.yml")
        ConventionConfig.load(path).view_subclass_approved_roots.should eq(ConventionConfig::DEFAULT_VIEW_SUBCLASS_APPROVED_ROOTS)
      end

      it "falls back to the default approved roots when the list is empty" do
        path = File.join(Dir.tempdir, "lint_conventions_empty_#{Random::Secure.hex(6)}.yml")
        File.write(path, "view_subclass:\n  approved_roots: []\n")
        begin
          ConventionConfig.load(path).view_subclass_approved_roots.should eq(ConventionConfig::DEFAULT_VIEW_SUBCLASS_APPROVED_ROOTS)
        ensure
          File.delete?(path)
        end
      end
    end
  end
end
