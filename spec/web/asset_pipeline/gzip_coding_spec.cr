require "spec"
require "compress/gzip"
require "../../../src/asset_pipeline/gzip_coding"

private STYLESHEET = (".card { margin: 0 auto; padding: 16px; color: #223344 }\n" * 200).to_slice

# "precompressed" as `gzip -6 -n` writes it.
private STREAM_WRITTEN_BY_GZIP = "1f8b08000000000000032b284a4dcecf2d284a2d2e4e4d01007f3cae280d000000".hexbytes

describe AssetPipeline::GzipCoding do
  describe ".encode" do
    it "writes one gzip member with no modification time, the same bytes every time" do
      compressed = AssetPipeline::GzipCoding.encode(STYLESHEET)

      compressed[0, 4].should eq(Bytes[0x1f, 0x8b, 0x08, 0x00])
      compressed[4, 4].should eq(Bytes[0, 0, 0, 0])
      compressed.size.should be < STYLESHEET.size // 10
      AssetPipeline::GzipCoding.encode(STYLESHEET).should eq(compressed)
    end

    it "writes a stream the standard library's gzip reader expands" do
      compressed = AssetPipeline::GzipCoding.encode(STYLESHEET)

      Compress::Gzip::Reader.open(IO::Memory.new(compressed), &.getb_to_end).should eq(STYLESHEET)
    end

    it "round-trips empty input, one byte and bytes that do not compress" do
      [Bytes.empty, Bytes[0x41], Random.new(11).random_bytes(70_000)].each do |bytes|
        AssetPipeline::GzipCoding.decode(AssetPipeline::GzipCoding.encode(bytes)).should eq(bytes)
      end
    end
  end

  describe ".decode" do
    it "expands a stream the gzip program wrote" do
      String.new(AssetPipeline::GzipCoding.decode(STREAM_WRITTEN_BY_GZIP)).should eq("precompressed")
    end

    it "raises InvalidStreamError for a stream that is cut short, damaged or not gzip" do
      compressed = AssetPipeline::GzipCoding.encode(STYLESHEET)
      damaged = compressed.dup
      damaged[damaged.size - 6] ^= 0xff_u8

      [compressed[0, compressed.size - 9], damaged, "not gzip at all".to_slice].each do |bytes|
        expect_raises(AssetPipeline::GzipCoding::InvalidStreamError) { AssetPipeline::GzipCoding.decode(bytes) }
      end
    end
  end
end
