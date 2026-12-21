require "../spec_helper"
require "../../../src/asset_pipeline/dependency_analyzer"

private def complexity_suggestions(source : String) : String
  AssetPipeline::DependencyAnalyzer.clear_caches
  AssetPipeline::DependencyAnalyzer.new(source).analyze_code_complexity["suggestions"]
end

describe "AssetPipeline::DependencyAnalyzer limits" do
  describe "#analyze_code_complexity" do
    it "makes no suggestion for a short script" do
      complexity_suggestions("const a = 1;\n").should be_empty
    end

    context "at the boundary: 50 nonblank lines" do
      it "makes no module suggestion for 50 nonblank lines" do
        complexity_suggestions("x;\n" * 50).should_not contain("separate modules")
      end
    end

    context "just past the boundary: 51 nonblank lines" do
      it "suggests separate modules for 51 nonblank lines" do
        complexity_suggestions("x;\n" * 51).should contain("Consider splitting large JavaScript blocks into separate modules")
        complexity_suggestions("x;\n" * 51).should_not be_empty
      end
    end

    context "at the boundary: 5 functions" do
      it "makes no organization suggestion for 5 functions" do
        source = (1..5).join { |index| "function f#{index}() {}\n" }
        complexity_suggestions(source).should_not contain("organizing functions")
      end
    end

    context "just past the boundary: 6 functions" do
      it "suggests classes or modules for 6 functions" do
        source = (1..6).join { |index| "function f#{index}() {}\n" }
        complexity_suggestions(source).should contain("Consider organizing functions into classes or modules")
        complexity_suggestions(source).should_not be_empty
      end
    end

    context "at the boundary: 3 event listeners" do
      it "makes no framework suggestion for 3 listeners" do
        complexity_suggestions("el.addEventListener('click', h);\n" * 3).should_not contain("Stimulus")
      end
    end

    context "just past the boundary: 4 event listeners" do
      it "suggests a framework for 4 listeners" do
        complexity_suggestions("el.addEventListener('click', h);\n" * 4).should contain("Consider using a framework like Stimulus for event handling")
        complexity_suggestions("el.addEventListener('click', h);\n" * 4).should_not be_empty
      end
    end
  end
end
