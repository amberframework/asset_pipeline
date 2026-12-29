require "../spec_helper"
require "../../../src/asset_pipeline/script_renderer"
require "digest/sha256"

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

# Each renderer shares FrontLoader's fingerprint pass. Isolate its output
# because a loader can clear the whole destination on first use.
private def with_import_renderer(map : AssetPipeline::ImportMap, & : AssetPipeline::FrontLoader, Path ->) : Nil
  output = Path.new(File.tempname("front-loader-", nil))
  Dir.mkdir_p(output)
  begin
    loader = AssetPipeline::FrontLoader.new(Path["spec/test_js"], output, clear_cache_upon_change: false) do |list_of_maps|
      list_of_maps << map
    end
    yield loader, output
  ensure
    FileUtils.rm_rf(output)
  end
end

describe AssetPipeline::FrontLoader do
  describe "#render_import_map_tag" do
    it "fingerprints a matching local import and copies the same bytes" do
      map = AssetPipeline::ImportMap.new
      map.add_import("widget", "another_js_file.js")
      with_import_renderer(map) do |loader, output|
        source = File.read("spec/test_js/another_js_file.js")
        filename = "another_js_file-#{Digest::SHA256.hexdigest(source)}.js"
        loader.render_import_map_tag.should contain(%("widget": "/#{filename}"))
        File.read(output.join(filename)).should eq(source)
      end
    end

    context "at the boundary of an empty map" do
      it "renders the selected map with no imports" do
        map = AssetPipeline::ImportMap.new("empty")
        with_import_renderer(map) do |loader, _|
          loader.render_import_map_tag("empty").should eq(%(<script type="importmap">#{map.build_import_map_json}</script>\n))
        end
      end
    end

    context "just past the boundary of registered names" do
      it "refuses an unknown map" do
        with_import_renderer(AssetPipeline::ImportMap.new) do |loader, _|
          expect_raises(Exception, /\AImport map with name absent not found\z/) { loader.render_import_map_tag("absent") }
        end
      end
    end
  end

  describe "#render_import_map_as_file" do
    it "links to a map whose digest covers the fingerprinted import" do
      map = AssetPipeline::ImportMap.new
      map.add_import("widget", "another_js_file.js")
      with_import_renderer(map) do |loader, output|
        digest = Digest::SHA256.hexdigest(File.read("spec/test_js/another_js_file.js"))
        expected = AssetPipeline::ImportMap.new
        expected.add_import("widget", "/another_js_file-#{digest}.js")
        body = expected.build_import_map_json
        filename = "application-#{Digest::SHA256.hexdigest(body)}.json"
        loader.render_import_map_as_file.should eq(%(  <script type="importmap" src="/#{filename}"></script>\n  ))
        File.read(output.join(filename)).should eq(body)
      end
    end

    context "at the boundary of an empty map" do
      it "writes a named map with no imports" do
        map = AssetPipeline::ImportMap.new("empty")
        with_import_renderer(map) do |loader, output|
          body = map.build_import_map_json
          filename = "empty-#{Digest::SHA256.hexdigest(body)}.json"
          loader.render_import_map_as_file("empty").should contain(%(src="/#{filename}"))
          File.read(output.join(filename)).should eq(body)
        end
      end
    end

    context "just past the boundary of registered names" do
      it "refuses an unknown map" do
        with_import_renderer(AssetPipeline::ImportMap.new) do |loader, _|
          expect_raises(Exception, /\AImport map with name absent not found\z/) { loader.render_import_map_as_file("absent") }
        end
      end
    end

    context "with default cache clearing on the first render" do
      it "removes the destination and cannot write an empty external map" do
        output = Path.new(File.tempname("front-loader-", nil))
        Dir.mkdir_p(output)
        begin
          map = AssetPipeline::ImportMap.new("empty")
          loader = AssetPipeline::FrontLoader.new(Path["spec/test_js"], output) do |list_of_maps|
            list_of_maps << map
          end
          filename = "empty-#{Digest::SHA256.hexdigest(map.build_import_map_json)}.json"
          path = output.join(filename).to_s.inspect_unquoted
          reason = {% if flag?(:win32) %}
                     WinError::ERROR_PATH_NOT_FOUND.message
                   {% else %}
                     Errno::ENOENT.message
                   {% end %}

          error = expect_raises(File::NotFoundError) { loader.render_import_map_as_file("empty") }
          error.message.should eq("Error opening file with mode 'w': '#{path}': #{reason}")
          Dir.exists?(output).should be_false
        ensure
          FileUtils.rm_rf(output)
        end
      end
    end
  end
end
