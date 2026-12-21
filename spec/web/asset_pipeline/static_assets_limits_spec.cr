require "../spec_helper"
require "../../../src/asset_pipeline/static_assets"

private alias StaticAssets = AssetPipeline::StaticAssets

# Builds one uncompressed asset, `logo.bin`, and yields the built manifest
# and the output root.
private def with_built_asset(& : StaticAssets::Manifest, Path ->) : Nil
  root = Path[Dir.tempdir].join("asset-pipeline-static-limits-#{Random::Secure.hex(8)}")
  source = root.join("source")
  output = root.join("public/assets")
  Dir.mkdir_p(source)
  File.write(source.join("logo.bin"), "logo bytes")
  begin
    yield StaticAssets::Compiler.new(source_root: source, output_root: output).build, output
  ensure
    FileUtils.rm_rf(root)
  end
end

private def with_digest(manifest : StaticAssets::Manifest, digest : String) : StaticAssets::Manifest
  entry = manifest.entry("logo.bin")
  changed = StaticAssets::ManifestEntry.new(entry.path, digest, entry.integrity, entry.content_type, entry.bytes)
  StaticAssets::Manifest.new(public_path: manifest.public_path, assets: {"logo.bin" => changed})
end

private def manifest_with_schema(schema_version : Int32, & : Path ->) : Nil
  path = Path[Dir.tempdir].join("asset-pipeline-static-schema-#{Random::Secure.hex(8)}.json")
  File.write(path, %({"schema_version":#{schema_version},"public_path":"/assets","assets":{}}))
  begin
    yield path
  ensure
    File.delete?(path)
  end
end

private def one_asset_manifest : StaticAssets::Manifest
  entry = StaticAssets::ManifestEntry.new("/assets/a-0.bin", "0" * 64, "sha256-x", "application/octet-stream", 1_i64)
  StaticAssets::Manifest.new(assets: {"a" => entry})
end

describe "AssetPipeline::StaticAssets limits" do
  describe ".load" do
    it "loads the entries of a manifest written as JSON" do
      path = Path[Dir.tempdir].join("asset-pipeline-static-golden-#{Random::Secure.hex(8)}.json")
      File.write(path, one_asset_manifest.to_json)
      begin
        StaticAssets::Manifest.load(path).entry("a").path.should eq("/assets/a-0.bin")
      ensure
        File.delete?(path)
      end
    end

    context "at the boundary: the only supported schema version" do
      it "accepts schema 1" do
        manifest_with_schema(1) do |path|
          StaticAssets::Manifest.load(path).schema_version.should eq(StaticAssets::MANIFEST_SCHEMA_VERSION)
        end
      end
    end

    context "just past the boundary: schema 0 and schema 2" do
      it "refuses schema 0 and schema 2" do
        [0, 2].each do |schema_version|
          manifest_with_schema(schema_version) do |path|
            expect_raises(StaticAssets::ConfigurationError, /\AUnsupported static asset manifest schema #{schema_version}; expected 1\z/) do
              StaticAssets::Manifest.load(path)
            end
          end
        end
      end
    end
  end

  describe "#verify" do
    it "verifies the manifest of a fresh build against its output" do
      with_built_asset do |manifest, output|
        manifest.verify(output).should be_nil
      end
    end

    context "at the boundary: a 64-digit digest" do
      it "accepts a 64-digit digest and fingerprints the path with its first 32 digits" do
        with_built_asset do |manifest, output|
          entry = manifest.entry("logo.bin")
          entry.digest.size.should eq(64)
          entry.path.should eq("/assets/logo-#{entry.digest[0, StaticAssets::FINGERPRINT_LENGTH]}.bin")
          manifest.verify(output)
        end
      end
    end

    context "just past the boundary: 63 and 65 digits" do
      it "refuses 63 and 65 digits" do
        with_built_asset do |manifest, output|
          digest = manifest.entry("logo.bin").digest
          [digest[0, 63], digest + "0"].each do |changed|
            expect_raises(StaticAssets::VerificationError, /\AStatic asset 'logo.bin' has an invalid SHA-256 digest\z/) do
              with_digest(manifest, changed).verify(output)
            end
          end
        end
      end
    end
  end

  describe "#entry" do
    it "returns the entry for a known logical path" do
      one_asset_manifest.entry("a").digest.should eq("0" * 64)
    end

    context "at the boundary: the shortest logical path" do
      it "accepts a one-character path, also behind a leading ./" do
        manifest = one_asset_manifest
        manifest.entry("a").digest.should eq("0" * 64)
        manifest.entry("./a").digest.should eq("0" * 64)
      end
    end

    context "just past the boundary: empty, absolute or malformed paths" do
      it "refuses an empty, absolute or NUL-bearing path" do
        ["", "./", "/a", "a\0"].each do |logical|
          expect_raises(StaticAssets::ConfigurationError, /\AInvalid static asset logical path: /) do
            one_asset_manifest.entry(logical)
          end
        end
      end

      it "refuses a path with an empty, . or .. segment" do
        ["a//b", "a/./b", "a/../b", "a/"].each do |logical|
          expect_raises(StaticAssets::ConfigurationError, /\AStatic asset logical path must not traverse directories: /) do
            one_asset_manifest.entry(logical)
          end
        end
      end
    end
  end
end
