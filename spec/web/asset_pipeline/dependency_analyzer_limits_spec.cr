require "../spec_helper"
require "../../../src/asset_pipeline/dependency_analyzer"

# Each source differs, so each fills its own cache slot.
private def distinct_sources(count : Int32, prefix : String = "limits") : Array(String)
  Array.new(count) { |index| "// #{prefix} #{index}\nconsole.log(#{index});" }
end

private def cache_size_after(count : Int32, cache_name : String, & : AssetPipeline::DependencyAnalyzer ->) : Int32
  AssetPipeline::DependencyAnalyzer.clear_caches
  distinct_sources(count, cache_name).each { |source| yield AssetPipeline::DependencyAnalyzer.new(source) }
  AssetPipeline::DependencyAnalyzer.cache_stats[cache_name]
end

private def complexity_suggestions(source : String) : String
  AssetPipeline::DependencyAnalyzer.clear_caches
  AssetPipeline::DependencyAnalyzer.new(source).analyze_code_complexity["suggestions"]
end

describe "AssetPipeline::DependencyAnalyzer limits" do
  describe ".cache_stats" do
    context "at the capacity of each shared cache" do
      it "holds 100 dependency analyses" do
        cache_size_after(100, "dependency_cache_size", &.analyze_dependencies).should eq(100)
      end

      it "holds 200 external dependency scans" do
        cache_size_after(200, "external_deps_cache_size", &.detect_external_dependencies).should eq(200)
      end

      it "holds 200 local dependency scans" do
        cache_size_after(200, "local_deps_cache_size", &.detect_local_dependencies).should eq(200)
      end

      it "holds 200 existing-import scans" do
        cache_size_after(200, "imports_cache_size", &.extract_existing_imports).should eq(200)
      end

      it "holds 100 complexity analyses" do
        cache_size_after(100, "complexity_cache_size", &.analyze_code_complexity).should eq(100)
      end
    end

    context "just past the capacity of each shared cache" do
      it "evicts one entry, keeping 100 dependency analyses" do
        cache_size_after(101, "dependency_cache_size", &.analyze_dependencies).should eq(100)
      end

      it "evicts one entry, keeping 200 external dependency scans" do
        cache_size_after(201, "external_deps_cache_size", &.detect_external_dependencies).should eq(200)
      end

      it "evicts one entry, keeping 200 local dependency scans" do
        cache_size_after(201, "local_deps_cache_size", &.detect_local_dependencies).should eq(200)
      end

      it "evicts one entry, keeping 200 existing-import scans" do
        cache_size_after(201, "imports_cache_size", &.extract_existing_imports).should eq(200)
      end

      it "evicts one entry, keeping 100 complexity analyses" do
        cache_size_after(101, "complexity_cache_size", &.analyze_code_complexity).should eq(100)
      end
    end
  end

  describe "#analyze_code_complexity" do
    context "at the line threshold" do
      it "makes no module suggestion for 50 nonblank lines" do
        complexity_suggestions("x;\n" * 50).should_not contain("separate modules")
      end
    end

    context "just past the line threshold" do
      it "suggests separate modules for 51 nonblank lines" do
        complexity_suggestions("x;\n" * 51).should contain("Consider splitting large JavaScript blocks into separate modules")
      end
    end

    context "at the function threshold" do
      it "makes no organization suggestion for 5 functions" do
        source = (1..5).join { |index| "function f#{index}() {}\n" }
        complexity_suggestions(source).should_not contain("organizing functions")
      end
    end

    context "just past the function threshold" do
      it "suggests classes or modules for 6 functions" do
        source = (1..6).join { |index| "function f#{index}() {}\n" }
        complexity_suggestions(source).should contain("Consider organizing functions into classes or modules")
      end
    end

    context "at the event listener threshold" do
      it "makes no framework suggestion for 3 listeners" do
        complexity_suggestions("el.addEventListener('click', h);\n" * 3).should_not contain("Stimulus")
      end
    end

    context "just past the event listener threshold" do
      it "suggests a framework for 4 listeners" do
        complexity_suggestions("el.addEventListener('click', h);\n" * 4).should contain("Consider using a framework like Stimulus for event handling")
      end
    end
  end
end
