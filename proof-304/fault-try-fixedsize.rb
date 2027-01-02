# Trial, not a fault: the outer frame keeps its own height whatever is offered.
path = "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Facades/ButtonFacade.swift"
source = File.read(path)
{"content = AnyView(content.frame(height: exactHeight))" => "content = AnyView(content.frame(height: exactHeight).fixedSize(horizontal: false, vertical: true))"}.each do |before, after|
  abort("the line is gone: #{before}") unless source.include?(before)
  source = source.sub(before, after)
end
File.write(path, source)
