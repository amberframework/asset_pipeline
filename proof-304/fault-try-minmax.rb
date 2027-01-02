# Trial, not a fault: the outer frame has the exact height as its smallest and largest height.
path = "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Facades/ButtonFacade.swift"
source = File.read(path)
{"content = AnyView(content.frame(height: exactHeight))" => "content = AnyView(content.frame(minHeight: exactHeight, maxHeight: exactHeight))"}.each do |before, after|
  abort("the line is gone: #{before}") unless source.include?(before)
  source = source.sub(before, after)
end
File.write(path, source)
