# Trial, not a fault: the button has no outer frame of the exact height.
path = "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Facades/ButtonFacade.swift"
source = File.read(path)
{"content = AnyView(content.frame(height: exactHeight))" => "_ = exactHeight"}.each do |before, after|
  abort("the line is gone: #{before}") unless source.include?(before)
  source = source.sub(before, after)
end
File.write(path, source)
