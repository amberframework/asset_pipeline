require "../spec_helper"
require "../../../src/import_map/import_map"

describe AssetPipeline::ImportMap do
  it "generates an import map correctly" do
    import_map = AssetPipeline::ImportMap.new

    import_map.add_import("test", "test.js")

    expected_response = <<-STRING
    <scripttype="importmap">{"imports":{"test":"/test.js"}}</script>
    STRING
    import_map.build_import_map_tag.gsub(" ", "").gsub("\n", "").should eq(expected_response)
  end

  it "generates an import map with multiple imports correctly" do
    import_map = AssetPipeline::ImportMap.new

    import_map.add_import("test", "test.js")
    import_map.add_import("test2", "test2.js")

    expected_response = <<-STRING
    <scripttype="importmap">{"imports":{"test":"/test.js","test2":"/test2.js"}}</script>
    STRING
    import_map.build_import_map_tag.gsub(" ", "").gsub("\n", "").should eq(expected_response)
  end

  it "generates an import map with a mix of preload and regular imports correctly" do
    import_map = AssetPipeline::ImportMap.new

    import_map.add_import("test", "test.js", preload: true)
    import_map.add_import("test2", "test2.js")

    expected_response = <<-STRING
    <scripttype="importmap">{"imports":{"test":"/test.js","test2":"/test2.js"}}</script><linkrel="modulepreload"href="test.js">
    STRING
    import_map.build_import_map_tag.gsub(" ", "").gsub("\n", "").should eq(expected_response)
  end

  it "generates scopes correctly" do
    import_map = AssetPipeline::ImportMap.new

    import_map.add_scope("/test", "blah", "test.js")

    expected_response = <<-STRING
    <scripttype="importmap">{"imports":{},"scopes":{"/test":{"blah":"test.js"}}}</script>
    STRING
    import_map.build_import_map_tag.gsub(" ", "").gsub("\n", "").should eq(expected_response)
  end

  it "raises an error when an invalid scope is added" do
    import_map = AssetPipeline::ImportMap.new
    expect_raises(Exception, "Scope key must start with `/`, `./`, or `../`") do
      import_map.add_scope("test", "blah", "test.js")
    end
  end
end

describe "AssetPipeline::ImportMap limits" do
  describe "#add_scope" do
    it "maps a name to a URL inside a scope" do
      import_map = AssetPipeline::ImportMap.new
      import_map.add_scope("/admin/", "lib", "lib.js")
      import_map.build_import_map_json.should contain(%("/admin/"))
    end

    context "at the boundary: the shortest accepted scope keys" do
      it "accepts /, ./ and ../" do
        import_map = AssetPipeline::ImportMap.new
        ["/", "./", "../"].each { |scope| import_map.add_scope(scope, "lib", "lib.js") }
        json = import_map.build_import_map_json
        json.should contain(%("/"))
        json.should contain(%("./"))
        json.should contain(%("../"))
      end
    end

    context "just past the boundary: shorter scope keys" do
      it "refuses the empty key, . and .." do
        ["", ".", ".."].each do |scope|
          expect_raises(Exception, /\AScope key must start with `\/`, `\.\/`, or `\.\.\/`\z/) do
            AssetPipeline::ImportMap.new.add_scope(scope, "lib", "lib.js")
          end
        end
      end

      it "refuses a key that is not valid UTF-8 with ArgumentError" do
        expect_raises(ArgumentError, /\AText scan error: subject is not valid UTF-8\z/) do
          AssetPipeline::ImportMap.new.add_scope(String.new(Bytes[0x2f, 0xff]), "lib", "lib.js")
        end
      end
    end
  end
end
