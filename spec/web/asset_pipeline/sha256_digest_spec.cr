require "spec"
require "../../../src/asset_pipeline/sha256_digest"

describe AssetPipeline::SHA256Digest do
  it "computes SHA-256 (FIPS 180-4 example for \"abc\"), from Beryl, with no OpenSSL" do
    AssetPipeline::SHA256Digest.hexdigest("abc").should eq("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
  end

  it "gives the same digest in one call, in parts and from a file" do
    in_parts = AssetPipeline::SHA256Digest.new
    in_parts << "a"
    in_parts << "bc"
    in_parts.hexfinal.should eq(AssetPipeline::SHA256Digest.hexdigest("abc"))

    path = File.tempname("sha256-digest", ".txt")
    File.write(path, "abc")
    begin
      AssetPipeline::SHA256Digest.new.file(path).hexfinal.should eq(AssetPipeline::SHA256Digest.hexdigest("abc"))
    ensure
      File.delete(path)
    end
  end
end
