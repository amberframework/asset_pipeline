require "../spec_helper"
require "../../../src/lsp_rules/family_5_partial/spec_platform_directory_rule"

describe SpecPlatformDirectoryRule do
  describe "#check" do
    it "keeps the screen binding probe callable outside the default spec lane" do
      path = "spec/api_card_probes/note_app_screen_binding.cr"
      content = File.read(File.join(__DIR__, "../../..", path))
      SpecPlatformDirectoryRule.new.check(path, content).should be_empty
    end

    context "at the boundary: standalone probes and their support files" do
      {
        "spec/api_card_probes/note_sender.cr"   => "spec/api_card_probes/note_sender_spec.cr",
        "spec/api_card_probes/probe_support.cr" => "spec/api_card_probes/nested/probe_support.cr",
        "spec/web_latency/web_latency_probe.cr" => "spec/web_latency_extra/web_latency_probe.cr",
        "spec/web_latency/web_frame_gate.cr"    => "spec/web_latency/web_frame_gate_spec.cr",
      }.each do |probe, neighbor|
        it "accepts #{probe} and reports #{neighbor} even without content" do
          rule = SpecPlatformDirectoryRule.new
          rule.check(probe, "").should be_empty
          diagnostics = rule.check(neighbor, "")
          diagnostics.size.should eq(1)
          diagnostics.first.rule_name.should eq("family_5_partial/spec_platform_directory")
          diagnostics.first.file_path.should eq(neighbor)
          diagnostics.first.line.should eq(1)
        end
      end
    end

    context "just past the boundary: missing probe name" do
      it "requires a name between the directory and the probe suffix" do
        rule = SpecPlatformDirectoryRule.new
        rule.check("spec/web_latency/x_probe.cr", "").should be_empty
        rule.check("spec/web_latency/_probe.cr", "").map(&.rule_name).should eq(["family_5_partial/spec_platform_directory"])
        rule.check("spec/api_card_probes/note_x.cr", "").should be_empty
        rule.check("spec/api_card_probes/note_.cr", "").map(&.rule_name).should eq(["family_5_partial/spec_platform_directory"])
      end
    end
  end
end
