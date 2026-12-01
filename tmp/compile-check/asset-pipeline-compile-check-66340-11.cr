  require "../../src/asset_pipeline"
  AssetPipeline::Platform.requires(:ios) do
    puts "iOS only"
  end