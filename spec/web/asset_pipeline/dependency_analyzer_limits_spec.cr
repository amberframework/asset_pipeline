require "../spec_helper"
require "../../../src/asset_pipeline/dependency_analyzer"

# Each source differs, so each fills its own cache slot.
private def distinct_sources(count : UInt8, prefix : String = "limits") : Array(String)
  Array.new(count) { |index| "// #{prefix} #{index}\nconsole.log(#{index});" }
end

# Returns Int32 because `DependencyAnalyzer.cache_stats` is a `Hash(String, Int32)`.
private def cache_size_after(count : UInt8, cache_name : String, & : AssetPipeline::DependencyAnalyzer ->) : Int32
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
    it "counts one entry in each cache a fresh analysis fills" do
      AssetPipeline::DependencyAnalyzer.clear_caches
      AssetPipeline::DependencyAnalyzer.new("import { a } from 'a';\n").analyze_dependencies
      AssetPipeline::DependencyAnalyzer.cache_stats["dependency_cache_size"].should eq(1)
    end

    context "at the boundary: the capacity of each shared cache" do
      it "holds 100 dependency analyses" do
        cache_size_after(100_u8, "dependency_cache_size", &.analyze_dependencies).should eq(100)
      end

      it "holds 200 external dependency scans" do
        cache_size_after(200_u8, "external_deps_cache_size", &.detect_external_dependencies).should eq(200)
      end

      it "holds 200 local dependency scans" do
        cache_size_after(200_u8, "local_deps_cache_size", &.detect_local_dependencies).should eq(200)
      end

      it "holds 200 existing-import scans" do
        cache_size_after(200_u8, "imports_cache_size", &.extract_existing_imports).should eq(200)
      end

      it "holds 100 complexity analyses" do
        cache_size_after(100_u8, "complexity_cache_size", &.analyze_code_complexity).should eq(100)
      end
    end

    context "just past the boundary: one entry past each shared cache's capacity" do
      it "evicts only the oldest entry when the 101st dependency analysis arrives" do
        AssetPipeline::DependencyAnalyzer.clear_caches
        list_of_sources = distinct_sources(101_u8, "transition")
        list_of_results = list_of_sources.first(100).map { |source| AssetPipeline::DependencyAnalyzer.new(source).analyze_dependencies }

        # Before: the cache is full and the two oldest entries are hits.
        AssetPipeline::DependencyAnalyzer.cache_stats["dependency_cache_size"].should eq(100)
        AssetPipeline::DependencyAnalyzer.new(list_of_sources[0]).analyze_dependencies.should be(list_of_results[0])
        AssetPipeline::DependencyAnalyzer.new(list_of_sources[1]).analyze_dependencies.should be(list_of_results[1])

        # The 101st entry triggers the eviction.
        newest = AssetPipeline::DependencyAnalyzer.new(list_of_sources[100]).analyze_dependencies

        # After: still 100 entries; the newest and entry 1 are hits, entry 0 is gone.
        AssetPipeline::DependencyAnalyzer.cache_stats["dependency_cache_size"].should eq(100)
        AssetPipeline::DependencyAnalyzer.new(list_of_sources[100]).analyze_dependencies.should be(newest)
        AssetPipeline::DependencyAnalyzer.new(list_of_sources[1]).analyze_dependencies.should be(list_of_results[1])
        AssetPipeline::DependencyAnalyzer.new(list_of_sources[0]).analyze_dependencies.should_not be(list_of_results[0])
      end

      it "evicts one entry, keeping 100 dependency analyses" do
        size = cache_size_after(101_u8, "dependency_cache_size", &.analyze_dependencies)
        size.should eq(100)
        size.should_not eq(99)
      end

      it "evicts one entry, keeping 200 external dependency scans" do
        size = cache_size_after(201_u8, "external_deps_cache_size", &.detect_external_dependencies)
        size.should eq(200)
        size.should_not eq(199)
      end

      it "evicts one entry, keeping 200 local dependency scans" do
        size = cache_size_after(201_u8, "local_deps_cache_size", &.detect_local_dependencies)
        size.should eq(200)
        size.should_not eq(199)
      end

      it "evicts one entry, keeping 200 existing-import scans" do
        size = cache_size_after(201_u8, "imports_cache_size", &.extract_existing_imports)
        size.should eq(200)
        size.should_not eq(199)
      end

      it "evicts one entry, keeping 100 complexity analyses" do
        size = cache_size_after(101_u8, "complexity_cache_size", &.analyze_code_complexity)
        size.should eq(100)
        size.should_not eq(99)
      end
    end
  end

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
