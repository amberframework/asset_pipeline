require "../spec_helper"
require "../../../src/asset_pipeline/script_renderer"

private def import_map_with(count : UInt8) : AssetPipeline::ImportMap
  import_map = AssetPipeline::ImportMap.new
  count.times { |index| import_map.add_import("library#{index}", "/library#{index}.js") }
  import_map
end

private def configuration_report(import_map : AssetPipeline::ImportMap, custom_javascript_block : String = "") : Hash(String, Array(String))
  AssetPipeline::DependencyAnalyzer.clear_caches
  AssetPipeline::ScriptRenderer.new(import_map, custom_javascript_block).validate_configuration
end

describe "AssetPipeline::ScriptRenderer limits" do
  describe "#validate_configuration" do
    it "reports no issue and no suggestion for a small configuration" do
      report = configuration_report(import_map_with(1_u8), "console.log(1);")
      report["issues"].should be_empty
      report["suggestions"].should be_empty
    end

    context "at the boundary: 5000 characters of custom JavaScript" do
      it "reports no issue and no splitting suggestion for 5000 characters" do
        report = configuration_report(import_map_with(0_u8), "a" * 5000)
        report["issues"].should be_empty
        report["suggestions"].should_not contain("Consider splitting large JavaScript blocks into separate modules")
      end

      it "counts characters, not bytes" do
        configuration_report(import_map_with(0_u8), "é" * 5000)["issues"].should be_empty
      end
    end

    context "just past the boundary: 5001 characters of custom JavaScript" do
      it "reports a large block and suggests splitting it for 5001 characters" do
        report = configuration_report(import_map_with(0_u8), "a" * 5001)
        report["issues"].should eq(["Large JavaScript block detected (5001 characters)"])
        report["issues"].should_not be_empty
        report["suggestions"].should contain("Consider splitting large JavaScript blocks into separate modules")
      end
    end

    context "at the boundary: 20 imports" do
      it "makes no bundling suggestion for 20 imports" do
        configuration_report(import_map_with(20_u8))["suggestions"].should be_empty
      end
    end

    context "just past the boundary: 21 imports" do
      it "suggests bundling for 21 imports" do
        configuration_report(import_map_with(21_u8))["suggestions"]
          .should eq(["Large number of imports detected - consider bundling for production"])
      end
    end

    context "at the boundary: 100 nonblank lines" do
      it "makes no splitting suggestion for 100 nonblank lines" do
        configuration_report(import_map_with(0_u8), "x;\n" * 100)["suggestions"]
          .should_not contain("Consider splitting complex JavaScript into multiple files")
      end
    end

    context "just past the boundary: 101 nonblank lines" do
      it "suggests splitting for 101 nonblank lines" do
        configuration_report(import_map_with(0_u8), "x;\n" * 101)["suggestions"]
          .should contain("Consider splitting complex JavaScript into multiple files")
      end
    end
  end
end
